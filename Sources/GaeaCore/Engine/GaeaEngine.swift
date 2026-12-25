import Foundation
import GaeaProtocol
import ImageIO
import MESCore
import MESEngineCore
import MLXToolKit
import PixelAgencyNormalizer
import Synchronization

typealias MESValue = MESCore.JSONValue
typealias GPPValue = GaeaProtocol.JSONValue

extension GPPValue {
    /// The same JSON as MES's value type.
    var mes: MESValue { (try? MESValue(encoding: self)) ?? .null }
}

extension MESValue {
    var gpp: GPPValue { (try? GPPValue(encoding: self)) ?? .null }
}

/// A model an enabled plugin provides, as the normalizer offers it.
extension ModelOffer {
    /// Whether the model starts off and the operator turns it on, accepting its terms: a named-only model (its weights'
    /// licence isn't permissive), or one whose licence asks for the operator's acceptance.
    public var isOptIn: Bool { namedOnly == true || license.acceptedRequired == true }
}

public struct PluginModelOffer: Sendable {
    public var plugin: InstalledPlugin
    public var model: PluginManifest.Model
    public var offer: ModelOffer
    /// The plugin operation that does the model's GPU work: its first helper, else its first offer.
    public var operation: String
    /// That operation's own params schema, from the manifest.
    public var params: GaeaProtocol.JSONValue?
}

/// A manifest offer Gaea serves as itself (GPP-1 §4.3, AB-T-0364): one model for one MES Image operation, run on its
/// plugin with the request's inputs and params, its images coming back from the spool.
public struct PluginRoute: Sendable {
    public var plugin: InstalledPlugin
    public var model: PluginManifest.Model
    public var manifestOffer: PluginManifest.Offer
    /// The MES offer clients see: the manifest's, kept named-only when the weights are restricted (PLG-11).
    public var offer: ModelOffer
    public var operation: String { manifestOffer.operation }

    /// The offer's own options: each `x-` property of its params is an MES extension of that name (Base §6.2).
    var extensions: [(name: String, schema: GPPValue)] {
        guard let properties = manifestOffer.params?["properties"]?.objectValue else { return [] }
        return properties.keys.sorted().filter { $0.hasPrefix("x-") }.map { ($0, properties[$0]!) }
    }
}

/// Gaea's `MediaEngine`: what MESEngineKit serves (SRV-1). Plugins do the generating; this decides which plugin model
/// a request reaches, and the scheduler runs it.
///
/// **The Image profile goes through the image normalizer** (pixel-agency-normalizer, AB-T-0366): it validates, chooses
/// the model by tier and content, plans the job and applies the profile's rules (sizes, masks kept exact, upright sRGB,
/// alpha, the seed). Its models are the enabled plugin models (`GaeaModelHost`), and each model call runs as that
/// plugin's offer of the capability's operation, whose worker does the model-specific mapping (Plan §3.3).
///
/// **An offer the normalizer doesn't serve runs as itself** (AB-T-0364): the request's inputs reach the worker as spool
/// paths, its params as `params`, the offer's `x-` extensions as `model_params`, and the files the worker writes under
/// `output_dir` become the job's outputs, moved rather than re-encoded.
///
/// Either way the worker's `effective` and warnings travel with the result, under
/// `effective.model_params["x-gaea.worker"]`.
public struct GaeaEngine: MediaEngine {
    let manager: PluginManager
    let scheduler: Scheduler
    let enablement: ModelEnablement
    let offers: PluginOffers
    let normalizer: ImageNormalizer
    let enhancer: GaeaPromptEnhancer

    /// The extension a request names a lane with (MEM-7, G-23).
    public static let laneExtension = "x-gaea.lane"

    public init(manager: PluginManager, scheduler: Scheduler, enablement: ModelEnablement) {
        self.manager = manager
        self.scheduler = scheduler
        self.enablement = enablement
        let offers = PluginOffers(manager: manager, enablement: enablement, budget: scheduler.budget, controls: scheduler.controls)
        self.offers = offers
        // Gaea's scheduler owns memory, so the host keeps the normalizer's residency hooks at their defaults. The prompt
        // enhancer is the LLM plugin's helper (AB-T-0370).
        let enhancer = GaeaPromptEnhancer(scheduler: scheduler)
        self.enhancer = enhancer
        normalizer = ImageNormalizer(host: GaeaModelHost(offers: offers, scheduler: scheduler), enhancer: enhancer,
                                     options: .init(enablement: enablement))
    }
    /// Every model of every installed plugin, on or off, with the offer the console lists it under.
    public func catalog() async -> [PluginModelOffer] { await offers.catalog() }

    /// The catalog's offer for a model: `offer(_:)`, carrying the operator's acceptance its manifest offers ask for. An
    /// offer whose licence says `accepted_required` (the LTX-2 Community licence, VID-6) is opt-in even when MLXEngine
    /// counts the weights' licence as permissive: the operator accepts its terms by enabling it.
    static func offer(_ model: PluginManifest.Model, in plugin: InstalledPlugin) -> ModelOffer {
        var offer = Self.offer(model)
        let licenses = plugin.manifest.offers.filter { $0.modelID == model.id }
            .compactMap { try? JSONDecoder().decode(License.self, from: JSONEncoder().encode($0.model["license"] ?? .null)) }
        if let asked = licenses.first(where: { $0.acceptedRequired == true }) {
            offer.license.acceptedRequired = true
            offer.license.notice = offer.license.notice ?? asked.notice
            offer.license.termsURL = offer.license.termsURL ?? asked.termsURL
        }
        return offer
    }

    static func offer(_ model: PluginManifest.Model) -> ModelOffer { PluginOffers.offer(model) }

    /// Every installed plugin's offers of MES Image operations, on or off.
    public func routes() async -> [PluginRoute] { await offers.routes() }

    func liveRoutes() async -> [PluginRoute] { await offers.liveRoutes() }
    /// The normalizer's descriptors, from the enabled plugin models (`GaeaModelHost`), with what Gaea adds: each model's
    /// licence as its plugin's offer states it (a notice, its terms), the image count the offers allow, the lane
    /// extension (MEM-7), and the offers' own options as `x-` extensions (Base §6.2).
    public func descriptors() async -> [Descriptor] {
        await enhancer.refresh(offers)
        let routes = await liveRoutes()
        var descriptors: [Descriptor] = []
        // What this server can finish of fill, extend and erase (AB-A-0267): see `finishable`.
        let regenerators = Set(routes.filter { $0.operation == "image.edit" && $0.manifestOffer.supports?[Self.imageToImageKey] == true }
            .map(\.model.id))
        let maskedEditors = Set(routes.filter { $0.operation == "image.edit" && $0.manifestOffer.supports?[Self.maskedEditKey] == true }
            .map(\.model.id))
        let hasInpainter = routes.contains { $0.operation == "image.fill" && $0.offer.namedOnly != true }
        for descriptor in await normalizer.descriptors() {
            guard var descriptor = Self.finishable(descriptor, regenerators: regenerators, maskedEditors: maskedEditors,
                                                   hasInpainter: hasInpainter) else { continue }
            let models = Set(descriptor.models.map(\.id))
            let served = routes.filter { models.contains($0.model.id) }
            for i in descriptor.models.indices {
                let id = descriptor.models[i].id
                if let route = served.first(where: { $0.model.id == id }) {
                    descriptor.models[i].license = route.offer.license
                    descriptor.models[i].portLicense = route.offer.portLicense
                    // The operator's caps (Gaea 1.5.0) as the model's own limits, which clients and validate read.
                    if let capped = route.offer.limits, route.offer.limits != nil {
                        descriptor.models[i].limits = Self.narrower(descriptor.models[i].limits, capped)
                    }
                }
                // The plugin's own say on the offer that runs this operation: named-only stays named-only (Z-Image's
                // image-to-image isn't an instruction editor), and is never the default.
                let runs = served.first { $0.model.id == id && $0.operation == descriptor.operation }
                    ?? served.first { $0.model.id == id && $0.operation == "image.edit" }
                if runs?.offer.namedOnly == true {
                    descriptor.models[i].namedOnly = true
                    descriptor.models[i].isDefault = nil
                }
                // The normalizer states a speed only for the models in its tier table. For any other the plugin's
                // offer says (Fibo 2.0 Dev is slow, about three minutes a picture).
                if descriptor.models[i].speedClass == nil { descriptor.models[i].speedClass = runs?.offer.speedClass }
            }
            if !descriptor.models.contains(where: { $0.isDefault == true }),
               let first = descriptor.models.firstIndex(where: { $0.namedOnly != true }) {
                descriptor.models[first].isDefault = true
            }
            let own = served.filter { $0.operation == descriptor.operation }
            if !own.isEmpty, let most = Self.maxImages(own.map(\.manifestOffer.limits)) {
                for i in descriptor.inputs.indices where descriptor.inputs[i].kind == .image { descriptor.inputs[i].max = most }
            }
            let lanes = Array(Set(served.flatMap { $0.allowedLanes.map(\.id) })).sorted()
            var extensions = descriptor.extensions ?? []
            var seen = Set(extensions.map(\.name))
            if !lanes.isEmpty, seen.insert(Self.laneExtension).inserted {
                extensions.append(ExtensionSpec(name: Self.laneExtension, title: "Lane", schema: [
                    "type": "string", "enum": .array(lanes.map { .string($0) }),
                    "x-mes-ui": ["label": "Lane", "widget": "picker", "advanced": true,
                                 "help": "Run this lane (quant) or refuse; without it Gaea picks the default lane, or a smaller one that fits."],
                ]))
            }
            // Only the options of offers the normalizer calls for this operation: generate's `x-sensenova.think` isn't
            // image.edit's, and MES refuses an extension the operation doesn't list (AB-A-0388).
            for route in Self.callable(served, for: descriptor.operation) {
                for (name, schema) in route.extensions where seen.insert(name).inserted {
                    let title = schema["x-mes-ui"]?["label"]?.stringValue ?? schema["title"]?.stringValue ?? name
                    extensions.append(ExtensionSpec(name: name, title: title, schema: schema.mes))
                }
            }
            descriptor.extensions = extensions.isEmpty ? nil : extensions
            descriptors.append(descriptor)
        }
        // An Image operation the normalizer has no table entry for runs as its offers (GaeaImage.swift).
        let normalized = Set(descriptors.map(\.operation))
        let ownImage = ownImageDescriptors(routes).filter { !normalized.contains($0.operation) }
        for var descriptor in ownImage + audioDescriptors(routes) + videoDescriptors(routes) + meshDescriptors(routes) + motionDescriptors(routes) {
            let served = routes.filter { $0.operation == descriptor.operation }
            descriptor.extensions = Self.extensions(served)
            descriptors.append(descriptor)
        }
        return descriptors
    }

    /// The offers the normalizer may call for an Image operation: that operation's own, and for fill, extend and erase
    /// also the inpainter's (image.fill) and the edit models' (image.edit), which those operations run on.
    static func callable(_ routes: [PluginRoute], for operation: String) -> [PluginRoute] {
        let operations: Set<String> = ["image.fill", "image.extend", "image.erase"].contains(operation)
            ? [operation, "image.fill", "image.edit"] : [operation]
        return routes.filter { operations.contains($0.operation) }
    }

    /// A `param_ignored` warning for each plugin option the request sent that no model call took (AB-A-0388): the
    /// operation lists every offer's options, and a model whose offer lacks one never receives it. Only the plugins'
    /// options (`options`, every live offer's) count: Gaea's own (`x-gaea.*`) and the normalizer's
    /// (`x-pixelagency.creative`) are used without a plugin taking them. One the worker already warned about is left out.
    static func ignoredExtensions(_ sent: [String: MESValue], options: Set<String>, taken: Set<String>, models: [String],
                                  operation: String, warned: [Warning]) -> [Warning] {
        sent.keys.sorted().filter { options.contains($0) && !taken.contains($0) }
            .filter { name in !warned.contains { $0.param == name } }
            .map { name in
                let message = models.isEmpty ? "No model call took \(name) on \(operation), so it was not used."
                    : "\(models.joined(separator: " and ")) doesn't take \(name) on \(operation), so it was not used."
                return Warning(code: "param_ignored", message: message, param: name)
            }
    }

    /// The lane extension (MEM-7) and the offers' own `x-` options (Base §6.2), for a descriptor whose offers run as
    /// themselves.
    static func extensions(_ served: [PluginRoute]) -> [ExtensionSpec]? {
        var extensions: [ExtensionSpec] = []
        var seen = Set<String>()
        let lanes = Array(Set(served.flatMap { $0.allowedLanes.map(\.id) })).sorted()
        if lanes.count > 1, seen.insert(laneExtension).inserted {
            extensions.append(ExtensionSpec(name: laneExtension, title: "Lane", schema: [
                "type": "string", "enum": .array(lanes.map { .string($0) }),
                "x-mes-ui": ["label": "Lane", "widget": "picker", "advanced": true,
                             "help": "Run this lane (quant) or refuse; without it Gaea picks the default lane, or a smaller one that fits."],
            ]))
        }
        for route in served {
            for (name, schema) in route.extensions where seen.insert(name).inserted {
                let title = schema["x-mes-ui"]?["label"]?.stringValue ?? schema["title"]?.stringValue ?? name
                extensions.append(ExtensionSpec(name: name, title: title, schema: schema.mes))
            }
        }
        return extensions.isEmpty ? nil : extensions
    }

    public func validate(_ request: JobRequest, descriptor: Descriptor) throws {
        if descriptor.profile == AudioProfile.id { return try AudioProfileRules.validate(request, descriptor: descriptor) }
        if descriptor.profile == VideoProfile.id { return try VideoProfileRules.validate(request, descriptor: descriptor) }
        if descriptor.profile == MeshProfile.id { return try MeshProfileRules.validate(request, descriptor: descriptor) }
        if descriptor.profile == MotionProfile.id { return try MotionProfileRules.validate(request, descriptor: descriptor) }
        if Self.ownImageOperations.contains(descriptor.operation) { return try ImageProfileRules.validate(request, descriptor: descriptor) }
        try normalizer.validate(request, descriptor: descriptor)
        // A named image model's own limits (an operator's caps, Gaea 1.5.0): the descriptor's are the largest any model
        // allows, which MESKit and the normalizer check.
        if let named = request.model, let model = descriptor.models.first(where: { $0.id == named }),
           let refusal = Self.sizeRefusal(request, limits: model.limits, title: model.title) {
            throw refusal
        }
    }

    public func defaultModel(for request: JobRequest, descriptor: Descriptor, kitChoice: ModelOffer,
                             candidates: [ModelOffer]) -> ModelOffer? {
        guard descriptor.profile == ImageProfile.id, !Self.ownImageOperations.contains(descriptor.operation) else { return nil }
        // Only models whose own limits take the request's size (an operator's caps): a request too large for the kit's
        // choice goes to one it fits, and is refused at run by the normalizer's plan when none does.
        let fitting = candidates.filter { Self.sizeRefusal(request, limits: $0.limits, title: $0.title) == nil }
        guard !fitting.isEmpty else { return nil }
        let choice = fitting.contains(where: { $0.id == kitChoice.id }) ? kitChoice : fitting[0]
        return normalizer.defaultModel(for: request, descriptor: descriptor, kitChoice: choice, candidates: fitting) ?? choice
    }

    /// The `supports` key of an `image.edit` offer whose model re-generates the picture from the input at a strength
    /// and doesn't follow an instruction about a region (Z-Image's image-to-image; GPP-1 §4.3).
    static let imageToImageKey = "image_to_image"

    /// The `supports` key of an `image.edit` offer whose model takes a mask of its own: the picture as it is in
    /// `images`, and `mask` (white = repaint) at the picture's size (GPP-1 §4.3, AB-A-0299). The normalizer then runs
    /// `image.fill` and `image.extend` through that mask instead of the magenta marker (`ModelCard.maskedEdit`).
    static let maskedEditKey = "masked_edit"

    /// An image descriptor narrowed to what this server can finish, or nil when it can finish none of it (AB-A-0267).
    /// The normalizer offers every edit model on `image.fill`, `image.extend` and `image.erase`: it shows the model
    /// the region in magenta and tells it what to paint there. Two things it can't know from a model's capabilities:
    /// - **A re-generating model can't paint a marked region** (`regenerators`: `supports.image_to_image`). Its result is
    ///   rejected twice and the job falls back to the inpainter, so it isn't offered on these operations at all.
    ///   The exception is a model that takes a mask of its own (`maskedEditors`: `supports.masked_edit`): fill and
    ///   extend give it the picture and the mask, with no marker to follow, so it stays on those two. `image.erase`
    ///   still goes by the marker, so it is taken off erase like any other regenerator.
    /// - **`image.extend` always needs the default inpainter** (LaMa, in gaea-plugin-forge): it fills the new area
    ///   itself, or bridges the seam after an edit model painted it. Without one live, extend isn't offered.
    /// `image.fill` with an instruction editor stays offered without an inpainter: it needs one only when the editor
    /// leaves the marker twice, and `GaeaModelHost.route` then says what is missing.
    static func finishable(_ descriptor: Descriptor, regenerators: Set<String>, maskedEditors: Set<String> = [],
                           hasInpainter: Bool) -> Descriptor? {
        guard ["image.fill", "image.extend", "image.erase"].contains(descriptor.operation) else { return descriptor }
        if descriptor.operation == "image.extend", !hasInpainter { return nil }
        var descriptor = descriptor
        let unable = descriptor.operation == "image.erase" ? regenerators : regenerators.subtracting(maskedEditors)
        descriptor.models.removeAll { unable.contains($0.id) }
        guard !descriptor.models.isEmpty else { return nil }
        descriptor.qualityTiers = QualityTier.allCases.filter { tier in descriptor.models.contains { $0.qualityTiers.contains(tier) } }
        return descriptor
    }

    /// 422 `out_of_limits` when an image request's `size` is past `limits` (megapixels, width, height); nil otherwise.
    static func sizeRefusal(_ request: JobRequest, limits: Descriptor.Limits?, title: String) -> MESError? {
        guard let limits, let size = request.params?["size"], let w = size["width"]?.intValue, let h = size["height"]?.intValue else { return nil }
        if let mp = limits.maxMegapixels, Double(w * h) > mp * 1_000_000 + 0.5 {
            return MESError(.outOfLimits, "\(w)×\(h) is over \(title)'s \(String(format: "%g", mp)) megapixels on this server.", param: "size")
        }
        if let most = limits.maxWidth, w > most { return MESError(.outOfLimits, "\(title) makes at most \(most) pixels wide on this server.", param: "size") }
        if let most = limits.maxHeight, h > most { return MESError(.outOfLimits, "\(title) makes at most \(most) pixels high on this server.", param: "size") }
        return nil
    }

    /// Two limit sets as one: each field the smaller where both say.
    static func narrower(_ a: Descriptor.Limits?, _ b: Descriptor.Limits) -> Descriptor.Limits {
        guard var out = a else { return b }
        func m<T: Comparable>(_ x: T?, _ y: T?) -> T? { switch (x, y) { case let (x?, y?): min(x, y); case let (x?, nil): x; default: y } }
        out.maxWidth = m(out.maxWidth, b.maxWidth); out.maxHeight = m(out.maxHeight, b.maxHeight)
        out.maxMegapixels = m(out.maxMegapixels, b.maxMegapixels); out.maxDurationSeconds = m(out.maxDurationSeconds, b.maxDurationSeconds)
        out.maxInputs = m(out.maxInputs, b.maxInputs); out.maxCount = m(out.maxCount, b.maxCount)
        for (k, v) in b.profile { out.profile[k] = m(out.profile[k], v) }
        return out
    }

    public func voices(operation: String, model: String) async -> [Voice] {
        await audioVoices(operation: operation, model: model)
    }

    public func assetRemoved(_ id: String) async {
        await scheduler.assetRemoved(id)
    }

    /// The descriptor's limits from its offers' (GPP-1 §4.3): the largest each offer allows, when every offer says.
    static func limits(_ offers: [PluginManifest.Limits?], else fallback: Descriptor.Limits?) -> Descriptor.Limits? {
        var limits = fallback ?? Descriptor.Limits()
        let sides = offers.map { $0?.maxSide }
        if !sides.isEmpty, sides.allSatisfy({ $0 != nil }) {
            limits.maxWidth = sides.compactMap(\.self).max()
            limits.maxHeight = limits.maxWidth
        }
        let pixels = offers.map { $0?.maxPixels }
        if !pixels.isEmpty, pixels.allSatisfy({ $0 != nil }) {
            limits.maxMegapixels = Double(pixels.compactMap(\.self).max()!) / 1_000_000
        }
        return limits
    }

    /// How many images an image input takes: the most any offer allows (`max_images`), when every offer says. MES
    /// refuses more at submit (`out_of_limits`); a model that takes fewer than another refuses the rest itself.
    static func maxImages(_ offers: [PluginManifest.Limits?]) -> Int? {
        let counts = offers.map { $0?.maxImages }
        guard !counts.isEmpty, counts.allSatisfy({ $0 != nil }) else { return nil }
        return counts.compactMap(\.self).max()
    }

    /// The MES extension that carries a plugin operation's options. MES names are `x-<vendor>.<name>` with one dot
    /// (Base §6.2), so `x-gaea.demo.matmul` travels as `x-gaea.demo_matmul`.
    public static func extensionName(_ operation: String) -> String {
        let parts = operation.split(separator: ".", maxSplits: 1)
        guard parts.count == 2 else { return operation }
        let name = parts[1].lowercased().map { $0.isLetter || $0.isNumber ? $0 : "_" }
        return "\(parts[0]).\(String(name))"
    }

    public func residentModels() async -> [String] { await scheduler.residentModels() }

    /// `GET /health` (Base §14, AB-A-0260): the kit's status, queue and resident models, with Gaea's idle policy (a worker
    /// idle `gaea workers idle` seconds is stopped) and when each resident model will be unloaded if it stays idle.
    public func health(_ kit: Health) async -> Health {
        var health = kit
        var memory = health.memory ?? Health.Memory()
        memory.idleUnloadSeconds = await scheduler.idleSeconds
        health.memory = memory
        let until = await scheduler.residentUntil()
        health.residentUntil = until.isEmpty ? nil : until
        return health
    }

    public func run(_ context: RunContext) async throws -> RunOutput {
        if context.descriptor.profile == ImageProfile.id, !Self.ownImageOperations.contains(context.operation) {
            await enhancer.refresh(offers)
            let scope = NormalizerScope(jobID: context.jobID,
                                        directory: context.outputDirectory.appending(path: "worker", directoryHint: .isDirectory),
                                        extensions: context.extensions)
            defer { try? FileManager.default.removeItem(at: scope.directory) }
            var output = try await NormalizerScope.$current.withValue(scope) { try await normalizer.run(context) }
            Self.attach(scope.calls, to: &output)
            let calls = scope.calls
            output.warnings += Self.ignoredExtensions(context.extensions, options: await pluginOptions(),
                                                      taken: Set(calls.flatMap { $0.route.extensions.map(\.name) }),
                                                      models: calls.map(\.route.model.id).uniqued(), operation: context.operation,
                                                      warned: output.warnings)
            return output
        }
        guard let route = await liveRoutes().first(where: { $0.operation == context.operation && $0.model.id == context.model.id }) else {
            throw MESError(.modelUnavailable, "\(context.model.id) isn't enabled for \(context.operation).")
        }
        var output: RunOutput
        if context.descriptor.profile == AudioProfile.id { output = try await runAudio(route, context) }
        else if context.descriptor.profile == VideoProfile.id { output = try await runVideo(route, context) }
        else if context.descriptor.profile == MeshProfile.id { output = try await runMesh(route, context) }
        else if context.descriptor.profile == MotionProfile.id { output = try await runMotion(route, context) }
        else if context.descriptor.profile == ImageProfile.id { output = try await runOwnImage(route, context) }
        else { output = try await run(route, context) }
        output.warnings += Self.ignoredExtensions(context.extensions, options: await pluginOptions(),
                                                  taken: Set(route.extensions.map(\.name)), models: [route.model.id],
                                                  operation: context.operation, warned: output.warnings)
        return output
    }

    /// Every option a live plugin offer declares, whatever its operation.
    func pluginOptions() async -> Set<String> { Set(await liveRoutes().flatMap { $0.extensions.map(\.name) }) }

    /// One plugin offer, run as itself.
    func run(_ route: PluginRoute, _ context: RunContext) async throws -> RunOutput {
        let workerDirectory = context.outputDirectory.appending(path: "worker", directoryHint: .isDirectory)
        let inputs = try Self.inputPaths(context.inputs, writingTextTo: context.outputDirectory.appending(path: "worker-inputs",
                                                                                                          directoryHint: .isDirectory))
        // The offer's defaults (GPP-1 §4.3) under what the request sent.
        var params = route.manifestOffer.defaults?.objectValue ?? [:]
        for (key, value) in context.params { params[key] = value.gpp }
        let names = Set(route.extensions.map(\.name))
        let modelParams = context.extensions.filter { names.contains($0.key) }.mapValues(\.gpp)
        // Each adapter with the kind, format and source the worker fetches and applies (GPP-1 §3.3).
        let known = PluginOffers.adapters([route], registrations: (try? manager.database.adapters()) ?? [])
        let adapters: [GPPValue] = try context.adapters.map { choice in
            guard let adapter = known.first(where: { $0.card.id == choice.id }) else {
                throw MESError(.invalidRequest, "\(route.model.id) has no adapter \(choice.id).")
            }
            return adapter.runItem(strength: choice.strength)
        }
        let job = WorkerJob(
            job: context.jobID, pluginID: route.plugin.id, model: route.model.id, operation: route.operation,
            namedLane: context.extensions[Self.laneExtension]?.stringValue, lanes: route.manifestOffer.lanes,
            params: params, inputs: inputs, modelParams: modelParams, adapters: adapters, seed: context.param("seed")?.intValue,
            outputDir: workerDirectory)

        let chunks = Mutex<[[String: GPPValue]]>([])
        let ran = try await schedule(job, title: route.plugin.title, context: context) { line in
            if line["type"]?.stringValue == "chunk" { chunks.withLock { $0.append(line) } }
        }
        let outputs = try Self.producedOutputs(result: ran.result, chunks: chunks.withLock { $0 }, workerDirectory: workerDirectory,
                                               outputDirectory: context.outputDirectory, specs: context.descriptor.outputs)
        let effective = ran.result["effective"]?.objectValue?.mapValues(\.mes) ?? [:]
        var output = RunOutput(outputs: outputs, effective: effective,
                               seed: effective["seed"]?.intValue ?? context.param("seed")?.intValue)
        Self.attach(ran, plugin: route.plugin, model: route.model.id, operation: route.operation, to: &output)
        return output
    }

    /// Runs a job through the scheduler, reporting the worker's progress, and turns its refusals into MES errors. A stage of
    /// the worker's that is one of `phases`, the names the operation's profile has for the parts of a run, is the MES phase.
    func schedule(_ job: WorkerJob, title: String, phases: Set<String> = [], context: RunContext,
                  onLine: @escaping @Sendable ([String: GPPValue]) -> Void = { _ in }) async throws -> WorkerJobResult {
        let reporter = context.reporter
        let root = job.outputDir.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        return try await Self.schedule(job, scheduler: scheduler, title: title) { line in
            onLine(line)
            guard line["type"]?.stringValue == "progress" else { return }
            let step = line["step"]?.intValue, of = line["of"]?.intValue
            let stage = line["stage"]?.stringValue ?? "running"
            let preview = Self.preview(line, root: root)
            // The scheduler's load and download (MES §7.2 `preparing`), with what is being fetched; the worker's own
            // stages are `running`.
            let preparing = stage == "loading" || stage == "downloading"
            let message = Self.preparingMessage(line) ?? stage
            Task {
                await reporter.progress(preparing ? .preparing : .running, phase: phases.contains(stage) ? stage : nil, step: step, steps: of,
                                        fraction: line["fraction"]?.doubleValue, message: message)
                if let preview { await reporter.preview(preview.data, mediaType: preview.mediaType) }
            }
        }
    }

    /// What a client is told while a lane prepares: "downloading the weights: 4.2 of 19.0 GB", or the load. Nil for a
    /// worker's own stages.
    static func preparingMessage(_ line: [String: GPPValue]) -> String? {
        switch line["stage"]?.stringValue {
        case "downloading":
            guard let done = line["bytes_done"]?.doubleValue, let total = line["bytes_total"]?.doubleValue, total > 0 else {
                return "downloading the weights (first use)"
            }
            return String(format: "downloading the weights (first use): %.1f of %.1f GB", done / 1e9, total / 1e9)
        case "loading": return line["message"]?.stringValue ?? "loading the model"
        default: return nil
        }
    }

    /// A `progress` line's preview (GPP-1 §3.3): an image the worker wrote under the run's `output_dir`, read and deleted.
    /// One outside it, or that can't be read, is dropped: a preview is never worth failing a run for.
    static func preview(_ line: [String: GPPValue], root: String) -> (data: Data, mediaType: String)? {
        guard let preview = line["preview"]?.objectValue, let path = preview["path"]?.stringValue,
              let mediaType = preview["media_type"]?.stringValue, mediaType.hasPrefix("image/") else { return nil }
        let file = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL
        guard file.path.hasPrefix(root), let data = try? Data(contentsOf: file) else { return nil }
        try? FileManager.default.removeItem(at: file)
        return (data, mediaType)
    }

    /// The error reasons a worker may name with `invalid_request` (GPP-1 §3.5): the ones an MES profile registers for
    /// something only the model can tell. Any other is left out, so a plugin can't make up a reason clients would act on.
    static let workerReasons: Set<String> = [MotionProfile.Reason.personNotFound]

    /// Runs a job through the scheduler and turns its refusals into MES errors: a lane that doesn't fit is
    /// `no_capacity`, an unknown one `unsupported_parameter`, a worker's refusal of the request `invalid_request`.
    static func schedule(_ job: WorkerJob, scheduler: Scheduler, title: String,
                         onLine: @escaping @Sendable ([String: GPPValue]) -> Void) async throws -> WorkerJobResult {
        let ran: WorkerJobResult
        do {
            ran = try await scheduler.run(job, progress: onLine)
        } catch let refusal as LaneChoice.Refusal {
            switch refusal {
            case .unknownLane, .laneOff: throw MESError(.unsupportedParameter, refusal.description, param: Self.laneExtension)
            case .namedDoesNotFit, .nothingFits, .policy, .storageBelowFloor: throw MESError(.noCapacity, refusal.description)
            }
        } catch let failure as WorkerFailure {
            if failure.code == "cancelled" || Task.isCancelled { throw CancellationError() }
            if failure.code == "invalid_request" || failure.code == "unsupported_parameter" {
                // A refusal of what the request asked of the media (GPP-1 §3.5): the MES code the plugin names.
                let code = failure.detail?["mes_code"]?.stringValue.flatMap(MESErrorCode.init(rawValue:))
                    .flatMap { [.outOfLimits, .inputInvalid, .unsupportedParameter].contains($0) ? $0 : nil } ?? .invalidRequest
                // And the reason, where a profile registers one a client can act on (Motion's `person_not_found`).
                let reason = failure.detail?["reason"]?.stringValue.flatMap { Self.workerReasons.contains($0) ? $0 : nil }
                throw MESError(code, "\(title): \(failure.message)", reason: reason, param: failure.detail?["param"]?.stringValue)
            }
            throw MESError(.engineError, "\(title): \(failure.message)")
        } catch let refusal as PluginVerifier.Refusal {
            throw MESError(.modelUnavailable, refusal.description)
        }
        try Task.checkCancellation()
        return ran
    }

    /// The worker's side of the result: its `effective`, outputs and timing under `model_params["x-gaea.worker"]`, its
    /// warnings, a `lane_fallback` warning when a smaller lane ran (G-23), and the plugin version as the revision.
    /// The warning on a job whose worker died and that ran again (AB-A-0376). Not in a profile's registry; Base §10.1
    /// allows a code no registry defines, and clients show its message.
    static let workerRestartedCode = "worker_restarted"

    static func attach(_ ran: WorkerJobResult, plugin: InstalledPlugin, model: String, operation: String, to output: inout RunOutput) {
        var worker: [String: MESValue] = [
            "plugin": .string(plugin.id), "version": .string(plugin.version), "lane": .string(ran.lane),
            "operation": .string(operation),
        ]
        if let effective = ran.result["effective"] { worker["effective"] = effective.mes }
        if let outputs = ran.result["outputs"] { worker["outputs"] = outputs.mes }
        if let seconds = ran.result["seconds"]?.doubleValue { worker["seconds"] = .number(seconds) }
        // The lane's download and load, when this job had to (MES's prepare_ms is the job registry's to fill).
        if let prepare = ran.prepareSeconds { worker["prepare_seconds"] = .number((prepare * 1000).rounded() / 1000) }
        if ran.requeued { worker["requeued"] = true }
        var modelParams = output.effective["model_params"]?.objectValue ?? [:]
        modelParams["x-gaea.worker"] = .object(worker)
        output.effective["model_params"] = .object(modelParams)
        for warning in ran.result["warnings"]?.arrayValue ?? [] {
            if let code = warning["code"]?.stringValue, let message = warning["message"]?.stringValue {
                output.warnings.append(Warning(code: code, message: message, param: warning["param"]?.stringValue))
            }
        }
        if let message = ran.fallbackMessage {
            output.warnings.append(Warning(code: "lane_fallback", message: message, param: Self.laneExtension))
        }
        // The worker died during this job and Gaea ran it again on a new one (SRV-8). The job succeeded, but a client
        // should know (AB-A-0376): `gaea crashes` has the crash.
        if ran.requeued {
            output.warnings.append(Warning(code: Self.workerRestartedCode,
                                           message: "\(plugin.title)'s worker stopped during this job, and Gaea ran it again on a new one."))
        }
        output.revisions[model] = plugin.version
        // What ran (MES Base §10.1, RFC 0012; AB-A-0357): the stored precision of the lane's weights, which is the lane's
        // `resolved.quant` and not its id (`bf16-lowmem` is `bf16`), and the licence of the port's code.
        if let declared = plugin.model(model) {
            if let quant = declared.lanes.first(where: { $0.id == ran.lane })?.resolved.quant { output.quants[model] = quant.rawValue }
            output.portLicenses[model] = declared.package.license.portCodeLicense.identifier
        }
    }

    /// The normalizer's model calls on the result: the first call's worker facts under `x-gaea.worker` (with `calls` and
    /// their seconds summed when there were several), the worker's `x-` options in `effective`, its warnings except
    /// `size_snapped` (the normalizer's sizes stand), a `lane_fallback` warning, and the plugin version as the revision.
    static func attach(_ calls: [NormalizerScope.Call], to output: inout RunOutput) {
        guard let first = calls.first else { return }
        for call in calls {
            var one = RunOutput(outputs: [], effective: [:])
            attach(call.ran, plugin: call.route.plugin, model: call.route.model.id, operation: call.route.operation, to: &one)
            for warning in one.warnings where warning.code != "size_snapped"
                && !output.warnings.contains(where: { $0.code == warning.code && $0.message == warning.message }) {
                output.warnings.append(warning)
            }
            for (model, revision) in one.revisions { output.revisions[model] = revision }
            // Every call's, the helpers' too: a prompted extend runs its edit model and then the inpainter over the seam.
            for (model, quant) in one.quants { output.quants[model] = quant }
            for (model, license) in one.portLicenses { output.portLicenses[model] = license }
        }
        var worker = RunOutput(outputs: [], effective: [:])
        attach(first.ran, plugin: first.route.plugin, model: first.route.model.id, operation: first.route.operation, to: &worker)
        if var facts = worker.effective["model_params"]?.objectValue?["x-gaea.worker"]?.objectValue {
            if calls.count > 1 {
                facts["calls"] = .number(Double(calls.count))
                facts["seconds"] = .number(calls.compactMap { $0.ran.result["seconds"]?.doubleValue }.reduce(0, +))
                let prepared = calls.compactMap(\.ran.prepareSeconds)
                if !prepared.isEmpty { facts["prepare_seconds"] = .number((prepared.reduce(0, +) * 1000).rounded() / 1000) }
            }
            var modelParams = output.effective["model_params"]?.objectValue ?? [:]
            modelParams["x-gaea.worker"] = .object(facts)
            output.effective["model_params"] = .object(modelParams)
            for (key, value) in facts["effective"]?.objectValue ?? [:] where key.hasPrefix("x-") && output.effective[key] == nil {
                output.effective[key] = value
            }
        }
    }

    // MARK: - Spool

    /// The request's inputs as GPP sends them, spool paths (GPP-1 §1): files stay where the kit put them; text and JSON
    /// are written to files of their own under `directory`, since media never travels in JSON.
    static func inputPaths(_ inputs: [String: [RunInput]], writingTextTo directory: URL) throws -> [String: GPPValue] {
        var paths: [String: GPPValue] = [:]
        for (name, values) in inputs.sorted(by: { $0.key < $1.key }) {
            var list: [GPPValue] = []
            for (i, value) in values.enumerated() {
                switch value {
                case .file(let url, _):
                    list.append(.string(url.path))
                case .text(let text):
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    let url = directory.appending(path: "\(name)-\(i).txt")
                    try Data(text.utf8).write(to: url)
                    list.append(.string(url.path))
                case .data(let json):
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    let url = directory.appending(path: "\(name)-\(i).json")
                    try JSONEncoder().encode(json).write(to: url)
                    list.append(.string(url.path))
                }
            }
            paths[name] = list.count == 1 ? list[0] : .array(list)
        }
        return paths
    }

    /// A worker's outputs as the job's (GPP-1 §3.3): the `result`'s, plus any `chunk` the result doesn't list again, in
    /// order. A file must lie under the run's `output_dir`; it is moved into the job's output folder, never re-encoded.
    /// A `value` is a `data` output.
    static func producedOutputs(result: [String: GPPValue], chunks: [[String: GPPValue]], workerDirectory: URL,
                                outputDirectory: URL, specs: [OutputSpec]) throws -> [ProducedOutput] {
        var entries = result["outputs"]?.arrayValue ?? []
        let listed = Set(entries.compactMap { $0["path"]?.stringValue })
        let streamed = chunks.filter { $0["path"]?.stringValue.map { !listed.contains($0) } ?? false }
            .sorted { ($0["output"]?.stringValue ?? "", $0["index"]?.intValue ?? 0) < ($1["output"]?.stringValue ?? "", $1["index"]?.intValue ?? 0) }
        entries += streamed.map { chunk in
            .object(["name": chunk["output"] ?? .null, "path": chunk["path"] ?? .null, "media_type": chunk["media_type"] ?? .null])
        }

        let root = workerDirectory.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        var counts: [String: Int] = [:]
        var outputs: [ProducedOutput] = []
        for entry in entries {
            let name = entry["name"]?.stringValue ?? specs.first?.name ?? "output"
            if let value = entry["value"], entry["path"] == nil {
                outputs.append(.data(value.mes, name: name))
                continue
            }
            guard let path = entry["path"]?.stringValue else {
                throw MESError(.engineError, "The plugin returned an output with neither a path nor a value.")
            }
            let source = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL
            guard source.path.hasPrefix(root) else {
                throw MESError(.engineError, "The plugin wrote \(path), outside its output_dir.")
            }
            guard FileManager.default.fileExists(atPath: source.path) else {
                throw MESError(.engineError, "The plugin listed \(path), which doesn't exist.")
            }
            let mediaType = entry["media_type"]?.stringValue ?? "application/octet-stream"
            let index = counts[name, default: 0]
            counts[name] = index + 1
            let target = outputDirectory.appending(path: "\(name)-\(index).\(source.pathExtension.isEmpty ? "bin" : source.pathExtension)")
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: source, to: target)
            let kind = specs.first { $0.name == name }?.kind ?? (mediaType.hasPrefix("image/") ? .image
                : mediaType.hasPrefix("audio/") ? .audio : mediaType.hasPrefix("video/") ? .video : .data)
            let size = kind == .image || kind == .mask ? Self.pixelSize(target) : nil
            outputs.append(.file(target, name: name, kind: kind, mediaType: mediaType, width: size?.width, height: size?.height))
        }
        return outputs
    }

    /// An image's size from its header, without decoding it.
    static func pixelSize(_ url: URL) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return (width, height)
    }
}

extension PluginRoute {
    /// The model's lanes this offer may run on (GPP-1 §4.3: all of them unless the offer names some).
    var allowedLanes: [PluginManifest.Lane] {
        guard let lanes = manifestOffer.lanes else { return model.lanes }
        return model.lanes.filter { lanes.contains($0.id) }
    }
}

/// The plugins' models and offers, on or off, as the engine and the normalizer's host read them.
struct PluginOffers: Sendable {
    let manager: PluginManager
    let enablement: ModelEnablement
    /// The scheduler's whole budget: a model whose smallest lane needs more can never run on this Mac, so it isn't
    /// offered (LTX's max128 on a 32 or 64 GB Mac, AB-T-0405). The operator can change it while Gaea runs.
    var budget = BudgetValue(.max)
    var budgetBytes: UInt64 { budget.value }
    /// The operator's lanes switched off and caps (Gaea 1.5.0), applied to every route.
    var controls: OperatorControls?

    /// Whether some lane of `model` fits the budget with nothing else loaded.
    static func fits(_ model: PluginManifest.Model, budget: UInt64) -> Bool {
        (model.lanes.map(LaneChoice.need).min() ?? 0) <= budget
    }

    /// A helper an enabled plugin model serves (GPP-1 §4.4): an operation Gaea calls itself, such as the prompt rewrite.
    struct Helper: Sendable {
        var plugin: InstalledPlugin
        var model: PluginManifest.Model
        var helper: PluginManifest.Helper
    }

    /// The helpers of enabled plugins' enabled models, in install order.
    func liveHelpers() async -> [Helper] {
        var helpers: [Helper] = []
        for plugin in await manager.installed() {
            for helper in plugin.manifest.helpers ?? [] {
                guard let model = plugin.model(helper.model), isLive(plugin, model) else { continue }
                helpers.append(Helper(plugin: plugin, model: model, helper: helper))
            }
        }
        return helpers
    }


    /// Every model of every installed plugin, on or off, with the offer the console lists it under.
    public func catalog() async -> [PluginModelOffer] {
        var offers: [PluginModelOffer] = []
        for plugin in await manager.installed() {
            for model in plugin.manifest.models {
                let helper = plugin.manifest.helpers?.first { $0.model == model.id }
                let manifestOffer = plugin.manifest.offers.first { $0.modelID == model.id }
                guard let operation = helper?.operation ?? manifestOffer?.operation else { continue }
                offers.append(PluginModelOffer(plugin: plugin, model: model, offer: Self.offer(model, in: plugin), operation: operation,
                                               params: helper?.params ?? manifestOffer?.params))
            }
        }
        return offers
    }

    /// The catalog's offer for a model: `offer(_:)`, carrying the operator's acceptance its manifest offers ask for. An
    /// offer whose licence says `accepted_required` (the LTX-2 Community licence, VID-6) is opt-in even when MLXEngine
    /// counts the weights' licence as permissive: the operator accepts its terms by enabling it.
    static func offer(_ model: PluginManifest.Model, in plugin: InstalledPlugin) -> ModelOffer {
        var offer = Self.offer(model)
        let licenses = plugin.manifest.offers.filter { $0.modelID == model.id }
            .compactMap { try? JSONDecoder().decode(License.self, from: JSONEncoder().encode($0.model["license"] ?? .null)) }
        if let asked = licenses.first(where: { $0.acceptedRequired == true }) {
            offer.license.acceptedRequired = true
            offer.license.notice = offer.license.notice ?? asked.notice
            offer.license.termsURL = offer.license.termsURL ?? asked.termsURL
        }
        return offer
    }

    /// A model's offer as its package's licences give it: permissive only when every licence among its weights is
    /// (AB-A-0318: FastFrames' DiT is Apache-2.0 and its add-ons are Apple's research licence). The first licence that
    /// isn't permissive names the terms, and makes the model named-only and accepted-required.
    static func offer(_ model: PluginManifest.Model) -> ModelOffer {
        let declared = model.package.license
        let restricted = ([declared.weightLicense] + (declared.additionalWeightLicenses ?? [])).first { !$0.isPermissive }
        let weights = restricted ?? declared.weightLicense
        let permissive = restricted == nil
        let license = License(spdx: weights.identifier, commercialUse: permissive ? .yes : .no,
                              notice: weights.requiredDisplayText, acceptedRequired: permissive ? nil : true)
        let need = model.lanes.first(where: \.default).map(LaneChoice.need) ?? 0
        let memory: ModelOffer.MemoryClass = switch need {
        case ..<(4 << 30): .small
        case ..<(16 << 30): .medium
        case ..<(48 << 30): .large
        default: .xlarge
        }
        var offer = ModelOffer(id: model.id, title: model.title, license: license, memoryClass: memory, speedClass: .standard,
                               qualityTiers: [.draft, .standard, .best])
        offer.namedOnly = permissive ? nil : true
        // The port's code licence, so a client can show it before a job runs. It takes no part in notices or policy.
        offer.portLicense = declared.portCodeLicense.identifier
        return offer
    }

    /// Every installed plugin's offers of MES Image operations, on or off. An offer whose `model` isn't a valid MES
    /// offer, or that names a model the plugin doesn't declare, is left out and logged by the validator at build time.
    public func routes() async -> [PluginRoute] {
        var routes: [PluginRoute] = []
        for plugin in await manager.installed() {
            for manifestOffer in plugin.manifest.offers {
                let known = manifestOffer.profile == ImageProfile.id ? ImageProfile.operations.operations[manifestOffer.operation] != nil
                    : manifestOffer.profile == AudioProfile.id ? AudioProfile.operations.operations[manifestOffer.operation] != nil
                    : manifestOffer.profile == VideoProfile.id ? VideoProfile.operations.operations[manifestOffer.operation] != nil
                    : manifestOffer.profile == MeshProfile.id ? MeshProfile.operations.operations[manifestOffer.operation] != nil
                    : manifestOffer.profile == MotionProfile.id && MotionProfile.operations.operations[manifestOffer.operation] != nil
                guard known,
                      let id = manifestOffer.modelID, let model = plugin.model(id),
                      var offer = try? JSONDecoder().decode(ModelOffer.self, from: JSONEncoder().encode(manifestOffer.model))
                else { continue }
                if Self.offer(model).namedOnly == true { offer.namedOnly = true }
                // The port's code licence comes from the package, whatever the offer wrote (MES Base §6, RFC 0012).
                offer.portLicense = Self.offer(model).portLicense
                var route = PluginRoute(plugin: plugin, model: model, manifestOffer: manifestOffer, offer: offer)
                if let controls {
                    route.model = controls.applying(to: model, plugin: plugin.id)
                    (route.manifestOffer, route.offer) = OperatorControls.applying(controls.caps(plugin: plugin.id, model: id),
                                                                                   to: manifestOffer, offer: offer)
                }
                routes.append(route)
            }
        }
        return routes
    }

    func isLive(_ plugin: InstalledPlugin, _ model: PluginManifest.Model) -> Bool {
        let model = controls?.applying(to: model, plugin: plugin.id) ?? model
        return plugin.enabled && enablement.isEnabled(model.id, optIn: Self.offer(model, in: plugin).isOptIn)
            && !model.lanes.isEmpty && Self.fits(model, budget: budgetBytes)
    }

    func liveRoutes() async -> [PluginRoute] {
        await routes().filter { isLive($0.plugin, $0.model) }
    }
}

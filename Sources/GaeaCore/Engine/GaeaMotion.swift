import Foundation
import GaeaProtocol
import MESCore
import MESEngineCore

// MARK: - The Motion profile

/// The Motion profile (MES Motion 0.1, RFC 0016, media-engine-spec v0.21.0; AB-A-0440): a video of one person in, their
/// motion as a VRM Animation clip out. Every motion offer runs as itself, as audio, video and mesh offers do: MESKit
/// validates, gates and routes the request from the offers' own `supports` and `limits` (`MotionProfileRules`), and reads
/// each result's facts from its file. The worker runs its model and writes the clip; Gaea does what the profile asks of the
/// engine around it (GPP-1 §3.3.6):
///
/// - **The span** (§3.1): checked against the video's own length before a worker runs, and refused, never shortened.
/// - **The clip** (§1): read and held to the profile's conventions, so a worker's mistake is `engine_error` here and not a
///   character lying on its back in a client. It is never moved, turned or resampled.
/// - **Contacts** (§3.1): there exactly when the offer states them, with the clip's own rate and length.
/// - **Disclosure and licences** (§1.9, §1.10): `asset.extras.mes` and `asset.copyright` in the file.
extension GaeaEngine {
    /// One descriptor per Motion operation some enabled plugin offers.
    func motionDescriptors(_ routes: [PluginRoute]) -> [Descriptor] {
        let motion = routes.filter { $0.manifestOffer.profile == MotionProfile.id }
        return Set(motion.map(\.operation)).sorted().compactMap { operation in
            Self.motionDescriptor(operation, routes: motion.filter { $0.operation == operation })
        }
    }

    static func motionDescriptor(_ operation: String, routes: [PluginRoute]) -> Descriptor? {
        guard let spec = MotionProfile.operations.operations[operation], !routes.isEmpty else { return nil }
        let models = Self.audioModels(routes)
        let inputs = spec.inputs.sorted { $0.key < $1.key }.map { name, io in
            InputSpec(name: name, kind: io.kind, required: io.required ?? false, max: 1, mediaTypes: io.kind == .video ? videoInputTypes : nil,
                      notes: name == MotionProfile.Input.video ? "One person, the whole body in view, in one shot." : nil)
        }
        var properties: [String: MESValue] = [:]
        for (order, name) in spec.vocabulary.enumerated() {
            guard case .object(var schema)? = MotionProfile.vocabularySchema(name, operation: operation) else { continue }
            schema["x-mes-ui"] = .object(motionUI(name, order: order))
            properties[name] = .object(schema)
        }
        // `contacts` is listed when an offer makes it, and optional when another doesn't (§3.1).
        let contacts = models.map { statesContacts($0) }
        let outputs = spec.outputs.sorted { $0.key > $1.key }.compactMap { name, io -> OutputSpec? in
            guard name == MotionProfile.Output.contacts else {
                return OutputSpec(name: name, kind: io.kind, mediaTypes: [MotionProfile.mediaType], min: 1, max: 1)
            }
            guard contacts.contains(true) else { return nil }
            return OutputSpec(name: name, kind: io.kind, mediaTypes: ["application/json"], min: contacts.contains(false) ? 0 : 1, max: 1)
        }
        let tiers = QualityTier.allCases.filter { tier in models.contains { $0.qualityTiers.contains(tier) } }
        return Descriptor(
            operation: operation, profile: MotionProfile.id, profileVersion: MotionProfile.version,
            title: operation == MotionProfile.capture ? "Motion from a video" : operation, summary: nil, inputs: inputs,
            params: .object(["type": "object", "additionalProperties": false, "properties": .object(properties)]),
            outputs: outputs, limits: audioLimits(models), qualityTiers: tiers, models: models, remote: .init(possible: false))
    }

    /// The parts of a run Motion names (§3.1).
    static let motionPhases: Set<String> = {
        typealias P = MotionProfile.Phase
        return [P.track, P.points, P.features, P.motion, P.export]
    }()

    static func statesContacts(_ offer: ModelOffer) -> Bool { offer.supports(MotionProfile.SupportsKey.contacts)?.boolValue == true }

    static func motionUI(_ name: String, order: Int) -> [String: MESValue] {
        typealias P = MotionProfile.Param
        let labels = [P.start: "From (s)", P.end: "To (s)", P.subject: "Whom to follow", P.camera: "Camera", P.fov: "Field of view (°)"]
        var hints: [String: MESValue] = ["label": .string(labels[name] ?? name), "order": .number(Double(order))]
        switch name {
        case P.camera: hints["widget"] = "picker"
        case P.fov: hints["advanced"] = true
        case P.subject: hints["help"] = "A moment of the video, and a point on the person in it (0 to 1 from the top-left corner)."
        default: break
        }
        return hints
    }

    // MARK: Running

    /// One motion offer, run as itself.
    func runMotion(_ route: PluginRoute, _ context: RunContext) async throws -> RunOutput {
        typealias P = MotionProfile.Param
        let workerDirectory = context.outputDirectory.appending(path: "worker", directoryHint: .isDirectory)
        let inputDirectory = context.outputDirectory.appending(path: "worker-inputs", directoryHint: .isDirectory)
        let title = route.offer.title ?? route.model.title
        guard case .file(let url, _)? = context.inputs[MotionProfile.Input.video]?.first else {
            throw MESError(.invalidRequest, "Input 'video' is missing.", param: MotionProfile.Input.video)
        }
        let video = try await Self.workerVideo(url, name: "\(MotionProfile.Input.video)-0", into: inputDirectory)
        let facts = try await Self.videoFacts(video, name: MotionProfile.Input.video)
        var inputs = context.inputs
        inputs[MotionProfile.Input.video] = [.file(video, mediaType: "video/mp4")]

        var params = (route.manifestOffer.defaults?.objectValue ?? [:]).mapValues(\.mes)
        for (key, value) in context.params { params[key] = value }
        let span = try Self.motionSpan(&params, video: facts, model: route.offer, descriptor: context.descriptor)

        let names = Set(route.extensions.map(\.name))
        let modelParams = context.extensions.filter { names.contains($0.key) }.mapValues(\.gpp)
        let job = WorkerJob(
            job: context.jobID, pluginID: route.plugin.id, model: route.model.id, operation: route.operation,
            namedLane: context.extensions[Self.laneExtension]?.stringValue, lanes: route.manifestOffer.lanes,
            params: params.mapValues(\.gpp), inputs: try Self.inputPaths(inputs, writingTextTo: inputDirectory), modelParams: modelParams,
            seed: nil, outputDir: workerDirectory)
        let ran = try await schedule(job, title: route.plugin.title, phases: Self.motionPhases, context: context)

        let produced = try Self.producedOutputs(result: ran.result, chunks: [], workerDirectory: workerDirectory,
                                                outputDirectory: context.outputDirectory, specs: context.descriptor.outputs)
        let outputs = try Self.motionOutputs(produced, span: span, offer: route.offer, title: title, directory: context.outputDirectory)
        let effective = try Self.motionEffective(ran.result["effective"]?.objectValue?.mapValues(\.mes) ?? [:], params: params, title: title)
        var output = RunOutput(outputs: outputs, effective: effective)
        Self.attach(ran, plugin: route.plugin, model: route.model.id, operation: route.operation, to: &output)
        return output
    }

    /// What the worker is told beyond the request (GPP-1 §3.3.6): the span at both ends, inside the video and the offer's
    /// limit (422 `out_of_limits` otherwise), the camera (the request's, or the offer's first) and the subject's moment.
    static func motionSpan(_ params: inout [String: MESValue], video: VideoFacts, model: ModelOffer, descriptor: Descriptor) throws -> MotionSpan {
        typealias P = MotionProfile.Param
        // A file's length and its frames can disagree by a frame.
        let span = try MotionProfileRules.span(params, videoSeconds: video.durationSeconds, model: model, descriptor: descriptor,
                                               tolerance: max(0.05, 1 / max(video.frameRate, 1)))
        params[P.start] = .number(span.start)
        params[P.end] = .number(span.end)
        if params[P.camera] == nil {
            params[P.camera] = model.supports(MotionProfile.SupportsKey.camera)?.arrayValue?.first ?? .string(MotionProfile.Camera.still)
        }
        if var subject = MotionSubject(params[P.subject]), subject.timeSeconds == nil {
            subject.timeSeconds = span.start
            params[P.subject] = subject.json
        }
        return span
    }

    /// The worker's clip and contacts as the client gets them: the clip held to Motion §1 and stamped with its disclosure and
    /// licence, the contacts as a value. A worker that broke the profile, or its own offer, is `engine_error`.
    static func motionOutputs(_ produced: [ProducedOutput], span: MotionSpan, offer: ModelOffer, title: String,
                              directory: URL) throws -> [ProducedOutput] {
        guard let written = produced.first(where: { $0.name == MotionProfile.Output.motion }), let source = written.file,
              produced.count(where: { $0.name == MotionProfile.Output.motion }) == 1 else {
            throw MESError(.engineError, "\(title) returned no motion, or more than one.")
        }
        let file: MotionFile, facts: MotionFile.Facts
        do { file = try MotionFile(data: Data(contentsOf: source)); facts = try file.facts() } catch {
            throw MESError(.engineError, "\(title) wrote a motion Gaea can't read: \(error).")
        }
        var problems = file.problems(fingers: offer.supports(MotionProfile.SupportsKey.fingers)?.boolValue == true)
        if abs(facts.durationSeconds - span.seconds) > 0.05 + 1.5 / facts.fps {
            problems.append(String(format: "it is %.2f s long for a span of %.2f s", facts.durationSeconds, span.seconds))
        }
        guard problems.isEmpty else {
            throw MESError(.engineError, "\(title) wrote a motion that breaks MES Motion §1: \(problems.joined(separator: "; ")).")
        }
        var glb = file.glb
        stamp(&glb, license: offer.license, title: title, generated: true)
        let clip = directory.appending(path: "motion.\(MotionProfile.fileExtension)")
        try glb.data().write(to: clip)
        if clip != source { try? FileManager.default.removeItem(at: source) }
        var outputs = [ProducedOutput.motion(clip, name: MotionProfile.Output.motion)]

        let contacts = produced.first { $0.name == MotionProfile.Output.contacts }
        guard (contacts != nil) == statesContacts(offer) else {
            throw MESError(.engineError, "\(title) \(contacts == nil ? "returned no contacts, which its offer states" : "returned contacts its offer doesn't state").")
        }
        if let contacts {
            // A worker may write them to a file: a minute of them doesn't fit one GPP line (§1).
            guard let data = try contacts.file.map({ try Data(contentsOf: $0) }) ?? contacts.value.map({ try JSONEncoder().encode($0) }),
                  let read = try? JSONDecoder().decode(MotionContacts.self, from: data) else {
                throw MESError(.engineError, "\(title) wrote contacts Gaea can't read.")
            }
            var problems = read.problems
            if read.frames != facts.frames || abs(read.fps - facts.fps) > 0.01 {
                problems.append("contacts are \(read.frames) frames at \(read.fps) fps, and the motion \(facts.frames) at \(facts.fps)")
            }
            guard problems.isEmpty else {
                throw MESError(.engineError, "\(title) wrote contacts that break MES Motion §3.1: \(problems.joined(separator: "; ")).")
            }
            if let file = contacts.file { try? FileManager.default.removeItem(at: file) }
            outputs.append(.data(try JSONDecoder().decode(MESValue.self, from: JSONEncoder().encode(read)), name: MotionProfile.Output.contacts))
        }
        return outputs
    }

    /// `effective` as §3.1 has it: the worker's own report, and what Gaea sent it where it says nothing. `lost` is a list of
    /// gaps or absent, never empty, since MESKit warns `person_lost` exactly where it is there.
    static func motionEffective(_ reported: [String: MESValue], params: [String: MESValue], title: String) throws -> [String: MESValue] {
        typealias P = MotionProfile.Param
        var effective = reported
        for key in [P.start, P.end, P.camera, P.subject, P.fov] where effective[key] == nil { effective[key] = params[key] }
        if let lost = effective[MotionProfile.Effective.lost] {
            guard let gaps = MotionSpan.list(lost) else {
                throw MESError(.engineError, "\(title) reported lost stretches Gaea can't read.")
            }
            if gaps.isEmpty { effective[MotionProfile.Effective.lost] = nil }
        }
        return effective
    }
}

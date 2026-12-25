import Foundation
@testable import GaeaCore
import GaeaProtocol
import MESCore
import MESEngineCore
import MLXToolKit
import Testing

/// The Motion profile (MES Motion 0.1, RFC 0016; AB-A-0440): `motion.capture` offers served as themselves, the span Gaea
/// settles before a worker runs, and what it does with the worker's clip. The offer is the demo plugin's stand-in,
/// `demo-motion` (gaea-plugin-demo 0.7.0).
@Suite struct MotionTests {
    typealias P = MotionProfile.Param
    typealias K = MotionProfile.SupportsKey

    func route(model id: String = "demo-motion", _ change: (inout ModelOffer) -> Void = { _ in }) throws -> PluginRoute {
        let data = try Data(contentsOf: repoRoot.appending(path: "Tests/Fixtures/manifests/demo-0.7.0.json"))
        let manifest = try JSONDecoder().decode(PluginManifest.self, from: data)
        let offer = try #require(manifest.offers.first { $0.operation == MotionProfile.capture })
        var mes = try JSONDecoder().decode(ModelOffer.self, from: JSONEncoder().encode(offer.model))
        mes.id = id
        change(&mes)
        let plugin = InstalledPlugin(id: manifest.id, version: manifest.version, title: manifest.title, repo: manifest.repo, enabled: true, trusted: true,
                                     bundle: URL(fileURLWithPath: "/nonexistent"), manifest: manifest, manifestData: data)
        var model = try #require(plugin.model("demo-motion"))
        model.id = id
        return PluginRoute(plugin: plugin, model: model, manifestOffer: offer, offer: mes)
    }

    func descriptor(_ routes: [PluginRoute]) throws -> Descriptor { try #require(GaeaEngine.motionDescriptor(MotionProfile.capture, routes: routes)) }

    func folder() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "gaea-motion-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// A clip of somebody standing still, by Motion §1, with the hips `height` up, and what `change` does to it.
    func clip(frames: Int = 45, fps: Double = 30, height: Double = 0.95, fingers: Bool = false, change: (inout GLB) -> Void = { _ in }) throws -> Data {
        let still = [[Double]](repeating: [0, 0, 0, 1], count: frames)
        func bone(_ name: String, _ parent: String?, _ offset: [Double]) -> MotionFile.Bone { .init(name, parent: parent, offset: offset, turns: still) }
        var bones = [bone("hips", nil, [0, height, 0]), bone("spine", "hips", [0, 0.12, 0]), bone("chest", "spine", [0, 0.15, 0]), bone("neck", "chest", [0, 0.22, 0]),
                     bone("head", "neck", [0, 0.09, 0])]
        for (side, x) in [("left", 1.0), ("right", -1.0)] {
            bones += [bone("\(side)UpperArm", "chest", [0.18 * x, 0.15, 0]), bone("\(side)LowerArm", "\(side)UpperArm", [0.28 * x, 0, 0]),
                      bone("\(side)Hand", "\(side)LowerArm", [0.25 * x, 0, 0]), bone("\(side)UpperLeg", "hips", [0.09 * x, -0.05, 0]),
                      bone("\(side)LowerLeg", "\(side)UpperLeg", [0, -0.41, 0]), bone("\(side)Foot", "\(side)LowerLeg", [0, -0.41, 0])]
        }
        if fingers { bones.append(bone("leftIndexProximal", "leftHand", [0.09, 0, 0])) }
        var glb = MotionFile.file(name: "Motion", bones: bones, hips: [[Double]](repeating: [0, height, 0], count: frames), fps: fps, model: "Demo motion")
        change(&glb)
        return try glb.data()
    }

    func contacts(frames: Int = 45, fps: Double = 30) -> MESCore.MotionContacts {
        MESCore.MotionContacts(fps: fps, frames: frames, bones: ["leftFoot", "rightFoot"], still: [[Double]](repeating: [1, 1], count: frames))
    }

    /// What a worker produced, as `producedOutputs` hands it on: the clip a file, the contacts a file or a value.
    func served(_ data: Data, contacts: MESCore.MotionContacts?, contactsAsFile: Bool = false, span: MotionSpan = .init(start: 0.5, end: 2),
                offer: ModelOffer? = nil) throws -> [ProducedOutput] {
        let dir = try folder(), file = dir.appending(path: "worker.vrma")
        try data.write(to: file)
        var produced = [ProducedOutput.motion(file, name: MotionProfile.Output.motion)]
        if let contacts {
            let json = try JSONEncoder().encode(contacts)
            if contactsAsFile {
                let url = dir.appending(path: "worker-contacts.json")
                try json.write(to: url)
                var output = ProducedOutput.data(.null, name: MotionProfile.Output.contacts)
                output.value = nil
                output.file = url
                produced.append(output)
            } else {
                produced.append(.data(try JSONDecoder().decode(MESValue.self, from: json), name: MotionProfile.Output.contacts))
            }
        }
        return try GaeaEngine.motionOutputs(produced, span: span, offer: try offer ?? route().offer, title: "Demo motion", directory: dir)
    }

    func refusal(_ body: () throws -> Void) -> MESError? {
        do { try body(); return nil } catch { return error as? MESError }
    }

    // MARK: The manifest and the descriptor

    /// A plugin whose package has the engine's `motionCapture` capability (contract 1.72.0) decodes. A Gaea on
    /// mlx-engine-swift before 0.88.0 can't read it.
    @Test func aMotionManifestDecodes() throws {
        let route = try route()
        let surface = try #require(route.model.package.surfaces.first)
        #expect(surface.capability == .motionCapture && surface.motionCaptureControls?.maxSeconds == 60)
        #expect(route.manifestOffer.profile == MotionProfile.id && route.offer.limits?.value(MotionProfile.maxDuration) == 60)
    }

    @Test func theDescriptorIsTheProfilesTable() throws {
        let d = try descriptor([route()])
        #expect(d.profile == "motion" && d.profileVersion == MotionProfile.version && d.title == "Motion from a video")
        #expect(d.inputs.map(\.name) == ["video"] && d.inputs[0].kind == .video && d.inputs[0].required && d.inputs[0].max == 1)
        #expect(Set((d.params["properties"]?.objectValue ?? [:]).keys) == [P.start, P.end, P.subject, P.camera, P.fov])
        #expect(d.params["additionalProperties"]?.boolValue == false)
        #expect(d.outputs.map(\.name) == ["motion", "contacts"] && d.outputs[0].kind == .motion && d.outputs[0].mediaTypes == ["model/gltf-binary"])
        #expect(d.outputs[1].min == 1, "the only offer makes contacts")
        #expect(GaeaEngine.motionDescriptor(MotionProfile.capture, routes: []) == nil)
        #expect(GaeaEngine.motionDescriptor("motion.nonesuch", routes: [try route()]) == nil)
    }

    /// `contacts` is listed when an offer makes it, optional when another doesn't, and left out when none does (§3.1).
    @Test func contactsAreListedByWhatTheOffersState() throws {
        let without = try route(model: "quiet") { $0.supports?[K.contacts] = false }
        #expect(try descriptor([route(), without]).outputs.map(\.min) == [1, 0])
        #expect(try descriptor([without]).outputs.map(\.name) == ["motion"])
    }

    // MARK: The span

    func settled(_ params: [String: MESValue], seconds: Double = 8, fps: Double = 30, model: ModelOffer? = nil) throws -> [String: MESValue] {
        let route = try route()
        var params = params
        let video = GaeaEngine.VideoFacts(durationSeconds: seconds, frameRate: fps, frames: Int(seconds * fps), width: 640, height: 360, codec: "avc1", audio: nil, container: "mp4")
        _ = try GaeaEngine.motionSpan(&params, video: video, model: model ?? route.offer, descriptor: descriptor([route]))
        return params
    }

    /// The worker always has both ends, the camera and the subject's moment (GPP-1 §3.3.6).
    @Test func theWorkerIsToldTheWholeSpan() throws {
        let whole = try settled([:])
        #expect(whole[P.start]?.numberValue == 0 && whole[P.end]?.numberValue == 8 && whole[P.camera]?.stringValue == "still")
        #expect(whole[P.subject] == nil && whole[P.fov] == nil, "nothing the request didn't say")
        let part = try settled([P.start: 2.5, P.end: 6, P.subject: ["x": 0.25, "y": 0.5], P.fov: 60])
        #expect(part[P.start]?.numberValue == 2.5 && part[P.end]?.numberValue == 6 && part[P.fov]?.numberValue == 60)
        #expect(MotionSubject(part[P.subject]) == MotionSubject(timeSeconds: 2.5, x: 0.25, y: 0.5))
        let later = try settled([P.start: 2.5, P.subject: ["time_s": 4, "x": 0.25, "y": 0.5]])
        #expect(MotionSubject(later[P.subject])?.timeSeconds == 4)
        // An end a frame past the file's own length is the file's end; the camera is the offer's first.
        #expect(try settled([P.end: 8.03])[P.end]?.numberValue == 8)
        #expect(try settled([:], model: route { $0.supports?[K.camera] = ["free", "still"] }.offer)[P.camera]?.stringValue == "free")
    }

    @Test func aSpanPastTheVideoOrTheOfferIsRefusedBeforeTheWorkerRuns() throws {
        for (params, seconds, param) in [([P.end: 9], 8.0, P.end), ([P.start: 8], 8, P.start), ([:], 75, "video"), ([P.start: 5, P.end: 70], 75, P.end)] as [([String: MESValue], Double, String)] {
            let error = refusal { _ = try settled(params, seconds: seconds) }
            #expect(error?.code == MESErrorCode.outOfLimits.rawValue && error?.param == param, "\(params) of \(seconds) s: \(String(describing: error))")
        }
        #expect(try settled([P.start: 10, P.end: 70], seconds: 75)[P.end]?.numberValue == 70, "a minute of a longer video")
    }

    // MARK: What the worker made

    @Test func theClipIsStampedAndOtherwiseUntouched() throws {
        let data = try clip(), before = try GLB(data: data)
        let outputs = try served(data, contacts: contacts())
        #expect(outputs.map(\.name) == ["motion", "contacts"] && outputs[0].kind == .motion)
        let url = try #require(outputs[0].file), after = try GLB(data: Data(contentsOf: url))
        #expect(url.lastPathComponent == "motion.vrma" && after.bin == before.bin)
        for (key, value) in before.json where key != "asset" { #expect(after.json[key] == value, "\(key) changed") }
        #expect(after.mesExtras["ai_generated"] == true && after.mesExtras["model"] == "Demo motion")
        #expect(after.asset["generator"]?.stringValue == "Gaea \(Gaea.version) (Demo motion)")
        let folder = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        #expect(folder == ["motion.vrma"], "the worker's own file is gone")
    }

    /// Contacts come as a value or as a file (a minute of them doesn't fit a GPP line), and go out as a value either way.
    @Test func contactsAreServedAsAValueHoweverTheyCame() throws {
        for asFile in [false, true] {
            let output = try #require(try served(clip(), contacts: contacts(), contactsAsFile: asFile).last)
            #expect(output.kind == .data && output.file == nil)
            #expect(try JSONDecoder().decode(MESCore.MotionContacts.self, from: JSONEncoder().encode(#require(output.value))) == contacts())
        }
    }

    /// A worker's mistake is `engine_error`, not a clip that lies on its back in a client.
    @Test func aWorkersMistakeIsNotServed() throws {
        let silent = try route { $0.supports?[K.contacts] = false }.offer
        func broken(_ what: String, _ data: Data, contacts given: MESCore.MotionContacts?, offer: ModelOffer? = nil) {
            let error = refusal { _ = try served(data, contacts: given, offer: offer) }
            #expect(error?.code == MESErrorCode.engineError.rawValue, "\(what): \(String(describing: error))")
        }
        broken("half as long as the span", try clip(frames: 22), contacts: contacts(frames: 22))
        broken("hovering", try clip(height: 1.4), contacts: contacts())
        broken("fingers its offer doesn't state", try clip(fingers: true), contacts: contacts())
        broken("a bone missing", try clip { $0.json["extensions"] = ["VRMC_vrm_animation": ["specVersion": "1.0", "humanoid": ["humanBones": ["hips": ["node": 0]]]]] }, contacts: contacts())
        broken("no VRM Animation", try clip { $0.json["extensions"] = nil }, contacts: contacts())
        broken("not a GLB", Data("not a clip".utf8), contacts: contacts())
        broken("no contacts", try clip(), contacts: nil)
        broken("contacts of another length", try clip(), contacts: contacts(frames: 44))
        broken("contacts at another rate", try clip(), contacts: contacts(fps: 24))
        broken("contacts its offer doesn't state", try clip(), contacts: contacts(), offer: silent)
        #expect(try served(clip(), contacts: nil, offer: silent).map(\.name) == ["motion"])
        #expect(try served(clip(fingers: true), contacts: contacts(), offer: route { $0.supports?[K.fingers] = true }.offer).count == 2)
        let error = refusal { _ = try GaeaEngine.motionOutputs([], span: .init(start: 0, end: 1), offer: silent, title: "Demo motion", directory: folder()) }
        #expect(error?.code == MESErrorCode.engineError.rawValue, "no motion at all")
    }

    // MARK: What it reports

    @Test func effectiveIsFilledFromWhatRan() throws {
        let sent: [String: MESValue] = [P.start: 1, P.end: 3, P.camera: "still"]
        let filled = try GaeaEngine.motionEffective([P.fov: 53, "lost": []], params: sent, title: "Demo motion")
        #expect(filled == [P.start: 1, P.end: 3, P.camera: "still", P.fov: 53], "an empty lost is no gap")
        let gaps: MESValue = [["start_s": 1.5, "end_s": 2]]
        #expect(try GaeaEngine.motionEffective(["lost": gaps], params: sent, title: "Demo motion")["lost"] == gaps)
        #expect(refusal { _ = try GaeaEngine.motionEffective(["lost": "a while"], params: sent, title: "Demo motion") }?.code == MESErrorCode.engineError.rawValue)
    }

    /// Only a reason a profile names reaches a client (GPP-1 §3.5).
    @Test func theReasonsAWorkerMayName() {
        #expect(GaeaEngine.workerReasons == ["person_not_found"])
    }
}

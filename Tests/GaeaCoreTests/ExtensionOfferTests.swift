import Foundation
import GaeaProtocol
import MESCore
import Testing
@testable import GaeaCore

/// A plugin option is listed only on the operations whose offers take it, and one a model doesn't take is reported
/// rather than dropped (AB-A-0388: SenseNova's `x-sensenova.think` was listed on image.edit, never sent, never warned).
@Suite struct ExtensionOfferTests {
    /// Z-Image's offers have the same shape: `x-zimage.shift` on image.generate, nothing on image.edit.
    func routes() throws -> [PluginRoute] {
        let data = try Data(contentsOf: repoRoot.appending(path: "examples/v1/manifest/z-image.json"))
        let manifest = try JSONDecoder().decode(PluginManifest.self, from: data)
        let plugin = InstalledPlugin(id: manifest.id, version: manifest.version, title: manifest.title, repo: manifest.repo, enabled: true,
                                     trusted: true, bundle: URL(fileURLWithPath: "/nonexistent"), manifest: manifest, manifestData: data)
        return try manifest.offers.map { offer in
            let id = try #require(offer.modelID)
            return PluginRoute(plugin: plugin, model: try #require(plugin.model(id)), manifestOffer: offer,
                        offer: try JSONDecoder().decode(ModelOffer.self, from: JSONEncoder().encode(offer.model)))
        }
    }

    @Test func anOptionIsListedOnlyWhereItsOfferRuns() throws {
        let all = try routes()
        func names(_ operation: String) -> [String] { GaeaEngine.callable(all, for: operation).flatMap { $0.extensions.map(\.name) } }
        #expect(names("image.generate") == ["x-zimage.shift"])
        #expect(names("image.edit") == [])
        // Fill, extend and erase run on the edit models and the inpainter, never on generate's offer.
        for operation in ["image.fill", "image.extend", "image.erase"] {
            #expect(GaeaEngine.callable(all, for: operation).map(\.operation) == ["image.edit"], "\(operation)")
        }
    }

    @Test func anOptionNoModelTookIsReported() {
        let sent: [String: MESValue] = ["x-sensenova.think": true, "x-gaea.lane": "int8", "x-sensenova.steps": 8,
                                        "x-pixelagency.creative": ["creativity": 0.5]]
        let options: Set = ["x-sensenova.think", "x-sensenova.steps", "x-zimage.shift"]
        let warnings = GaeaEngine.ignoredExtensions(sent, options: options, taken: ["x-sensenova.steps"], models: ["sensenova-u1"],
                                                   operation: "image.edit", warned: [])
        #expect(warnings.map(\.code) == ["param_ignored"])
        #expect(warnings.first?.param == "x-sensenova.think")
        #expect(warnings.first?.message == "sensenova-u1 doesn't take x-sensenova.think on image.edit, so it was not used.")
        // The worker's own warning about it stands alone.
        let worker = Warning(code: "param_ignored", message: "Think mode needs the base model.", param: "x-sensenova.think")
        #expect(GaeaEngine.ignoredExtensions(sent, options: options, taken: [], models: ["sensenova-u1-fast"], operation: "image.generate",
                                            warned: [worker]).map(\.param) == ["x-sensenova.steps"])
        // Everything taken, nothing to say; Gaea's and the normalizer's own never count.
        #expect(GaeaEngine.ignoredExtensions(sent, options: options, taken: ["x-sensenova.think", "x-sensenova.steps"],
                                            models: ["sensenova-u1"], operation: "image.generate", warned: []).isEmpty)
        // No call at all.
        #expect(GaeaEngine.ignoredExtensions(["x-zimage.shift": 3], options: options, taken: [], models: [], operation: "image.upscale",
                                            warned: []).first?.message == "No model call took x-zimage.shift on image.upscale, so it was not used.")
    }
}

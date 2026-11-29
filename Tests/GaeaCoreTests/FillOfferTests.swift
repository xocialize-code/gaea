import Foundation
import GaeaProtocol
import MESCore
import PixelAgencyNormalizer
import Testing
@testable import GaeaCore

/// Which models fill, extend and erase are offered with (AB-A-0267): only what this server can finish.
@Suite struct FillOfferTests {
    func offer(_ id: String, tiers: [QualityTier] = [.standard], namedOnly: Bool = false) -> ModelOffer {
        var offer = ModelOffer(id: id, title: id, license: License(spdx: "Apache-2.0", commercialUse: .yes), memoryClass: .large,
                               speedClass: .fast, qualityTiers: tiers)
        offer.namedOnly = namedOnly ? true : nil
        return offer
    }

    func descriptor(_ operation: String, _ models: [ModelOffer]) -> Descriptor {
        Descriptor(operation: operation, profile: ImageProfile.id, profileVersion: ImageProfile.version, title: operation, summary: nil,
                   inputs: [], params: ["type": "object"], outputs: [],
                   limits: nil, qualityTiers: QualityTier.allCases, models: models, remote: .init(possible: false))
    }

    @Test func aRegeneratingModelIsNotOfferedOnFillExtendOrErase() {
        let models = [offer("lama-inpaint", tiers: QualityTier.allCases), offer("klein-4b", tiers: [.draft]), offer("z-image-turbo", namedOnly: true)]
        for operation in ["image.fill", "image.extend", "image.erase"] {
            let narrowed = GaeaEngine.finishable(descriptor(operation, models), regenerators: ["z-image-turbo", "z-image"], hasInpainter: true)
            #expect(narrowed?.models.map(\.id) == ["lama-inpaint", "klein-4b"], "\(operation)")
        }
        // Its own operations keep it.
        let edit = GaeaEngine.finishable(descriptor("image.edit", models), regenerators: ["z-image-turbo"], hasInpainter: false)
        #expect(edit?.models.count == 3)
    }

    /// A model that takes a mask of its own (`supports.masked_edit`, AB-A-0299) stays on fill and extend even when it
    /// can't follow the marker (Fibo 2.0 crops to a trained aspect ratio). Erase still goes by the marker.
    @Test func aMaskedEditorStaysOnFillAndExtendButNotErase() {
        let models = [offer("lama-inpaint", tiers: QualityTier.allCases), offer("fibo-2-edit-turbo", namedOnly: true), offer("z-image-turbo", namedOnly: true)]
        let regenerators: Set = ["fibo-2-edit-turbo", "z-image-turbo"], masked: Set = ["fibo-2-edit-turbo"]
        for operation in ["image.fill", "image.extend"] {
            let narrowed = GaeaEngine.finishable(descriptor(operation, models), regenerators: regenerators, maskedEditors: masked, hasInpainter: true)
            #expect(narrowed?.models.map(\.id) == ["lama-inpaint", "fibo-2-edit-turbo"], "\(operation)")
        }
        let erase = GaeaEngine.finishable(descriptor("image.erase", models), regenerators: regenerators, maskedEditors: masked, hasInpainter: true)
        #expect(erase?.models.map(\.id) == ["lama-inpaint"])
        // Extend keeps its rule: no inpainter, no extend, masked editor or not. Fill with only a masked editor is offered.
        let alone = [offer("fibo-2-edit-turbo", namedOnly: true)]
        #expect(GaeaEngine.finishable(descriptor("image.extend", alone), regenerators: masked, maskedEditors: masked, hasInpainter: false) == nil)
        #expect(GaeaEngine.finishable(descriptor("image.fill", alone), regenerators: masked, maskedEditors: masked, hasInpainter: false)?.models.count == 1)
        // The key alone, with no image_to_image beside it, changes nothing here.
        #expect(GaeaEngine.finishable(descriptor("image.erase", alone), regenerators: [], maskedEditors: masked, hasInpainter: true)?.models.count == 1)
    }

    /// The normalizer's fact comes from the key on the plugin's image.edit offer (`ModelCard.maskedEdit`).
    @Test func theCardsMaskedEditFactComesFromTheEditOffersKey() throws {
        func card(_ supports: [String: Bool]?) throws -> PixelAgencyNormalizer.ModelCard {
            var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: repoRoot.appending(path: "examples/v1/manifest/z-image.json"))) as? [String: Any])
            var offers = try #require(json["offers"] as? [[String: Any]])
            let edit = try #require(offers.firstIndex { $0["operation"] as? String == "image.edit" })
            offers[edit]["supports"] = supports
            // The key on another operation's offer means nothing.
            let generate = try #require(offers.firstIndex { $0["operation"] as? String == "image.generate" })
            if supports == nil { offers[generate]["supports"] = ["masked_edit": true] }
            json["offers"] = offers
            let data = try JSONSerialization.data(withJSONObject: json)
            let manifest = try JSONDecoder().decode(PluginManifest.self, from: data)
            let plugin = InstalledPlugin(id: manifest.id, version: manifest.version, title: manifest.title, repo: manifest.repo, enabled: true,
                                         trusted: true, bundle: URL(fileURLWithPath: "/nonexistent"), manifest: manifest, manifestData: data)
            let model = try #require(manifest.offers[edit].modelID)
            let routes = try manifest.offers.filter { $0.modelID == model }.map { offer in
                PluginRoute(plugin: plugin, model: try #require(plugin.model(model)), manifestOffer: offer,
                            offer: try JSONDecoder().decode(ModelOffer.self, from: JSONEncoder().encode(offer.model)))
            }
            return GaeaModelHost.card(try #require(routes.first), all: routes)
        }
        #expect(try card(["image_to_image": true, "masked_edit": true]).maskedEdit)
        #expect(try !card(["image_to_image": true]).maskedEdit)
        #expect(try !card(nil).maskedEdit)
    }

    @Test func withOnlyRegeneratorsTheOperationIsNotOffered() {
        let models = [offer("z-image", namedOnly: true), offer("z-image-turbo", namedOnly: true)]
        #expect(GaeaEngine.finishable(descriptor("image.fill", models), regenerators: ["z-image", "z-image-turbo"], hasInpainter: false) == nil)
        #expect(GaeaEngine.finishable(descriptor("image.extend", models), regenerators: ["z-image", "z-image-turbo"], hasInpainter: false) == nil)
    }

    @Test func extendNeedsTheInpainterAndFillWithAnEditorDoesNot() {
        let klein = [offer("klein-4b", tiers: [.draft, .standard])]
        #expect(GaeaEngine.finishable(descriptor("image.extend", klein), regenerators: [], hasInpainter: false) == nil)
        #expect(GaeaEngine.finishable(descriptor("image.extend", klein), regenerators: [], hasInpainter: true)?.models.count == 1)
        let fill = GaeaEngine.finishable(descriptor("image.fill", klein), regenerators: [], hasInpainter: false)
        #expect(fill?.models.map(\.id) == ["klein-4b"])
        // The tiers follow the models left.
        #expect(fill?.qualityTiers == [.draft, .standard])
    }

    @Test func theFallbackErrorNamesWhatIsMissing() {
        #expect(GaeaModelHost.noDefault("image.fill").contains("gaea-plugin-forge"))
        #expect(GaeaModelHost.noDefault("image.describe") == "No plugin model offers image.describe without being named.")
    }
}

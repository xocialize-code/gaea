import Foundation
import GaeaOperator
import GaeaProtocol
import MESEngineKit
import Testing
@testable import GaeaCore

/// The starter set (G-33, AB-T-0731): what it offers on a budget, read from the released manifests of its two plugins.
@Suite struct StarterTests {
    static func manifest(_ name: String) throws -> PluginManifest {
        try JSONDecoder().decode(PluginManifest.self, from: Data(contentsOf: repoRoot.appending(path: "Tests/Fixtures/manifests/\(name).json")))
    }

    /// A folder that has nothing in it: every model's weights read as missing.
    static let emptyRoot = FileManager.default.temporaryDirectory.appending(path: "gaea-starter-\(UUID().uuidString)")

    static func preview(budget: UInt64, installed: Set<String> = [], root: URL = emptyRoot) throws -> StarterPreview {
        let manifests = ["com.xocialize.gaea.flux2-klein": try manifest("flux2-klein-0.5.0"), "com.xocialize.gaea.forge": try manifest("forge-0.2.2")]
        return StarterPreview(modelsRoot: root.path, freeBytes: 100_000_000_000, budgetBytes: budget, plugins: StarterSet.entries.map { entry in
            StarterPreview.Plugin(id: entry.id, title: entry.title, purpose: entry.purpose, repository: entry.repository,
                                  installedVersion: installed.contains(entry.id) ? manifests[entry.id]?.version : nil,
                                  version: manifests[entry.id]?.version, bundleBytes: 50_000_000, problem: nil,
                                  models: entry.fetch.map { StarterSet.preview($0, manifest: manifests[entry.id], budget: budget, root: root) })
        })
    }

    @Test func theSetIsOursAndNamesModelsItsPluginsHave() throws {
        #expect(Set(StarterSet.entries.map(\.id)).count == StarterSet.entries.count)
        for entry in StarterSet.entries {
            #expect(entry.team == GPP.trustedTeam, "each entry is pinned to Gaea's team")
            #expect(entry.repository.hasPrefix("https://github.com/xocialize-code/gaea-plugin-"))
            #expect(PluginRepository(entry.repository) != nil)
        }
        let klein = try Self.manifest("flux2-klein-0.5.0"), forge = try Self.manifest("forge-0.2.2")
        for (entry, manifest) in zip(StarterSet.entries, [klein, forge]) {
            #expect(entry.id == manifest.id && manifest.team == entry.team)
            for fetch in entry.fetch {
                let model = try #require(manifest.models.first { $0.id == fetch.model }, "\(fetch.model) is in \(manifest.id)")
                #expect(model.lanes.allSatisfy { $0.resolved.materialization == .engine }, "its weights download without loading")
            }
        }
    }

    /// The default budget of a 128 GB Mac: everything fits on the default lanes, and all of it downloads.
    @Test func aLargeMacGetsBothPluginsOnTheirDefaultLanes() throws {
        let preview = try Self.preview(budget: 96_000_000_000)
        #expect(preview.plugins.allSatisfy { $0.fits && $0.addable })
        #expect(preview.plugins[0].models.map(\.lane) == ["bf16", "bf16"])
        #expect(preview.plugins[1].models.map(\.lane) == ["fp16"])
        #expect(preview.defaultFetch == ["klein-4b", "klein-4b-rdm", "lama-inpaint"])
        #expect(preview.downloadBytes(fetching: preview.defaultFetch) == 16_100_000_000 * 2 + 210_000_000 + 100_000_000)
        #expect(preview.shortfall(fetching: preview.defaultFetch) == nil)
        #expect(!preview.complete)
    }

    /// Three quarters of a 32 GB Mac: Klein fits on a smaller lane, which downloads the same weights.
    @Test func a32GBMacGetsKleinOnASmallerLane() throws {
        let preview = try Self.preview(budget: 24_000_000_000)
        let klein = preview.plugins[0]
        #expect(klein.fits && klein.models.map(\.lane) == ["int8", "int8"])
        #expect(klein.models[0].needBytes == 22_700_000_000)
        #expect(preview.defaultFetch.contains("klein-4b"))
    }

    /// Three quarters of a 24 GB Mac: no Klein lane fits, so the set is Forge alone and says what Klein needs.
    @Test func aSmallMacGetsForgeAlone() throws {
        let preview = try Self.preview(budget: 18_000_000_000)
        let klein = preview.plugins[0], forge = preview.plugins[1]
        #expect(!klein.fits && !klein.addable && klein.models.allSatisfy { $0.lane == nil })
        #expect(klein.needBytes == 20_500_000_000, "the smallest Klein lane's charge, for the window to say")
        #expect(forge.fits && forge.addable)
        #expect(preview.defaultFetch == ["lama-inpaint"])
        #expect(preview.downloadBytes(fetching: preview.defaultFetch) == 210_000_000 + 50_000_000, "Klein's bundle isn't downloaded")
        let text = GaeaHost.describe(preview)
        #expect(text.contains("not offered here: it needs a budget of 20.5 GB"))
    }

    /// Weights already under the models root aren't downloaded again, and a set with nothing left says so.
    @Test func weightsThatAreThereAreNotFetched() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "gaea-starter-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        for repo in ["mlx-community--FLUX.2-klein-4B-bf16", "mlx-community--FlowUpscaler-bf16", "mlx-community--LaMa-fp32",
                     "mlx-community--MI-GAN-512-places2-fp16"] {
            try FileManager.default.createDirectory(at: root.appending(path: "models--\(repo)"), withIntermediateDirectories: true)
        }
        var preview = try Self.preview(budget: 96_000_000_000, root: root)
        #expect(preview.plugins[0].models.map(\.present) == [true, false], "the one-step model has a repo of its own")
        #expect(preview.plugins[1].models.map(\.present) == [true])
        #expect(preview.defaultFetch == ["klein-4b-rdm"])
        try FileManager.default.createDirectory(at: root.appending(path: "models--mlx-community--FLUX.2-klein-4B-1step-RDM-bf16"),
                                                withIntermediateDirectories: true)
        preview = try Self.preview(budget: 96_000_000_000, installed: Set(StarterSet.entries.map(\.id)), root: root)
        #expect(preview.complete && preview.defaultFetch.isEmpty)
        #expect(GaeaHost.describe(preview).contains("Nothing to add"))
    }

    /// A volume without the room is said before anything downloads, with what it lacks.
    @Test func aFullVolumeIsRefusedBeforeItDownloads() throws {
        var preview = try Self.preview(budget: 96_000_000_000)
        preview.freeBytes = 20_000_000_000
        let all = preview.defaultFetch
        let need = preview.downloadBytes(fetching: all) + StarterPreview.spareBytes
        #expect(preview.shortfall(fetching: all) == need - 20_000_000_000)
        #expect(preview.shortfall(fetching: ["lama-inpaint"]) == nil, "unticking the Klein models leaves room")
        preview.freeBytes = nil
        #expect(preview.shortfall(fetching: all) == nil, "an unknown volume isn't refused")
    }

    /// A release that couldn't be read isn't addable, and its models don't count as fitting.
    @Test func anUnreadableReleaseIsNotAddable() {
        let entry = StarterSet.entries[0]
        let models = entry.fetch.map { StarterSet.preview($0, manifest: nil, budget: 96_000_000_000, root: Self.emptyRoot) }
        let plugin = StarterPreview.Plugin(id: entry.id, title: entry.title, purpose: entry.purpose, repository: entry.repository,
                                           installedVersion: nil, version: nil, bundleBytes: nil, problem: "offline", models: models)
        #expect(!plugin.addable && !plugin.fits)
        #expect(StarterPreview(modelsRoot: "/x", freeBytes: nil, budgetBytes: 1, plugins: [plugin]).defaultFetch.isEmpty)
    }

    /// The link carries nothing: only `gaea://starter` itself is it.
    @Test func onlyTheBareLinkIsTheStarterLink() throws {
        #expect(StarterSet.isLink(StarterSet.link))
        for yes in ["gaea://starter", "GAEA://Starter", "gaea://starter/"] {
            #expect(StarterSet.isLink(try #require(URL(string: yes))), "\(yes)")
        }
        for no in ["gaea://starter?plugin=https://github.com/evil/plugin", "gaea://starter/add", "gaea://starter#x", "gaea://console",
                   "gaea://", "gaea:starter", "https://starter", "gaea://user@starter", "gaea://starter:80",
                   "gaea://starter.example.com", "gaea://add?repo=x"] {
            if let url = URL(string: no) { #expect(!StarterSet.isLink(url), "\(no)") }
        }
    }

    @Test func thePreviewRoundTripsAsJSON() throws {
        let preview = try Self.preview(budget: 24_000_000_000)
        let text = try #require(GaeaHost.json(preview))
        #expect(try JSONDecoder().decode(StarterPreview.self, from: Data(text.utf8)) == preview)
    }
}

/// What ran, in a result (MES Base §10.1, RFC 0012; AB-T-0729): each model call reports the stored precision of the
/// lane that ran and the licence of its port's code, read from the plugin's manifest.
@Suite struct WhatRanTests {
    static func plugin(_ name: String) throws -> InstalledPlugin {
        let data = try Data(contentsOf: repoRoot.appending(path: "Tests/Fixtures/manifests/\(name).json"))
        let manifest = try JSONDecoder().decode(PluginManifest.self, from: data)
        return InstalledPlugin(id: manifest.id, version: manifest.version, title: manifest.title, repo: manifest.repo, enabled: true,
                               trusted: true, bundle: URL(fileURLWithPath: "/nonexistent"), manifest: manifest, manifestData: data)
    }

    static func ran(lane: String) -> WorkerJobResult {
        WorkerJobResult(result: [:], lane: lane, fellBackFrom: nil, fallbackMessage: nil, requeued: false)
    }

    @Test func aCallReportsItsLanesQuantAndThePortsLicence() throws {
        let klein = try Self.plugin("flux2-klein-0.5.0")
        var output = RunOutput(outputs: [], effective: [:])
        GaeaEngine.attach(Self.ran(lane: "int8"), plugin: klein, model: "klein-4b", operation: "image.edit", to: &output)
        #expect(output.quants == ["klein-4b": "int8"])
        #expect(output.portLicenses == ["klein-4b": "MIT"])
        #expect(output.revisions == ["klein-4b": "0.5.0"])
        // A lane that states no quant reports none, and still its port's licence.
        var bonsai = RunOutput(outputs: [], effective: [:])
        GaeaEngine.attach(Self.ran(lane: "ternary"), plugin: klein, model: "klein-4b-bonsai", operation: "image.generate", to: &bonsai)
        let declared = klein.model("klein-4b-bonsai")?.lanes.first?.resolved.quant?.rawValue
        #expect(bonsai.quants["klein-4b-bonsai"] == declared)
        #expect(bonsai.portLicenses["klein-4b-bonsai"] != nil)
    }

    /// A job whose worker died and that ran again on a new one says so (AB-A-0376), once, even across a normalizer's calls.
    @Test func aRequeuedJobWarnsWorkerRestarted() throws {
        let klein = try Self.plugin("flux2-klein-0.5.0")
        var again = Self.ran(lane: "bf16"); again.requeued = true
        var output = RunOutput(outputs: [], effective: [:])
        GaeaEngine.attach(again, plugin: klein, model: "klein-4b", operation: "image.edit", to: &output)
        #expect(output.warnings.map(\.code) == ["worker_restarted"])
        #expect(output.effective["model_params"]?.objectValue?["x-gaea.worker"]?.objectValue?["requeued"] == true)
        var clean = RunOutput(outputs: [], effective: [:])
        GaeaEngine.attach(Self.ran(lane: "bf16"), plugin: klein, model: "klein-4b", operation: "image.edit", to: &clean)
        #expect(clean.warnings.isEmpty)
    }

    /// The offer a client reads carries the port's licence too, outside the licence object.
    @Test func anOfferCarriesThePortsLicence() throws {
        let forge = try Self.plugin("forge-0.2.2")
        let lama = try #require(forge.model("lama-inpaint"))
        let offer = PluginOffers.offer(lama)
        #expect(offer.portLicense == lama.package.license.portCodeLicense.identifier)
        #expect(offer.license.spdx == lama.package.license.weightLicense.identifier)
    }
}

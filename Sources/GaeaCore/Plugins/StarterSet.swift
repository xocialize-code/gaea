import Foundation
import GaeaOperator
import GaeaProtocol

/// The starter set (G-33, AB-T-0731): the plugins a Gaea with none offers to add in one step, so a client's first job
/// finds a model.
///
/// - **The list is compiled in.** Any notarized plugin installs unheld (G-32), so a list that could change without a
///   signed Gaea release would decide what gets installed.
/// - **Each entry is pinned to a team.** A release of it signed by anyone else is refused (`PluginManager.add`'s
///   `requiring`).
/// - **What fits is read from the release's manifest and the live budget,** not written here. A plugin none of whose
///   set models fits the budget isn't offered on that Mac.
public enum StarterSet {
    /// A model whose weights the set offers to download with the plugin.
    public struct Fetch: Sendable, Equatable {
        public var model: String
        public var purpose: String
        /// About what its weights download. A manifest states no sizes, so this is the size on disk when it was written;
        /// `tools/acceptance-starter.sh` checks it against a download.
        public var approximateBytes: UInt64
    }

    public struct Entry: Sendable, Equatable {
        /// The plugin's id, so "already installed" needs no network read.
        public var id: String
        public var repository: String
        public var team: String
        public var title: String
        public var purpose: String
        public var fetch: [Fetch]
    }

    public static let entries: [Entry] = [
        Entry(id: "com.xocialize.gaea.flux2-klein", repository: "https://github.com/xocialize-code/gaea-plugin-flux2-klein",
              team: GPP.trustedTeam, title: "FLUX.2 Klein",
              purpose: "Fill, Expand and Edit with a prompt, and Generate",
              fetch: [
                  // Each is its repo (15.98 GB on disk) and the latent upscaler every Klein lane names (0.12 GB).
                  Fetch(model: "klein-4b", purpose: "Fill, Expand and Edit with a prompt", approximateBytes: 16_100_000_000),
                  Fetch(model: "klein-4b-rdm", purpose: "Generate at the draft tier, in one step", approximateBytes: 16_100_000_000),
              ]),
        Entry(id: "com.xocialize.gaea.forge", repository: "https://github.com/xocialize-code/gaea-plugin-forge",
              team: GPP.trustedTeam, title: "Forge processing pack",
              purpose: "Remove, and Fill and Expand with no prompt. Its other models download when first used",
              fetch: [
                  // LaMa (0.20 GB) and MI-GAN, its draft tier (0.01 GB).
                  Fetch(model: "lama-inpaint", purpose: "Remove, and Fill and Expand with no prompt", approximateBytes: 210_000_000),
              ]),
    ]

    public static func entry(_ id: String) -> Entry? { entries.first { $0.id == id } }

    /// The link a client may open (G-33): `gaea://starter`, exactly. It carries nothing, so a link with a path, a query,
    /// a fragment, a user or a port isn't it, and Gaea shows its console for those instead.
    public static let link = URL(string: "gaea://starter")!

    public static func isLink(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "gaea" && url.host()?.lowercased() == "starter" && (url.path.isEmpty || url.path == "/")
            && url.query == nil && url.fragment == nil && url.user == nil && url.password == nil && url.port == nil
    }

    /// The lane a first job on an idle server would load: the manifest's default when the budget holds it, else the
    /// largest lane that fits. Nil when none does.
    static func lane(_ model: PluginManifest.Model, budget: UInt64) -> PluginManifest.Lane? {
        guard !model.lanes.isEmpty else { return nil }
        return try? LaneChoice.choose(model, named: nil, preferred: nil, available: budget).lane
    }

    /// One model of the preview, from the manifest that declares it.
    static func preview(_ fetch: Fetch, manifest: PluginManifest?, budget: UInt64, root: URL) -> StarterPreview.Model {
        guard let model = manifest?.models.first(where: { $0.id == fetch.model }) else {
            return StarterPreview.Model(id: fetch.model, title: fetch.model, purpose: fetch.purpose, lane: nil, needBytes: nil,
                                        fits: false, downloadBytes: fetch.approximateBytes, present: false)
        }
        let lane = lane(model, budget: budget)
        let read = lane ?? model.lanes.first(where: \.default) ?? model.lanes.first
        return StarterPreview.Model(
            id: model.id, title: model.title, purpose: fetch.purpose, lane: lane?.id,
            needBytes: lane.map(LaneChoice.need) ?? model.lanes.map(LaneChoice.need).min(), fits: lane != nil,
            downloadBytes: fetch.approximateBytes, present: read.map { GaeaHost.missingWeights($0, root: root).isEmpty } ?? false)
    }

    /// The space free for a download on `folder`'s volume. A folder that isn't there yet is measured at its nearest
    /// parent that is.
    static func freeBytes(at folder: URL) -> UInt64? {
        var probe = folder.standardizedFileURL
        while !FileManager.default.fileExists(atPath: probe.path), probe.pathComponents.count > 1 { probe.deleteLastPathComponent() }
        let values = try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 { return UInt64(important) }
        return values?.volumeAvailableCapacity.map { UInt64(max(0, $0)) }
    }
}

extension GaeaHost {
    /// What the starter set would do here: read, nothing installed or downloaded. A plugin that isn't installed has its
    /// newest release read from GitHub; one whose releases can't be read says why and isn't addable.
    public func starterPreview() async -> StarterPreview {
        let root = await scheduler.modelsRoot
        let budget = scheduler.budgetBytes
        let installed = Dictionary(uniqueKeysWithValues: await manager.installed().map { ($0.id, $0) })
        var plugins: [StarterPreview.Plugin] = []
        for entry in StarterSet.entries {
            var manifest: PluginManifest?, version: String?, bundle: UInt64?, problem: String?
            if let have = installed[entry.id] {
                manifest = have.manifest
            } else {
                do {
                    let newest = try await manager.newest(repository: entry.repository)
                    manifest = newest.manifest
                    version = newest.manifest.version
                    bundle = newest.release.zip.map { UInt64(max(0, $0.size)) }
                } catch {
                    problem = "\(error)"
                }
            }
            plugins.append(StarterPreview.Plugin(
                id: entry.id, title: manifest?.title ?? entry.title, purpose: entry.purpose, repository: entry.repository,
                installedVersion: installed[entry.id]?.version, version: version, bundleBytes: bundle, problem: problem,
                models: entry.fetch.map { StarterSet.preview($0, manifest: manifest, budget: budget, root: root) }))
        }
        return StarterPreview(modelsRoot: root.path, freeBytes: StarterSet.freeBytes(at: root), budgetBytes: budget, plugins: plugins)
    }

    /// Installs one plugin of the set, pinned to its team. Refuses a plugin that isn't in the set, and one none of whose
    /// set models fits this server's budget: it would install and offer nothing.
    @discardableResult
    public func addStarter(plugin id: String, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> InstalledPlugin {
        guard let entry = StarterSet.entry(id) else { throw OperatorError("\(id) isn't in the starter set: gaea starter lists it") }
        let (_, manifest) = try await manager.newest(repository: entry.repository)
        let budget = scheduler.budgetBytes
        let fits = entry.fetch.contains { fetch in
            manifest.models.first { $0.id == fetch.model }.map { StarterSet.lane($0, budget: budget) != nil } ?? false
        }
        guard fits else {
            let need = entry.fetch.compactMap { fetch in manifest.models.first { $0.id == fetch.model }?.lanes.map(LaneChoice.need).min() }.min()
            throw OperatorError("\(entry.title) needs a memory budget of \(need.map(StarterPreview.gb) ?? "more"), and this server's is "
                + "\(StarterPreview.gb(budget)): it isn't part of the starter set here.")
        }
        switch try await manager.add(repository: entry.repository, requiring: entry.team, progress: progress) {
        case .installed(let plugin): return plugin
        case .held(let held): throw OperatorError("\(held.title) \(held.version) was held, which a starter plugin never is")
        }
    }

    /// The starter set as a person reads it at a terminal.
    static func describe(_ preview: StarterPreview) -> String {
        var lines = ["Weights go under \(preview.modelsRoot)" + (preview.freeBytes.map { " (\(StarterPreview.gb($0)) free)" } ?? "") + ".",
                     "Memory budget: \(StarterPreview.gb(preview.budgetBytes))."]
        for plugin in preview.plugins {
            let state = if let installed = plugin.installedVersion {
                "installed (\(installed))"
            } else if let problem = plugin.problem {
                "couldn't be read: \(problem)"
            } else if !plugin.fits {
                "not offered here: it needs a budget of \(plugin.needBytes.map(StarterPreview.gb) ?? "more")"
            } else {
                "to add: \(plugin.version ?? "?")" + (plugin.bundleBytes.map { ", \(StarterPreview.gb($0))" } ?? "")
            }
            lines.append("\n\(plugin.title)  \(state)\n  \(plugin.purpose).\n  \(plugin.repository)")
            for model in plugin.models {
                let weights = model.present ? "weights there" : "weights about \(StarterPreview.gb(model.downloadBytes))"
                let fit = model.lane.map { "lane \($0), \(model.needBytes.map(StarterPreview.gb) ?? "?")" }
                    ?? "no lane fits\(model.needBytes.map { " (the smallest needs \(StarterPreview.gb($0)))" } ?? "")"
                lines.append("  - \(model.id)  \(model.purpose): \(weights); \(fit)")
            }
        }
        let fetch = preview.defaultFetch
        if preview.complete {
            lines.append("\nNothing to add: the set is installed and its weights are there.")
        } else {
            lines.append("\ngaea starter add  installs what is to add and downloads \(StarterPreview.gb(preview.downloadBytes(fetching: fetch)))"
                + (fetch.isEmpty ? "." : " (weights: \(fetch.sorted().joined(separator: ", ")); --no-weights leaves them for a first job)."))
            if let short = preview.shortfall(fetching: fetch) {
                lines.append("The models root's volume lacks \(StarterPreview.gb(short)) for that: gaea models root <folder> moves it.")
            }
        }
        return lines.joined(separator: "\n")
    }
}

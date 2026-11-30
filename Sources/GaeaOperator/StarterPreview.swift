import Foundation

/// What the starter set would do on this server, read and not done (G-33, AB-T-0731): the answer to the operator
/// command `starter`, and what the Get Started window shows. `gaea starter add` and the window act on it step by step:
/// one `starter.add` for each plugin, then one `plugins.fetch` for each model whose weights the operator chose.
public struct StarterPreview: Codable, Sendable, Equatable {
    /// One model whose weights the set offers to download now.
    public struct Model: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var title: String
        /// What it is for, in the operator's words: "Fill, Expand and Edit with a prompt".
        public var purpose: String
        /// The lane a first job would load on this budget; nil when none fits, or the release couldn't be read.
        public var lane: String?
        /// That lane's memory charge; the smallest lane's when none fits.
        public var needBytes: UInt64?
        public var fits: Bool
        /// About how much its weights download. A figure compiled into Gaea: a manifest states no sizes.
        public var downloadBytes: UInt64
        /// Its weights are already under the models root (a folder for each source is there).
        public var present: Bool

        public init(id: String, title: String, purpose: String, lane: String?, needBytes: UInt64?, fits: Bool,
                    downloadBytes: UInt64, present: Bool) {
            self.id = id; self.title = title; self.purpose = purpose; self.lane = lane; self.needBytes = needBytes
            self.fits = fits; self.downloadBytes = downloadBytes; self.present = present
        }
    }

    public struct Plugin: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var title: String
        public var purpose: String
        public var repository: String
        /// The version installed, when it already is.
        public var installedVersion: String?
        /// The release an add would install.
        public var version: String?
        /// The size of that release's bundle.
        public var bundleBytes: UInt64?
        /// Why its releases couldn't be read (no network, GitHub's rate limit).
        public var problem: String?
        public var models: [Model]

        public init(id: String, title: String, purpose: String, repository: String, installedVersion: String?, version: String?,
                    bundleBytes: UInt64?, problem: String?, models: [Model]) {
            self.id = id; self.title = title; self.purpose = purpose; self.repository = repository
            self.installedVersion = installedVersion; self.version = version; self.bundleBytes = bundleBytes
            self.problem = problem; self.models = models
        }

        public var installed: Bool { installedVersion != nil }
        /// Some model of it fits the budget. A plugin none of whose models fits isn't part of the set on this Mac.
        public var fits: Bool { models.contains(where: \.fits) }
        /// The least memory budget any of its set models needs.
        public var needBytes: UInt64? { models.compactMap(\.needBytes).min() }
        /// It would be installed by an add: it fits, isn't installed, and its release was read.
        public var addable: Bool { fits && !installed && problem == nil }
    }

    /// The shared weights folder, and the space free on its volume.
    public var modelsRoot: String
    public var freeBytes: UInt64?
    public var budgetBytes: UInt64
    public var plugins: [Plugin]

    public init(modelsRoot: String, freeBytes: UInt64?, budgetBytes: UInt64, plugins: [Plugin]) {
        self.modelsRoot = modelsRoot; self.freeBytes = freeBytes; self.budgetBytes = budgetBytes; self.plugins = plugins
    }

    /// The models an add fetches unless the operator unticks them: those that fit, of plugins that are or will be
    /// installed, whose weights aren't there yet.
    public var defaultFetch: Set<String> {
        Set(plugins.filter { $0.installed || $0.addable }.flatMap(\.models).filter { $0.fits && !$0.present }.map(\.id))
    }

    /// The set has nothing left to do here: every plugin that fits is installed and its models' weights are there.
    public var complete: Bool {
        plugins.allSatisfy { !$0.fits || ($0.installed && $0.models.allSatisfy { !$0.fits || $0.present }) }
    }

    /// What an add downloads when it fetches `models`: the bundles of the plugins it installs, and those models' weights
    /// that aren't there.
    public func downloadBytes(fetching models: Set<String>) -> UInt64 {
        plugins.filter(\.addable).reduce(0) { $0 + ($1.bundleBytes ?? 0) }
            + plugins.flatMap(\.models).filter { models.contains($0.id) && !$0.present }.reduce(0) { $0 + $1.downloadBytes }
    }

    /// The room kept free on the models root's volume beyond the download itself.
    public static let spareBytes: UInt64 = 2_000_000_000

    /// How much space the volume lacks for that download, nil when it has enough or the free space isn't known.
    public func shortfall(fetching models: Set<String>) -> UInt64? {
        guard let freeBytes else { return nil }
        let need = downloadBytes(fetching: models) + Self.spareBytes
        return need > freeBytes ? need - freeBytes : nil
    }

    public static func gb(_ bytes: UInt64) -> String {
        bytes >= 950_000_000 ? String(format: "%.1f GB", Double(bytes) / 1e9) : String(format: "%.0f MB", max(1, Double(bytes) / 1e6))
    }
}

import CryptoKit
import Foundation
import Synchronization
import GaeaProtocol
import MLXToolKit

/// A plugin version on disk, verified, with its sealed manifest decoded.
public struct InstalledPlugin: Sendable {
    public var id: String
    public var version: String
    public var title: String
    public var repo: String
    /// On, and admitted: what offers and runs.
    public var enabled: Bool
    /// It may run (G-32): Apple notarized it, or its team is on the trust list. A build that isn't notarized, whose team
    /// was removed from the list, stays installed, and off, until the team is trusted again.
    public var trusted: Bool
    public var bundle: URL
    public var manifest: PluginManifest
    public var manifestData: Data
    /// Apple notarized the active version, as its install recorded.
    public var notarized = false

    public func model(_ id: String) -> PluginManifest.Model? { manifest.models.first { $0.id == id } }
}

/// What the scheduler does for the plugin manager: switch versions only when a plugin is idle, and stop its worker.
public protocol WorkerControl: Sendable {
    func isIdle(plugin id: String) async -> Bool
    /// Stops the plugin's worker, if it runs, through the escalation ladder.
    func retire(plugin id: String) async
}

/// Adds plugins by Git repo URL and keeps them: GitHub Releases, sha256, the Developer ID signature, the sealed
/// manifest, versions side by side, updates switched in when idle, rollback, and enabling (Plan §2.1, PLG-1 to PLG-5).
public actor PluginManager {
    public enum ManagerError: Error, CustomStringConvertible {
        case badRepository(String)
        case noCompatibleRelease(PluginRepository, [String])
        case alreadyAdded(String)
        case unknownPlugin(String)
        case checksum(expected: String, actual: String)
        case manifest(String)
        case extract(String)
        case noRollback(String)
        case noUpdate(String)
        case unknownHold(String)
        case builtInTeam(String)
        case unknownTeam(String)
        case wrongTeam(plugin: String, found: String, wanted: String)

        public var description: String {
            switch self {
            case .badRepository(let text): "\(text) isn't a GitHub repo URL (https://github.com/owner/repo)."
            case let .noCompatibleRelease(repo, reasons):
                "\(repo) has no release Gaea \(Gaea.version) can install" + (reasons.isEmpty ? "." : ": " + reasons.joined(separator: "; "))
            case .alreadyAdded(let id): "\(id) is already added; update it instead."
            case .unknownPlugin(let id): "No plugin \(id)."
            case let .checksum(expected, actual): "Refused: sha256 mismatch (release says \(expected.prefix(12))…, download is \(actual.prefix(12))…)."
            case .manifest(let why): "Refused: \(why)"
            case .extract(let why): "Couldn't unpack the release: \(why)"
            case .noRollback(let id): "\(id) has no previous version kept to roll back to."
            case .noUpdate(let id): "\(id) has no newer compatible release."
            case .unknownHold(let id): "Nothing is held as \(id): gaea trust lists what is."
            case .builtInTeam(let team): "\(team) is Gaea's own team, trusted always."
            case .unknownTeam(let team):
                "No installed or held plugin is signed by \(team). A team is approved from one of its releases: add the plugin first."
            case let .wrongTeam(plugin, found, wanted):
                "Refused: \(plugin) is signed by \(found), and this plugin is taken only from \(wanted)."
            }
        }
    }

    let database: GaeaDatabase
    let paths: GaeaPaths
    let source: GitHubReleaseSource
    let log: HostLog
    var workers: (any WorkerControl)?
    var cache: [String: InstalledPlugin] = [:]
    /// The teams trusted without the operator: Gaea's own, unless a test run treats it as unknown (G-25).
    public nonisolated let builtInTeams: Set<String>
    /// Called after anything that changes what Gaea offers (the server reloads its descriptors).
    var onChange: (@Sendable () async -> Void)?

    public init(database: GaeaDatabase, paths: GaeaPaths, source: GitHubReleaseSource = GitHubReleaseSource(), log: HostLog,
                ownTeamTrusted: Bool = true) {
        builtInTeams = ownTeamTrusted ? [GPP.trustedTeam] : []
        self.database = database
        self.paths = paths
        self.source = source
        self.log = log
    }

    public func attach(workers: any WorkerControl, onChange: @escaping @Sendable () async -> Void) {
        self.workers = workers
        self.onChange = onChange
    }

    // MARK: - Reading

    public func rows() throws -> [GaeaDatabase.PluginRow] { try database.plugins() }

    /// Every team whose plugins run: the built-in ones and the ones the operator approved.
    public func trustedTeams() -> Set<String> {
        builtInTeams.union(((try? database.trustedTeams()) ?? []).map(\.team))
    }

    /// Every installed plugin's active version, on or off, with its manifest. A version whose bundle can't be read is
    /// left out and marked failed.
    public func installed() -> [InstalledPlugin] {
        let teams = trustedTeams()
        return ((try? database.plugins()) ?? []).compactMap { row in
            if let cached = cache[row.id], cached.version == row.activeVersion {
                var plugin = cached
                plugin.trusted = cached.notarized || teams.contains(row.team)
                plugin.enabled = row.enabled && plugin.trusted
                return plugin
            }
            guard let version = try? database.version(row.id, row.activeVersion) else { return nil }
            let trusted = version.notarized || teams.contains(row.team)
            let bundle = URL(fileURLWithPath: version.bundlePath)
            guard let data = try? Data(contentsOf: bundle.appending(path: "Contents/Resources/manifest.json")),
                  let manifest = try? JSONDecoder().decode(PluginManifest.self, from: data) else {
                try? database.updatePlugin(row.id) { $0.failure = "Its manifest can't be read." }
                return nil
            }
            let plugin = InstalledPlugin(id: row.id, version: row.activeVersion, title: row.title, repo: row.repo,
                                         enabled: row.enabled && trusted, trusted: trusted, bundle: bundle, manifest: manifest,
                                         manifestData: data, notarized: version.notarized)
            cache[row.id] = plugin
            return plugin
        }
    }

    /// The active version, checked again before a launch (PLG-3): its seal and Developer ID, and that it may still run
    /// (notarized, or its team on the trust list as it is now). A signature that no longer verifies marks the plugin
    /// failed and throws; a build that isn't notarized, whose team is no longer trusted, throws.
    public func launchable(_ id: String) throws -> InstalledPlugin {
        guard let plugin = installed().first(where: { $0.id == id }) else { throw ManagerError.unknownPlugin(id) }
        do {
            _ = try PluginVerifier.admit(plugin.bundle, trusting: trustedTeams(), knownNotarized: plugin.notarized)
        } catch let refusal as PluginVerifier.Refusal where refusal.isUntrustedTeam {
            database.record("refused", plugin: id, version: plugin.version, "launch check: \(refusal)")
            throw refusal
        } catch {
            try? database.updatePlugin(id) { $0.failure = "\(error)" }
            database.record("refused", plugin: id, version: plugin.version, "launch check: \(error)")
            throw error
        }
        if (try? database.plugin(id))??.failure != nil { try? database.updatePlugin(id) { $0.failure = nil } }
        return plugin
    }

    // MARK: - Adding

    public enum AddOutcome: Sendable {
        case installed(InstalledPlugin)
        /// Not notarized and signed by a team that isn't trusted: downloaded and checked, waiting for `approve` or `decline`.
        case held(HeldRelease)
    }

    /// Adds a plugin from its repo: the newest compatible release (or the release `version` names, a pre-release
    /// included), downloaded, checked (sha256, signature, manifest) and installed enabled. A release signed by a team
    /// that isn't trusted is held for the operator (AB-T-0411).
    ///
    /// `requiring` pins the release to one team (the starter set, G-33): a bundle whose checked signature is another
    /// team's is refused, and so is one that would be held. Nothing is kept and nobody is asked.
    @discardableResult
    public func add(repository text: String, version: String? = nil, requiring team: String? = nil,
                    progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> AddOutcome {
        guard let repo = PluginRepository(text) else { throw ManagerError.badRepository(text) }
        progress(0.02)
        let (release, releaseManifest) = if let version {
            try await named(repo, version: version)
        } else {
            try await newestCompatible(repo, newerThan: nil)
        }
        if let existing = try database.plugin(releaseManifest.id) {
            throw ManagerError.alreadyAdded("\(existing.title) (\(existing.id))")
        }
        let record: GaeaDatabase.VersionRecord
        switch try await install(release, expected: releaseManifest, repo: repo, kind: .add, requiring: team, progress: progress) {
        case .verified(let verified): record = verified
        case .held(let held):
            progress(1)
            return .held(held)
        }
        try database.insertPlugin(id: releaseManifest.id, repo: repo.url.absoluteString, title: releaseManifest.title,
                                  summary: releaseManifest.summary ?? "", team: releaseManifest.team, version: record)
        database.record("installed", plugin: releaseManifest.id, version: record.version,
                        "added from \(repo) (\(release.tag)); \(record.signature)")
        log("plugins: added \(releaseManifest.id) \(record.version) from \(repo)")
        progress(1)
        await onChange?()
        return .installed(try launchable(releaseManifest.id))
    }

    /// What `add` would install from a repo, read and not downloaded: the newest compatible release and its manifest.
    public func newest(repository text: String) async throws -> (release: PluginRelease, manifest: PluginManifest) {
        guard let repo = PluginRepository(text) else { throw ManagerError.badRepository(text) }
        return try await newestCompatible(repo, newerThan: nil)
    }

    /// The newest release whose manifest this Gaea can run (`compatibility`), newer than `current` when given.
    ///
    /// **Pre-releases are skipped**, as GitHub's own "latest" skips them: Gaea installs and offers updates only from full
    /// releases unless the operator names a pre-release's version (`add … version`, `update … version`).
    func newestCompatible(_ repo: PluginRepository, newerThan current: SemVer?) async throws -> (PluginRelease, PluginManifest) {
        let releases = try await source.releases(repo).sorted { $0.version > $1.version }
        var reasons: [String] = []
        var skipped: [String] = []
        for release in releases {
            if let current, release.version <= current { break }
            if release.prerelease {
                skipped.append(release.tag)
                continue
            }
            switch await compatibility(release) {
            case .success(let manifest): return (release, manifest)
            case .failure(let reason): reasons.append(reason.description)
            }
        }
        if !skipped.isEmpty { reasons.append("pre-releases \(skipped.joined(separator: ", ")) are installed only by version") }
        if current != nil, reasons.allSatisfy({ $0.hasPrefix("pre-releases") }) { throw ManagerError.noUpdate(repo.description) }
        throw ManagerError.noCompatibleRelease(repo, reasons)
    }

    /// The release tagged `version` (a pre-release too), if this Gaea can run it.
    func named(_ repo: PluginRepository, version: String) async throws -> (PluginRelease, PluginManifest) {
        guard let wanted = SemVer(version) else { throw ManagerError.noCompatibleRelease(repo, ["\(version) isn't a version"]) }
        guard let release = try await source.releases(repo).first(where: { $0.version == wanted }) else {
            throw ManagerError.noCompatibleRelease(repo, ["no release \(version)"])
        }
        switch await compatibility(release) {
        case .success(let manifest): return (release, manifest)
        case .failure(let reason): throw ManagerError.noCompatibleRelease(repo, [reason.description])
        }
    }

    struct Incompatible: Error, CustomStringConvertible { let description: String }

    /// Whether this Gaea can run a release, from its published manifest: the three assets, GPP protocol and `min_gaea`.
    /// The team is decided by the signature after download: trusted, or held for the operator.
    func compatibility(_ release: PluginRelease) async -> Result<PluginManifest, Incompatible> {
        guard release.zip != nil, release.checksum != nil, let manifestAsset = release.manifest else {
            return .failure(Incompatible(description: "\(release.tag) lacks the .gaeaplugin.zip, its .sha256 or manifest.json"))
        }
        let data: Data
        do {
            data = try await source.data(manifestAsset)
        } catch {
            return .failure(Incompatible(description: "\(release.tag)'s manifest can't be read (\(error.localizedDescription))"))
        }
        return Self.compatibility(manifest: data, tag: release.tag, gaea: SemVer(Gaea.version)!)
    }

    /// What a manifest says before anything else is read: the two facts that decide whether this Gaea can run it.
    private struct ManifestHeader: Decodable {
        var `protocol`: Int?
        var minGaea: String?
        enum CodingKeys: String, CodingKey { case `protocol`, minGaea = "min_gaea" }
    }

    /// Whether a Gaea of version `gaea` can run the release whose manifest this is. The GPP protocol and `min_gaea`
    /// are read first, on their own: a manifest written for a later Gaea may name things this build doesn't know (a
    /// capability, an operation), and then the answer is "needs Gaea 1.7.0", not the decoder's error.
    static func compatibility(manifest data: Data, tag: String, gaea: SemVer) -> Result<PluginManifest, Incompatible> {
        let header = try? JSONDecoder().decode(ManifestHeader.self, from: data)
        if let spoken = header?.protocol, !Gaea.protocols.contains(spoken) {
            return .failure(Incompatible(description: "\(tag) speaks GPP \(spoken)"))
        }
        if let needs = header?.minGaea, let minGaea = SemVer(needs), minGaea > gaea {
            return .failure(Incompatible(description: "\(tag) needs Gaea \(needs) or later: update Gaea first"))
        }
        let manifest: PluginManifest
        do {
            manifest = try JSONDecoder().decode(PluginManifest.self, from: data)
        } catch {
            return .failure(Incompatible(description: "\(tag)'s manifest doesn't decode (\(error))"))
        }
        guard SemVer(manifest.minGaea) != nil else {
            return .failure(Incompatible(description: "\(tag)'s min_gaea, \(manifest.minGaea), isn't a version"))
        }
        return .success(manifest)
    }

    enum Installed {
        case verified(GaeaDatabase.VersionRecord)
        case held(HeldRelease)
    }

    /// Downloads, checks and installs one release beside any versions already there. Nothing reaches the plugin folder
    /// unless every check passes. A notarized release installs whoever signed it (G-32). Two releases pass every other
    /// check and are held in `paths.held` for the operator instead: one Apple hasn't notarized, from a team that isn't on
    /// the trust list; and an update signed by a different team than the plugin it updates, notarized or not.
    func install(_ release: PluginRelease, expected: PluginManifest, repo: PluginRepository, kind: HeldRelease.Kind,
                 requiring requiredTeam: String? = nil,
                 progress: @escaping @Sendable (Double) -> Void) async throws -> Installed {
        let fm = FileManager.default
        let staging = paths.staging.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        guard let zipAsset = release.zip, let checksumAsset = release.checksum else { throw ManagerError.manifest("assets missing") }
        let zip = staging.appending(path: zipAsset.name)
        progress(0.1)
        // The bytes move the bar from 0.1 to 0.6, and the log says how far a slow download has got (AB-T-0728).
        let started = Date()
        let lastLog = Mutex<Date>(started)
        let name = zipAsset.name, log = self.log
        try await source.download(zipAsset, to: zip) { done, total in
            guard total > 0 else { return }
            progress(0.1 + 0.5 * min(1, Double(done) / Double(total)))
            let now = Date()
            let due = lastLog.withLock { last -> Bool in
                guard now.timeIntervalSince(last) >= 10 else { return false }
                last = now
                return true
            }
            if due {
                let rate = Double(done) / max(1, now.timeIntervalSince(started))
                log("plugins: downloading \(name): \(done / 1_000_000) of \(total / 1_000_000) MB, \(String(format: "%.1f", rate / 1e6)) MB/s")
            }
        }
        let seconds = Date().timeIntervalSince(started)
        if seconds >= 10 { log("plugins: downloaded \(name) in \(Int(seconds)) s") }
        progress(0.6)
        let expectedDigest = String(decoding: try await source.data(checksumAsset), as: UTF8.self)
            .split(whereSeparator: \.isWhitespace).first.map { $0.lowercased() } ?? ""
        let digest = try Self.sha256(file: zip)
        guard digest == expectedDigest else {
            database.record("refused", plugin: expected.id, version: release.version.description, "sha256 mismatch")
            throw ManagerError.checksum(expected: expectedDigest, actual: digest)
        }

        let unpacked = staging.appending(path: "unpacked", directoryHint: .isDirectory)
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zip.path, unpacked.path]
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else { throw ManagerError.extract("ditto exited \(ditto.terminationStatus)") }
        let bundles = try fm.contentsOfDirectory(at: unpacked, includingPropertiesForKeys: nil).filter { $0.pathExtension == "gaeaplugin" }
        guard bundles.count == 1, let staged = bundles.first else {
            throw ManagerError.extract("expected one .gaeaplugin in the zip, found \(bundles.count)")
        }
        progress(0.75)

        let signature: PluginVerifier.Signature
        do {
            signature = try PluginVerifier.admit(staged, trusting: trustedTeams())
        } catch PluginVerifier.Refusal.untrustedTeam(let found) {
            signature = found // held below: `holdReason` says why
        } catch {
            database.record("refused", plugin: expected.id, version: release.version.description, "\(error)")
            log("plugins: refused \(expected.id) \(release.tag): \(error)")
            throw error
        }
        let manifestData = try Data(contentsOf: staged.appending(path: "Contents/Resources/manifest.json"))
        let manifest: PluginManifest
        do {
            manifest = try JSONDecoder().decode(PluginManifest.self, from: manifestData)
            let addedFrom = await repository(declared: manifest.repo, addedFrom: repo)
            try Self.check(manifest, expected: expected, release: release, repo: addedFrom, signature: signature, bundle: staged)
        } catch {
            database.record("refused", plugin: expected.id, version: release.version.description, "\(error)")
            throw error
        }

        let manifestDigest = SHA256.hash(data: manifestData).map { String(format: "%02x", $0) }.joined()
        let installedTeam = kind == .update ? try database.plugin(manifest.id)?.team : nil
        if let requiredTeam, signature.team != requiredTeam {
            database.record("refused", plugin: manifest.id, version: release.version.description,
                            "signed by \(signature.team), taken only from \(requiredTeam)")
            log("plugins: refused \(manifest.id) \(release.tag): signed by \(signature.team), taken only from \(requiredTeam)")
            throw ManagerError.wrongTeam(plugin: manifest.title, found: signature.team, wanted: requiredTeam)
        }
        if let holdReason = Self.holdReason(kind: kind, installedTeam: installedTeam, signature: signature, trusting: trustedTeams()) {
            if requiredTeam != nil {
                database.record("refused", plugin: manifest.id, version: release.version.description, holdReason)
                throw ManagerError.manifest("\(manifest.title) \(release.tag) \(holdReason).")
            }
            return .held(try hold(staged, manifest: manifest, release: release, repo: repo, kind: kind, signature: signature,
                                  zipSHA256: digest, manifestSHA256: manifestDigest, why: holdReason))
        }

        let destination = paths.installDirectory(plugin: manifest.id, version: manifest.version)
        try? fm.removeItem(at: destination)
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let bundle = destination.appending(path: staged.lastPathComponent)
        try fm.moveItem(at: staged, to: bundle)
        _ = try PluginVerifier.admit(bundle, trusting: trustedTeams(), knownNotarized: signature.notarized)
        progress(0.95)
        return .verified(GaeaDatabase.VersionRecord(
            version: manifest.version, bundlePath: bundle.path, zipSHA256: digest, manifestSHA256: manifestDigest,
            signature: signature.description, notarized: signature.notarized))
    }

    /// Why a release that passed every other check waits for the operator, or nil when it installs (G-32).
    /// - A team on the trust list installs, notarized or not.
    /// - A plugin keeps its signer: Apple's notarization says a build is clean, not that it comes from the people the
    ///   operator installed. So an update signed by another team is the operator's call, once, notarized or not.
    /// - Otherwise a notarized release installs, whoever signed it, and one that isn't notarized is held.
    static func holdReason(kind: HeldRelease.Kind, installedTeam: String?, signature: PluginVerifier.Signature,
                           trusting teams: Set<String>) -> String? {
        if teams.contains(signature.team) { return nil }
        if kind == .update, let installedTeam, installedTeam != signature.team {
            return "is signed by another team than the version installed (\(installedTeam))"
        }
        return signature.notarized ? nil : "isn't notarized by Apple, and its team isn't one Gaea trusts"
    }

    /// The repo a manifest is checked against: the one it was added from, or the manifest's own when GitHub says both
    /// are the same repo under an old and a new name (a transfer or rename). Releases built before the move keep their
    /// old repo, and installs added by the old URL meet releases built after it.
    func repository(declared: String, addedFrom repo: PluginRepository) async -> PluginRepository {
        guard let declared = PluginRepository(declared), !declared.matches(repo),
              let a = try? await source.canonical(declared), let b = try? await source.canonical(repo), a.matches(b)
        else { return repo }
        log("plugins: \(declared) and \(repo) are the same repo, now \(a)")
        return declared
    }

    /// The sealed manifest agrees with the release, the signature and the repo it was added from, and declares nothing
    /// Gaea refuses (remote providers, G-12).
    static func check(_ manifest: PluginManifest, expected: PluginManifest, release: PluginRelease, repo: PluginRepository,
                      signature: PluginVerifier.Signature, bundle: URL) throws {
        func refuse(_ why: String) -> ManagerError { .manifest(why) }
        guard manifest.id == expected.id, manifest.version == expected.version else {
            throw refuse("the bundle's manifest (\(manifest.id) \(manifest.version)) isn't the release's (\(expected.id) \(expected.version))")
        }
        guard SemVer(manifest.version) == release.version else {
            throw refuse("the manifest's version \(manifest.version) isn't the release tag \(release.tag)")
        }
        guard manifest.team == signature.team else {
            throw refuse("the manifest names team \(manifest.team) but the bundle is signed by \(signature.team)")
        }
        guard signature.identifier == manifest.id else {
            throw refuse("the bundle is signed as \(signature.identifier), not \(manifest.id)")
        }
        guard Gaea.protocols.contains(manifest.protocol) else { throw refuse("GPP \(manifest.protocol) isn't supported") }
        guard let declared = PluginRepository(manifest.repo), declared.matches(repo) else {
            throw refuse("the manifest's repo \(manifest.repo) isn't \(repo), the repo it was added from")
        }
        guard !manifest.offers.contains(where: { $0.model["remote_provider"] != nil }) else {
            throw refuse("an offer declares a remote provider; Gaea runs only local models (G-12)")
        }
        let executable = bundle.appending(path: "Contents/MacOS/\(manifest.executable)")
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw refuse("no executable \(manifest.executable) in Contents/MacOS")
        }
        for model in manifest.models where model.lanes.filter(\.default).count != 1 {
            throw refuse("model \(model.id) doesn't have exactly one default lane")
        }
    }

    static func sha256(file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Updates

    /// Reads every plugin's repo for a newer compatible release and records what it finds.
    public func checkForUpdates() async {
        for row in (try? database.plugins()) ?? [] {
            await check(row)
        }
    }

    @discardableResult
    func check(_ row: GaeaDatabase.PluginRow) async -> PluginRelease? {
        guard let repo = PluginRepository(row.repo) else { return nil }
        do {
            let (release, _) = try await newestCompatible(repo, newerThan: SemVer(row.activeVersion))
            try database.updatePlugin(row.id) {
                $0.latestVersion = release.version.description
                $0.latestNotes = release.notes
                $0.latestURL = release.htmlURL?.absoluteString
                $0.latestPublishedAt = release.publishedAt
                $0.lastChecked = Date()
            }
            return release
        } catch {
            try? database.updatePlugin(row.id) {
                $0.latestVersion = nil
                $0.latestNotes = nil
                $0.latestURL = nil
                $0.latestPublishedAt = nil
                $0.lastChecked = Date()
            }
            if case ManagerError.noUpdate = error {} else { log("plugins: update check for \(row.id): \(error)") }
            return nil
        }
    }

    public enum SwitchOutcome: Sendable, Equatable {
        /// The plugin now runs `version`.
        case switched(String)
        /// `version` is installed; Gaea switches to it when the plugin's models are idle.
        case pending(String)
        /// The release isn't notarized and its team isn't trusted, or another team signed it than the version installed:
        /// held for `approve` or `decline`.
        case held(HeldRelease)
    }

    /// Installs a newer release beside the current one, then switches to it when the plugin is idle, keeping the version
    /// it replaces for rollback (PLG-4). `version` picks a release; nil takes the newest compatible.
    public func update(plugin id: String, to version: String? = nil,
                       progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> SwitchOutcome {
        guard let row = try database.plugin(id), let repo = PluginRepository(row.repo) else { throw ManagerError.unknownPlugin(id) }
        let current = SemVer(row.activeVersion)
        let release: PluginRelease
        let manifest: PluginManifest
        if let version {
            (release, manifest) = try await named(repo, version: version)
        } else {
            (release, manifest) = try await newestCompatible(repo, newerThan: current)
        }
        guard manifest.id == id else { throw ManagerError.manifest("the release is \(manifest.id), not \(id)") }
        if manifest.version == row.activeVersion { throw ManagerError.noUpdate(id) }

        try database.updatePlugin(id) { $0.failure = nil }
        let record: GaeaDatabase.VersionRecord
        if let existing = try database.version(id, manifest.version) {
            record = GaeaDatabase.VersionRecord(version: existing.version, bundlePath: existing.bundlePath, zipSHA256: existing.zipSHA256,
                                                manifestSHA256: existing.manifestSHA256, signature: existing.signature,
                                                notarized: existing.notarized)
        } else {
            switch try await install(release, expected: manifest, repo: repo, kind: .update, progress: progress) {
            case .verified(let verified): record = verified
            case .held(let held):
                progress(1)
                return .held(held)
            }
            try database.insertVersion(record, plugin: id)
        }
        database.record("staged", plugin: id, version: record.version, "installed beside \(row.activeVersion) from \(release.tag)")
        log("plugins: staged \(id) \(record.version) beside \(row.activeVersion)")
        progress(1)
        return try await switchWhenIdle(id, to: record.version)
    }

    /// Switches back to the version kept on disk; the version it leaves is kept in turn.
    public func rollBack(plugin id: String) async throws -> SwitchOutcome {
        guard let row = try database.plugin(id) else { throw ManagerError.unknownPlugin(id) }
        guard let previous = row.previousVersion, try database.version(id, previous) != nil else { throw ManagerError.noRollback(id) }
        database.record("rollback", plugin: id, version: previous, "rolling back from \(row.activeVersion)")
        return try await switchWhenIdle(id, to: previous)
    }

    func switchWhenIdle(_ id: String, to version: String) async throws -> SwitchOutcome {
        if await workers?.isIdle(plugin: id) ?? true {
            try await switchNow(id, to: version)
            return .switched(version)
        }
        try database.updatePlugin(id) { $0.pendingVersion = version }
        log("plugins: \(id) is busy; switching to \(version) when idle")
        return .pending(version)
    }

    /// The scheduler calls this when a plugin's last job ends: a pending switch happens now.
    public func pluginBecameIdle(_ id: String) async {
        guard let row = try? database.plugin(id), let pending = row.pendingVersion else { return }
        try? await switchNow(id, to: pending)
    }

    func switchNow(_ id: String, to version: String) async throws {
        guard let row = try database.plugin(id) else { throw ManagerError.unknownPlugin(id) }
        await workers?.retire(plugin: id)
        let from = row.activeVersion
        try database.updatePlugin(id) {
            $0.previousVersion = from
            $0.activeVersion = version
            $0.pendingVersion = nil
            $0.failure = nil
            if $0.latestVersion.flatMap(SemVer.init).map({ $0 <= SemVer(version)! }) == true {
                $0.latestVersion = nil
                $0.latestNotes = nil
                $0.latestURL = nil
                $0.latestPublishedAt = nil
            }
        }
        cache[id] = nil
        if let manifest = installed().first(where: { $0.id == id })?.manifest {
            // The team too: an approved update, or a rollback, may run under another signer than the version it replaces.
            try database.updatePlugin(id) {
                $0.title = manifest.title
                $0.summary = manifest.summary ?? ""
                $0.team = manifest.team
            }
            cache[id] = nil
        }
        // Keep the active version and the one it replaced; older ones go.
        for old in try database.versions(of: id) where old.version != version && old.version != from {
            try? FileManager.default.removeItem(at: paths.installDirectory(plugin: id, version: old.version))
            try database.deleteVersion(plugin: id, version: old.version)
        }
        database.record("switched", plugin: id, version: version, "now runs \(version); kept \(from) for rollback")
        log("plugins: \(id) switched \(from) → \(version)")
        await onChange?()
    }

    // MARK: - The trust list (AB-T-0411)

    /// Keeps a checked release aside for the operator. A release already held for the same plugin and version is
    /// replaced.
    func hold(_ staged: URL, manifest: PluginManifest, release: PluginRelease, repo: PluginRepository, kind: HeldRelease.Kind,
              signature: PluginVerifier.Signature, zipSHA256: String, manifestSHA256: String, why: String) throws -> HeldRelease {
        let fm = FileManager.default
        for old in try database.held() where old.pluginID == manifest.id && old.version == manifest.version {
            try? fm.removeItem(at: paths.held.appending(path: old.id))
            try database.deleteHeld(old.id)
        }
        let id = "h-" + UUID().uuidString.lowercased().prefix(8)
        let folder = paths.held.appending(path: id, directoryHint: .isDirectory)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let bundle = folder.appending(path: staged.lastPathComponent)
        try fm.moveItem(at: staged, to: bundle)
        let held = HeldRelease(
            id: id, kind: kind, pluginID: manifest.id, title: manifest.title, summary: manifest.summary ?? "",
            version: manifest.version, repo: repo.url.absoluteString, tag: release.tag, team: signature.team,
            signingIdentity: signature.commonName, notarized: signature.notarized, models: manifest.models.map(\.id),
            record: GaeaDatabase.VersionRecord(version: manifest.version, bundlePath: bundle.path, zipSHA256: zipSHA256,
                                               manifestSHA256: manifestSHA256, signature: signature.description,
                                               notarized: signature.notarized))
        try database.insertHeld(held)
        database.record("held", plugin: manifest.id, version: manifest.version,
                        "\(release.tag) from \(repo), signed by \(held.teamName) (\(signature.team)), \(why); held as \(id)")
        log("plugins: held \(manifest.id) \(manifest.version) as \(id): team \(signature.team), \(why)")
        return held
    }

    public func held() -> [HeldRelease] { (try? database.held()) ?? [] }

    public enum Approved: Sendable {
        /// The held release was a new plugin, now installed.
        case added(InstalledPlugin)
        /// The held release was an update, now installed beside the current version.
        case updated(String, SwitchOutcome)
        /// A team approved by its id: its installed plugins run again.
        case team(String, plugins: [String])
    }

    /// The operator trusts a held release's team, by the hold's id, and the install or update it held finishes. Given
    /// a team id instead, the team is trusted again from one of its installed or held plugins.
    public func approve(_ handle: String) async throws -> Approved {
        if let held = try database.held(handle) { return try await approve(held) }
        let team = handle.uppercased()
        guard !builtInTeams.contains(team) else { throw ManagerError.builtInTeam(team) }
        let rows = try database.plugins().filter { $0.team == team }
        if let held = try database.held().first(where: { $0.team == team }) {
            try trust(team: team, name: held.teamName)
            await onChange?()
            return .team(team, plugins: rows.map(\.id))
        }
        guard let row = rows.first else { throw ManagerError.unknownTeam(team) }
        let signature = try database.version(row.id, row.activeVersion)?.signature
        let name = signature.flatMap { PluginVerifier.Signature.holder($0.components(separatedBy: ", id ").first ?? "") } ?? team
        try trust(team: team, name: name)
        await onChange?()
        return .team(team, plugins: rows.map(\.id))
    }

    func trust(team: String, name: String) throws {
        guard !trustedTeams().contains(team) else { return }
        try database.trust(team: team, name: name)
        cache = [:]
        database.record("trusted", "team \(team) (\(name)) approved by the operator")
        log("plugins: trusted team \(team) (\(name))")
    }

    func approve(_ held: HeldRelease) async throws -> Approved {
        let fm = FileManager.default
        let folder = paths.held.appending(path: held.id)
        let staged = URL(fileURLWithPath: held.bundlePath)
        try trust(team: held.team, name: held.teamName)
        // The held bundle is checked again now that its team is trusted: nothing in it may have changed.
        do {
            _ = try PluginVerifier.verify(staged, trusting: trustedTeams())
        } catch {
            database.record("refused", plugin: held.pluginID, version: held.version, "held \(held.id): \(error)")
            throw error
        }
        if held.kind == .add, let existing = try database.plugin(held.pluginID) {
            throw ManagerError.alreadyAdded("\(existing.title) (\(existing.id))")
        }
        let destination = paths.installDirectory(plugin: held.pluginID, version: held.version)
        try? fm.removeItem(at: destination)
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let bundle = destination.appending(path: staged.lastPathComponent)
        try fm.moveItem(at: staged, to: bundle)
        var record = held.record
        record.bundlePath = bundle.path
        try database.deleteHeld(held.id)
        try? fm.removeItem(at: folder)
        switch held.kind {
        case .add:
            try database.insertPlugin(id: held.pluginID, repo: held.repo, title: held.title, summary: held.summary, team: held.team,
                                      version: record)
            database.record("installed", plugin: held.pluginID, version: held.version,
                            "added from \(held.repo) (\(held.tag)) after its team was approved; \(held.signature)")
            log("plugins: added \(held.pluginID) \(held.version), approved from \(held.id)")
            await onChange?()
            return .added(try launchable(held.pluginID))
        case .update:
            try database.insertVersion(record, plugin: held.pluginID)
            database.record("staged", plugin: held.pluginID, version: held.version, "approved from \(held.id) (\(held.tag))")
            let outcome = try await switchWhenIdle(held.pluginID, to: held.version)
            await onChange?()
            return .updated(held.pluginID, outcome)
        }
    }

    /// The operator declined a held release: what was downloaded goes.
    public func decline(_ id: String) throws -> HeldRelease {
        guard let held = try database.held(id) else { throw ManagerError.unknownHold(id) }
        try? FileManager.default.removeItem(at: paths.held.appending(path: id))
        try database.deleteHeld(id)
        database.record("declined", plugin: held.pluginID, version: held.version,
                        "the operator didn't trust \(held.teamName) (\(held.team)); \(held.id) dropped")
        log("plugins: declined \(held.id) (\(held.pluginID) \(held.version), team \(held.team))")
        return held
    }

    /// Stops trusting a team. Its plugins that Apple notarized keep running (G-32); the ones that aren't notarized stop,
    /// and their models leave the offers. Those stay installed, with the operator's on and off kept, and run again when
    /// the team is approved again. Returns the ids of the plugins that stopped.
    @discardableResult
    public func revoke(team: String) async throws -> [String] {
        let team = team.uppercased()
        guard !builtInTeams.contains(team) else { throw ManagerError.builtInTeam(team) }
        guard try database.trustedTeams().contains(where: { $0.team == team }) else { throw ManagerError.unknownTeam(team) }
        try database.untrust(team: team)
        cache = [:]
        let affected = installed().filter { $0.manifest.team == team && !$0.trusted }.map(\.id)
        for id in affected {
            await workers?.retire(plugin: id)
            database.record("untrusted", plugin: id,
                            "its team \(team) was removed from the trust list and this build isn't notarized; stopped until the team is trusted again")
        }
        database.record("untrusted", "team \(team) removed from the trust list")
        log("plugins: no longer trusting team \(team); stopped \(affected.isEmpty ? "nothing" : affected.joined(separator: ", "))")
        await onChange?()
        return affected
    }

    // MARK: - Enabling and removing

    /// Switches a whole plugin on or off (PLG-5). Off, its models leave the descriptors and its worker stops.
    /// Switching a quarantined plugin on clears its quarantine, and its crashes so far stop counting toward the next (G-26).
    public func setEnabled(_ enabled: Bool, plugin id: String) async throws {
        guard let row = try database.plugin(id) else { throw ManagerError.unknownPlugin(id) }
        let clears = enabled && row.quarantinedAt != nil
        try database.updatePlugin(id) {
            $0.enabled = enabled
            if clears {
                $0.quarantinedAt = nil
                $0.quarantineReason = nil
                $0.crashesClearedAt = Date()
            }
        }
        cache[id]?.enabled = enabled
        if !enabled { await workers?.retire(plugin: id) }
        if clears { database.record("quarantine_cleared", plugin: id, "the operator switched it on; its crash count starts again") }
        database.record(enabled ? "enabled" : "disabled", plugin: id, enabled ? "switched on" : "switched off")
        log("plugins: \(id) \(enabled ? "enabled" : "disabled")")
        await onChange?()
    }

    /// Switches a plugin off after repeated crashes (G-26): its models leave the offers and its worker stops, until the
    /// operator switches it on.
    public func quarantine(_ id: String, reason: String) async {
        try? database.updatePlugin(id) {
            $0.enabled = false
            $0.quarantinedAt = Date()
            $0.quarantineReason = reason
        }
        cache[id]?.enabled = false
        await workers?.retire(plugin: id)
        database.record("quarantined", plugin: id, "\(reason); switched off until the operator switches it on")
        log("plugins: quarantined \(id): \(reason)")
        await onChange?()
    }

    public func remove(plugin id: String) async throws {
        guard try database.plugin(id) != nil else { throw ManagerError.unknownPlugin(id) }
        await workers?.retire(plugin: id)
        try? FileManager.default.removeItem(at: paths.plugins.appending(path: id))
        try database.deletePlugin(id)
        cache[id] = nil
        database.record("removed", plugin: id, "removed with its versions")
        log("plugins: removed \(id)")
        await onChange?()
    }
}

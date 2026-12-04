import Foundation

/// Tells the fleet's GPU lock (AB-D-0307, claim file version 1) which worker is drawing: one announce claim per worker
/// job, written by the host for the worker (AB-T-0700).
///
/// - **Where:** `announce/<gaea pid>.gaea.<worker pid>.json` under `/Users/Shared/fleet-gpu` (`FLEET_GPU_DIR` for tests).
/// - **Best-effort only.** If `announce/` doesn't exist the Mac does no development: nothing is written and the folder is
///   never created. Every failure is swallowed, so a job is never failed or delayed by it.
/// - **Gaea never reads or waits on the exclusive lock.** Idle workers that only hold weights write nothing.
/// - A claim dies with Gaea or with the worker (its `gpu_pid`), so a crash needs no cleanup; Gaea still removes it.
public struct GpuAnnouncer: Sendable {
    public let announceDirectory: URL
    let hostPID: Int32

    public init(environment: [String: String] = ProcessInfo.processInfo.environment, hostPID: Int32 = getpid()) {
        let root = environment["FLEET_GPU_DIR"].flatMap { $0.isEmpty ? nil : $0 } ?? "/Users/Shared/fleet-gpu"
        announceDirectory = URL(fileURLWithPath: root, isDirectory: true).appending(path: "announce", directoryHint: .isDirectory)
        self.hostPID = hostPID
    }

    func file(worker: Int32) -> URL { announceDirectory.appending(path: "\(hostPID).gaea.\(worker).json") }

    /// Writes the claim for `worker`'s job, atomically. Returns whether a claim was written.
    @discardableResult
    public func announce(worker: Int32, plugin: String, model: String, job: String) -> Bool {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: announceDirectory.path, isDirectory: &isDirectory), isDirectory.boolValue
        else { return false }
        let claim: [String: Any] = [
            "v": 1, "kind": "announce", "pid": Int(hostPID), "gpu_pid": Int(worker), "who": "gaea",
            "since": Date().timeIntervalSince1970, "host": ProcessInfo.processInfo.hostName,
            "detail": ["plugin": plugin, "model": model, "job": job],
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: claim, options: [.sortedKeys]) else { return false }
        return (try? data.write(to: file(worker: worker), options: .atomic)) != nil
    }

    /// Removes `worker`'s claim, if there is one.
    public func withdraw(worker: Int32) {
        try? FileManager.default.removeItem(at: file(worker: worker))
    }
}

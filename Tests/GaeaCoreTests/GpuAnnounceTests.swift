import Darwin
import Foundation
import GaeaProtocol
import Testing
@testable import GaeaCore

/// The fleet GPU lock (AB-D-0307, AB-T-0700): Gaea announces each worker job, and nothing when the folder isn't there.
@Suite(.serialized) struct GpuAnnounceTests {
    func scratch() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "gaea-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func claims(_ dir: URL) -> [[String: Any]] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasPrefix(".") }
            .compactMap { (try? Data(contentsOf: $0)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } }
    }

    @Test func aClaimIsWrittenAndWithdrawnAndNothingWithoutTheFolder() throws {
        let root = try scratch()
        let announcer = GpuAnnouncer(environment: ["FLEET_GPU_DIR": root.path], hostPID: 4242)
        // No `announce/`: nothing is written, nothing is created, nothing throws.
        #expect(!announcer.announce(worker: 77, plugin: "p", model: "m", job: "job_1"))
        #expect(!FileManager.default.fileExists(atPath: announcer.announceDirectory.path))
        announcer.withdraw(worker: 77)

        try FileManager.default.createDirectory(at: announcer.announceDirectory, withIntermediateDirectories: true)
        #expect(announcer.announce(worker: 77, plugin: "com.example.p", model: "m", job: "job_1"))
        let file = announcer.announceDirectory.appending(path: "4242.gaea.77.json")
        #expect(FileManager.default.fileExists(atPath: file.path))
        let claim = try #require(claims(announcer.announceDirectory).first)
        #expect(claim["v"] as? Int == 1 && claim["kind"] as? String == "announce" && claim["who"] as? String == "gaea")
        #expect(claim["pid"] as? Int == 4242 && claim["gpu_pid"] as? Int == 77)
        let since = try #require(claim["since"] as? Double)
        #expect(abs(since - Date().timeIntervalSince1970) < 60, "Unix seconds, not milliseconds")
        #expect((claim["detail"] as? [String: String]) == ["plugin": "com.example.p", "model": "m", "job": "job_1"])
        announcer.withdraw(worker: 77)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    /// A demo job: its claim is there while it runs and gone after; a worker killed mid-job leaves none, and the requeued
    /// run's claim names the new worker.
    @Test(.enabled(if: FileManager.default.fileExists(atPath: TrustTests.demoZip.path)))
    func aWorkerJobIsAnnouncedWhileItRuns() async throws {
        let dir = try scratch()
        let root = dir.appending(path: "fleet-gpu")
        let announcer = GpuAnnouncer(environment: ["FLEET_GPU_DIR": root.path])
        try FileManager.default.createDirectory(at: announcer.announceDirectory, withIntermediateDirectories: true)
        let manager = try TrustTests().manager(dir, ownTeamTrusted: true)
        guard case .installed(let demo) = try await manager.add(repository: "https://github.com/xocialize-code/gaea-plugin-demo") else {
            Issue.record("the demo was held"); return
        }
        let scheduler = Scheduler(manager: manager, database: await manager.database, paths: await manager.paths, log: await manager.log,
                                  budgetBytes: 40_000_000_000, announcer: announcer)
        await manager.attach(workers: scheduler, onChange: {})
        func long(_ name: String) -> WorkerJob {
            WorkerJob(job: name, pluginID: demo.id, model: "demo-matmul", operation: "x-gaea.demo.matmul",
                      params: ["n": 2048, "iterations": 300], outputDir: dir.appending(path: "spool/\(name)"))
        }

        // Runs: one claim, for this worker and this job, while it runs; none after.
        let job = Task { try await scheduler.run(long("job_seen"), progress: { _ in }) }
        var seen: [String: Any]?
        for _ in 0..<400 where seen == nil {
            seen = claims(announcer.announceDirectory).first
            try await Task.sleep(for: .milliseconds(25))
        }
        let claim = try #require(seen)
        let worker = await scheduler.processes().first { $0.pluginID == demo.id }?.pid
        #expect(claim["gpu_pid"] as? Int == worker.map(Int.init) && claim["pid"] as? Int == Int(getpid()))
        #expect((claim["detail"] as? [String: String])?["job"] == "job_seen")
        _ = try await job.value
        #expect(claims(announcer.announceDirectory).isEmpty)

        // Killed mid-job: the claim goes with the attempt, and the requeued run writes its own.
        let again = Task { try await scheduler.run(long("job_killed"), progress: { _ in }) }
        var victim: Int32?
        for _ in 0..<400 where victim == nil {
            if !claims(announcer.announceDirectory).isEmpty { victim = await scheduler.processes().first { $0.pluginID == demo.id }?.pid }
            try await Task.sleep(for: .milliseconds(25))
        }
        let killed = try #require(victim)
        kill(killed, SIGKILL)
        var other: Int?
        for _ in 0..<600 where other == nil {
            other = claims(announcer.announceDirectory).compactMap { $0["gpu_pid"] as? Int }.first { $0 != Int(killed) }
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(other != nil, "the requeued run announces its new worker")
        #expect(!claims(announcer.announceDirectory).contains { $0["gpu_pid"] as? Int == Int(killed) })
        _ = try await again.value
        #expect(claims(announcer.announceDirectory).isEmpty)
        await scheduler.stopAll()
    }
}

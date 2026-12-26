import Foundation
import GaeaProtocol
import Testing
@testable import GaeaCore

/// A cancel never leaves a run going in the worker (AB-T-0783). The demo plugin, when it is built next door.
@Suite(.serialized) struct CancelTests {
    /// The lines the host sent about `job`, by type, in order.
    static func sent(_ transcript: URL, job: String) throws -> [String] {
        try String(contentsOf: transcript, encoding: .utf8).split(separator: "\n").compactMap { line in
            guard line.hasPrefix("H "),
                  let message = try JSONSerialization.jsonObject(with: Data(line.dropFirst(2).utf8)) as? [String: Any],
                  message["job"] as? String == job else { return nil }
            return message["type"] as? String
        }
    }

    static func validate(_ transcript: URL) throws {
        let validate = Process()
        validate.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        validate.arguments = [repoRoot.appending(path: "tools/validate.py").path, "--transcript", transcript.path]
        try validate.run()
        validate.waitUntilExit()
        #expect(validate.terminationStatus == 0, "validate.py rejected \(transcript.path)")
    }

    /// Cancelled while its model loads: the job ends cancelled, the worker is never sent its run, and the next job runs.
    /// It used to be sent `cancel` and then `run`, and ran to its end.
    @Test(.enabled(if: FileManager.default.fileExists(atPath: TrustTests.demoZip.path)))
    func aJobCancelledWhilePreparingNeverRuns() async throws {
        let dir = try TrustTests().scratch()
        let manager = try TrustTests().manager(dir, ownTeamTrusted: true)
        guard case .installed(let demo) = try await manager.add(repository: "https://github.com/xocialize-code/gaea-plugin-demo") else {
            Issue.record("the demo was held")
            return
        }
        let scheduler = Scheduler(manager: manager, database: await manager.database, paths: await manager.paths,
                                  log: await manager.log, budgetBytes: 40_000_000_000)
        await manager.attach(workers: scheduler, onChange: {})
        func matmul(_ name: String, n: Int, iterations: Int) -> WorkerJob {
            WorkerJob(job: name, pluginID: demo.id, model: "demo-matmul", operation: "x-gaea.demo.matmul",
                      params: ["n": .int(Int64(n)), "iterations": .int(Int64(iterations))], outputDir: dir.appending(path: "spool/\(name)"))
        }

        // The job cancels itself at its first `loading` line, which comes just before `prepare` is sent.
        let job = Task {
            try await scheduler.run(matmul("job_early", n: 2048, iterations: 200)) { line in
                if line["stage"]?.stringValue == "loading" { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        await #expect(throws: CancellationError.self) { try await job.value }

        _ = try await scheduler.run(matmul("job_next", n: 256, iterations: 1), progress: { _ in })
        let transcript = try #require(await scheduler.transcript(plugin: demo.id))
        await scheduler.stopAll()
        #expect(try Self.sent(transcript, job: "job_early") == [])
        #expect(try Self.sent(transcript, job: "job_next") == ["run"])
        try Self.validate(transcript)
    }

    /// Cancelled at any moment around the `run` line: either the worker never hears of the job, or it gets `run` and
    /// then one `cancel`, and the job ends cancelled long before it would have finished.
    @Test(.enabled(if: FileManager.default.fileExists(atPath: WorkerProcessTests.demo.path)))
    func aCancelNeverGoesOutBeforeItsRun() async throws {
        let dir = try TrustTests().scratch()
        let bundle = WorkerProcessTests.demo
        let data = try Data(contentsOf: bundle.appending(path: "Contents/Resources/manifest.json"))
        let manifest = try JSONDecoder().decode(PluginManifest.self, from: data)
        let worker = WorkerProcess(pluginID: manifest.id, version: manifest.version, bundle: bundle, manifest: manifest,
                                   manifestData: data, cacheRoot: dir, log: dir.appending(path: "w.log"), sessions: dir)
        _ = try await worker.start()
        try await worker.configure(budget: WorkerBudgetWire(ceilingBytes: 8_000_000_000), modelsRoot: dir, cacheRoot: dir, settings: [:])
        try await worker.prepare(model: "demo-matmul", lane: "fp32")
        let transcript = try #require(worker.transcriptURL)
        let clock = ContinuousClock()
        var ran = 0
        for i in 0..<60 {
            let name = "job_\(i)"
            let job = Task.detached {
                try await worker.run(job: name, ["operation": "x-gaea.demo.matmul", "model": "demo-matmul", "lane": "fp32", "inputs": [:],
                                                 "params": ["n": 4096, "iterations": 1000],
                                                 "output_dir": .string(dir.appending(path: "spool/\(name)").path)])
            }
            // From at once to 118 µs later: before the `run` is written, while it is, and after.
            let until = clock.now + .microseconds(2 * i)
            while clock.now < until {}
            let began = clock.now
            job.cancel()
            await #expect { _ = try await job.value } throws: { $0 is CancellationError || ($0 as? WorkerFailure)?.code == "cancelled" }
            #expect(clock.now - began < .seconds(5), "\(name) ran on after its cancel")
            let lines = try Self.sent(transcript, job: name)
            #expect(lines == [] || lines == ["run", "cancel"], "\(name): \(lines)")
            if !lines.isEmpty { ran += 1 }
        }
        print("cancelled around the run line: \(ran) of 60 reached the worker")
        _ = await worker.stop(unloading: ["demo-matmul"])
        try Self.validate(transcript)
    }
}

extension Scheduler {
    func transcript(plugin: String) -> URL? { slots[plugin]?.worker.transcriptURL }
}

import Foundation
import Testing
@testable import GaeaCore

/// The browser origins an operator lets call MES (AB-A-0384, Base §3.2): exact origins only, empty by default.
@Suite struct AllowedOriginsTests {
    @Test func originsAreKeptAsABrowserSendsThem() throws {
        #expect(try AllowedOrigins.normalize("http://127.0.0.1:5185") == "http://127.0.0.1:5185")
        #expect(try AllowedOrigins.normalize("  HTTPS://VRMXStudio.com/ ") == "https://vrmxstudio.com")
        #expect(try AllowedOrigins.normalize("https://vrmxstudio.com:443") == "https://vrmxstudio.com")
        #expect(try AllowedOrigins.normalize("http://localhost:80") == "http://localhost")
        #expect(try AllowedOrigins.normalize("http://localhost:8080") == "http://localhost:8080")
        #expect(try AllowedOrigins.normalize("http://[::1]:5185") == "http://[::1]:5185")
    }

    @Test func anythingButAnExactOriginIsRefused() {
        for text in ["", "null", "NULL", "*", "http://*.example.com", "https://*", "127.0.0.1:5185", "ftp://example.com",
                     "file:///tmp/x.html", "http://example.com/editor", "http://example.com?x=1", "http://example.com#a",
                     "http://user:pw@example.com", "http://", "example.com"] {
            #expect(throws: AllowedOrigins.Invalid.self, "\(text)") { try AllowedOrigins.normalize(text) }
        }
    }

    @Test func theListIsEmptyByDefaultAndChangesOneAtATime() throws {
        let db = try GaeaDatabase()
        #expect(AllowedOrigins.stored(db).isEmpty)
        #expect(try AllowedOrigins.change(db, add: "http://127.0.0.1:5185") == ["http://127.0.0.1:5185"])
        #expect(try AllowedOrigins.change(db, add: "HTTP://127.0.0.1:5180/") == ["http://127.0.0.1:5180", "http://127.0.0.1:5185"])
        #expect(try AllowedOrigins.change(db, add: "http://127.0.0.1:5185") == ["http://127.0.0.1:5180", "http://127.0.0.1:5185"])
        #expect(throws: AllowedOrigins.Invalid.self) { try AllowedOrigins.change(db, add: "*") }
        #expect(throws: AllowedOrigins.Invalid.self) { try AllowedOrigins.change(db, remove: "https://elsewhere.example") }
        #expect(try AllowedOrigins.change(db, remove: "http://127.0.0.1:5180") == ["http://127.0.0.1:5185"])
        #expect(try AllowedOrigins.change(db, remove: "http://127.0.0.1:5185").isEmpty)
        #expect(try db.setting(AllowedOrigins.setting) == nil)
    }

    @Test func theAnswerSaysWhatThisLaunchServes() {
        let none = GaeaHost.originsText(kept: [], serving: [], launchOnly: [])
        #expect(none.contains("No browser origins are allowed") && !none.contains("next launch"))
        let added = GaeaHost.originsText(kept: ["http://127.0.0.1:5185"], serving: [], launchOnly: [])
        #expect(added.contains("http://127.0.0.1:5185") && added.contains("next launch") && added.contains("serves none"))
        let same = GaeaHost.originsText(kept: ["http://127.0.0.1:5185"], serving: ["http://127.0.0.1:5185", "http://localhost:3000"],
                                        launchOnly: ["http://localhost:3000"])
        #expect(same.contains("--allow-origin") && !same.contains("next launch"))
    }

    @Test func aHostServesTheOperatorsListAndTheLaunchsOwn() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "go-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let paths = GaeaPaths(root: dir.appending(path: "h"), modelsRoot: dir.appending(path: "m"))
        try paths.create()
        try AllowedOrigins.change(try GaeaDatabase(path: paths.database), add: "http://127.0.0.1:5185")
        var options = GaeaHost.Options()
        options.port = 0
        options.advertise = false
        options.echoLog = false
        options.appBundle = nil
        options.allowedOrigins = ["http://localhost:3000"]
        let host = try GaeaHost(paths: paths, options: options)
        #expect(host.servingOrigins == ["http://127.0.0.1:5185", "http://localhost:3000"])
    }
}

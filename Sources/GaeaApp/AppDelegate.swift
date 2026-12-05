import AppKit
import Foundation
import GaeaConsole
import GaeaCore
import MESEngineUI
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let launch: Launch
    private let console = EngineConsoleModel(info: EngineConsoleInfo(name: "Gaea", profile: "Image · Audio · Video",
                                                                     symbol: "square.stack.3d.up", version: Gaea.version))
    private let system = SystemMonitorStore()
    private let menuBar = MenuBarPreferences()
    private var window: EngineConsoleWindowController?
    private var statusItem: EngineStatusItemController?
    private var settings: SettingsWindowController?
    private var starter: StarterWindowController?
    /// What a `gaea://` link asked for before the server was up (G-33).
    private enum Link { case starter, console }
    private var pendingLink: Link?
    private var serves = false
    /// The window a second Gaea shows when one is already serving here; it has no host.
    private var alreadyRunning: NSWindow?
    private var host: GaeaHost?
    private var serving: Task<Void, Never>?
    /// The app menu's update item: "Check for Updates…", or "Update to Gaea 1.9.0…" once a newer release is known.
    private var updateItem: NSMenuItem?
    private var updateWatch: Task<Void, Never>?
    private var modeSummary = ""

    init(launch: Launch) {
        self.launch = launch
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let (menu, updateItem) = Self.mainMenu()
        NSApp.mainMenu = menu
        self.updateItem = updateItem
        var options = launch.options
        if options.paired, !launch.approvePairings {
            // Base §5: a person on this Mac approves each pairing, comparing the code on both screens.
            options.pairingApproval = { prompt in
                await MainActor.run {
                    let alert = NSAlert()
                    alert.messageText = "Pair “\(prompt.clientName)” with Gaea?"
                    alert.informativeText = "Its screen should show \(prompt.code). Only approve if it does."
                    alert.addButton(withTitle: "Pair")
                    alert.addButton(withTitle: "Don’t Pair")
                    NSApp.activate()
                    return alert.runModal() == .alertFirstButtonReturn
                }
            }
        }
        // Another Gaea serves from this folder (started headless, say, and a `gaea://` link started this copy): open
        // nothing of its, and say how it is run.
        if launch.snapshot == nil, OperatorServer.isAnswering(GaeaPaths().socket) {
            showAlreadyRunning()
            return
        }
        let host: GaeaHost
        do {
            host = try GaeaHost(options: options)
        } catch {
            console.status = .failed("\(error)")
            fail("\(error)")
            return
        }
        self.host = host
        system.processSource = host.processSource
        if launch.snapshot == nil {
            let window = EngineConsoleWindowController(console: console, system: system, menuBar: menuBar)
            self.window = window
            statusItem = EngineStatusItemController(console: console, system: system, menuBar: menuBar) { window.show($0) }
            window.show(.plugins)
        }
        let console = self.console
        let backend = GaeaConsoleBackend(host: host)
        let plugins = GaeaPluginBackend(host: host)
        let snapshot = launch.snapshot
        modeSummary = launch.options.paired ? "Paired mode · any Mac on the network" : "Open mode · this Mac only"
        serving = Task {
            do {
                try await host.run { _ in
                    await MainActor.run {
                        console.endpoint = host.endpoint
                        console.modeSummary = self.modeSummary
                        console.attach(backend, plugins: plugins)
                        if snapshot == nil {
                            self.watchForUpdates(host)
                            self.serves = true
                            Task { @MainActor in await self.afterServing(host) }
                        }
                    }
                    if let snapshot {
                        Task { @MainActor in await self.renderSnapshots(to: snapshot) }
                    }
                }
            } catch is CancellationError {
            } catch where host.relaunchTarget != nil {
            } catch {
                await MainActor.run { self.fail("\(error)") }
            }
            // An update is in place (G-24): this Gaea has stopped serving; the new one starts once this one exits.
            if let app = host.relaunchTarget {
                await host.scheduler.stopAll()
                host.operatorServer.stop()
                do {
                    try Relaunch.afterExit(app, arguments: Relaunch.arguments(Array(CommandLine.arguments.dropFirst()),
                                                                              servedPort: host.servedPort))
                } catch {
                    FileHandle.standardError.write(Data("Gaea: couldn't relaunch \(app.path): \(error)\n".utf8))
                }
                exit(0)
            }
        }
        let serving = self.serving
        host.onRelaunch { serving?.cancel() }
    }

    private func fail(_ message: String) {
        FileHandle.standardError.write(Data("Gaea: \(message)\n".utf8))
        if launch.snapshot != nil { exit(1) }
        console.status = .failed(message)
    }

    @objc func showSettings(_ sender: Any?) { showSettings(tab: nil) }

    // MARK: - The starter set (G-33)

    /// A Gaea with no plugins offers nothing, so it opens on Get Started. So does a `gaea://starter` link that started it.
    private func afterServing(_ host: GaeaHost) async {
        let link = pendingLink
        pendingLink = nil
        if let link { log(link) }
        if link == .starter { showStarter(nil) } else if await host.manager.installed().isEmpty { showStarter(nil) }
    }

    @objc func showStarter(_ sender: Any?) {
        guard let host else { return }
        if starter == nil {
            starter = StarterWindowController(host: host) { [weak self] in
                guard let self else { return }
                Task { await self.console.refreshPlugins(); await self.console.refreshModels() }
            }
        }
        host.log("app: showing Get Started")
        starter?.show()
    }

    /// `gaea://starter` brings up Get Started. Anything else after `gaea://` opens the console. A link carries nothing:
    /// it names no plugin and installs nothing, so whatever opened it gets a window and no more.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme?.lowercased() == "gaea" {
            let link: Link = StarterSet.isLink(url) ? .starter : .console
            guard alreadyRunning == nil else { NSApp.activate(); alreadyRunning?.makeKeyAndOrderFront(nil); continue }
            // A link that started Gaea is answered once it serves (`afterServing`).
            guard serves else { pendingLink = pendingLink == .starter ? .starter : link; continue }
            log(link)
            if link == .starter { showStarter(nil) } else { window?.show(.plugins) }
        }
    }

    /// The kind only: what follows `gaea://` is someone else's text.
    private func log(_ link: Link) {
        host?.log("app: opened by a gaea:// link (\(link == .starter ? "the starter set" : "the console"))")
    }

    private func showAlreadyRunning() {
        let helper = Bundle.main.bundleURL.appending(path: "Contents/Helpers/gaea")
        let cli = FileManager.default.isExecutableFile(atPath: helper.path) ? "'\(helper.path)'" : "gaea"
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 320), styleMask: [.titled, .closable],
                              backing: .buffered, defer: false)
        window.title = "Gaea"
        window.isReleasedWhenClosed = false
        let content = NSHostingView(rootView: AlreadyRunningView(cli: cli))
        window.contentView = content
        window.setContentSize(content.fittingSize)
        window.center()
        alreadyRunning = window
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            Task { @MainActor in NSApp.terminate(nil) }
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// The app menu's update item: Settings on its Updates tab, checking as it opens.
    @objc func showUpdates(_ sender: Any?) {
        showSettings(tab: .updates)
        if let host { Task { await host.updater.check(); self.show(update: await host.updater.status()) } }
    }

    private func showSettings(tab: SettingsTab?) {
        guard let host else { return }
        if settings == nil { settings = SettingsWindowController(host: host) }
        settings?.show(tab)
    }

    /// Keeps Gaea's own update where the operator already looks: a line in the console's status card and the app
    /// menu's item. Until now a newer Gaea showed only in Settings' Updates tab and `gaea status`, so a server could sit
    /// five releases behind and refuse a plugin without saying why.
    private func watchForUpdates(_ host: GaeaHost) {
        updateWatch?.cancel()
        updateWatch = Task { [weak self] in
            while !Task.isCancelled {
                let status = await host.updater.status()
                self?.show(update: status)
                try? await Task.sleep(for: .seconds(status.lastChecked == nil ? 2 : 15))
            }
        }
    }

    private func show(update status: GaeaUpdater.Status) {
        // The console's own place for it (MESEngineUI 0.16.0, AB-A-0305): a banner above every page, a mark on the
        // menu-bar icon and a menu item, each opening Settings on Updates. A rollback in progress keeps to the status
        // card, where every state of the updater is still said in words.
        let version = status.rollingBack ? nil : status.staged ?? status.latest
        let update = version.map {
            EngineUpdate(version: $0, publishedAt: status.latestPublishedAt, url: status.latestURL.flatMap(URL.init(string:)))
        }
        if console.engineUpdate != update { console.engineUpdate = update }
        let staged = update != nil && status.staged != nil
        if console.engineUpdateStaged != staged { console.engineUpdateStaged = staged }
        if console.onEngineUpdate == nil { console.onEngineUpdate = { [weak self] in self?.showUpdates(nil) } }
        let notice = update == nil ? GaeaHost.updateNotice(status) : nil
        let summary = notice.map { "\(modeSummary)\n\($0)" } ?? modeSummary
        if console.modeSummary != summary { console.modeSummary = summary }
        let title = status.staged == nil ? status.latest.map { "Update to Gaea \($0)…" } ?? "Check for Updates…" : "Updates…"
        if updateItem?.title != title { updateItem?.title = title }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let host, let serving else { return .terminateNow }
        Task {
            serving.cancel()
            await host.scheduler.stopAll()
            host.operatorServer.stop()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// Renders the Plugins, Models and System pages, light and dark, the way MESKit's console gallery does.
    private func renderSnapshots(to directory: URL) async {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // One run of the demo's GPU loop, when it's on, so the System page has a live worker to show.
        if let host, let first = await host.engine.catalog().first(where: { $0.plugin.enabled && $0.model.id == "demo-matmul" }) {
            let job = WorkerJob(job: "job_snapshot", pluginID: first.plugin.id, model: first.model.id, operation: first.operation,
                                params: ["n": 4096, "iterations": 20, "holdBytes": 1_000_000_000],
                                outputDir: host.paths.spool.appending(path: "snapshot"))
            _ = try? await host.scheduler.run(job) { _ in }
        }
        await host?.manager.checkForUpdates()
        // Gaea's own update, as the running app shows it: the console's banner when a newer release is out.
        if let host { await host.updater.check(); show(update: await host.updater.status()) }
        await console.refreshModels()
        await console.refreshPlugins()
        await system.sampleNow()
        try? await Task.sleep(for: .seconds(1))
        await system.sampleNow()
        let pages: [(String, () -> Void)] = [
            ("plugins", { self.console.section = .plugins; self.console.selectedPluginID = self.console.plugins.first?.id }),
            ("models", { self.console.section = .models; self.console.selectedModelID = self.console.models.first?.id }),
            ("system-memory", { self.console.section = .system; self.system.tab = .memory }),
            ("system-overview", { self.console.section = .system; self.system.tab = .overview }),
        ]
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            for (name, select) in pages {
                select()
                let view = NSHostingView(rootView: EngineConsoleView(console: console, system: system, menuBar: menuBar)
                    .background(Color(nsColor: .windowBackgroundColor)))
                view.appearance = NSAppearance(named: appearance)
                view.frame = NSRect(x: 0, y: 0, width: 1320, height: 1000)
                let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: appearance)
                window.contentView = view
                view.layoutSubtreeIfNeeded()
                try? await Task.sleep(for: .milliseconds(800))
                view.layoutSubtreeIfNeeded()
                guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: rep)
                let file = directory.appendingPathComponent("console-\(name)-\(appearance == .aqua ? "light" : "dark").png")
                try? rep.representation(using: .png, properties: [:])?.write(to: file)
                print("wrote \(file.path)")
            }
        }
        // Gaea's own Settings: the general tab (the models folder, browser origins), the adapters tab (GPP-1 §4.8) and the updates tab (G-24).
        if let host {
            await host.updater.check()
            let tabs: [(String, AnyView)] = [("general", AnyView(SettingsView(host: host))), ("adapters", AnyView(AdaptersView(host: host))), ("updates", AnyView(UpdatesView(host: host)))]
            for (tab, content) in tabs {
                for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                    let view = NSHostingView(rootView: content.frame(width: 720, height: 760)
                        .background(Color(nsColor: .windowBackgroundColor)))
                    view.appearance = NSAppearance(named: appearance)
                    view.frame = NSRect(x: 0, y: 0, width: 720, height: 760)
                    let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                    window.appearance = NSAppearance(named: appearance)
                    window.contentView = view
                    view.layoutSubtreeIfNeeded()
                    try? await Task.sleep(for: .milliseconds(1200))
                    view.layoutSubtreeIfNeeded()
                    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                    view.cacheDisplay(in: view.bounds, to: rep)
                    let file = directory.appendingPathComponent("settings-\(tab)-\(appearance == .aqua ? "light" : "dark").png")
                    try? rep.representation(using: .png, properties: [:])?.write(to: file)
                    print("wrote \(file.path)")
                }
            }
        }
        // Get Started (G-33), as this server would show it.
        if let host {
            let model = StarterModel(host: host)
            await model.refresh()
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                let view = NSHostingView(rootView: StarterView(model: model).frame(width: 660, height: 820)
                    .background(Color(nsColor: .windowBackgroundColor)))
                view.appearance = NSAppearance(named: appearance)
                view.frame = NSRect(x: 0, y: 0, width: 660, height: 820)
                let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: appearance)
                window.contentView = view
                view.layoutSubtreeIfNeeded()
                try? await Task.sleep(for: .milliseconds(1200))
                view.layoutSubtreeIfNeeded()
                guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: rep)
                let file = directory.appendingPathComponent("starter-\(appearance == .aqua ? "light" : "dark").png")
                try? rep.representation(using: .png, properties: [:])?.write(to: file)
                print("wrote \(file.path)")
            }
        }
        // Not NSApp.terminate: called from this main-actor task, its terminateLater reply would wait on another main-actor
        // task that can't start until this one returns, so the snapshot never quit.
        serving?.cancel()
        await host?.scheduler.stopAll()
        host?.operatorServer.stop()
        exit(0)
    }

    private static func mainMenu() -> (NSMenu, update: NSMenuItem) {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let update = appMenu.addItem(withTitle: "Check for Updates…", action: #selector(AppDelegate.showUpdates(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Get Started…", action: #selector(AppDelegate.showStarter(_:)), keyEquivalent: "")
        appMenu.addItem(withTitle: "Settings…", action: #selector(AppDelegate.showSettings(_:)), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Gaea", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        return (main, update)
    }
}

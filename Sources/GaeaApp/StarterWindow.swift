import AppKit
import GaeaCore
import GaeaOperator
import SwiftUI

/// The Get Started window (G-33, AB-T-0731): on a Gaea with no plugins, what the starter set would install and
/// download here, and one button that does it. The same thing as `gaea starter` and `gaea starter add`.
///
/// A client can bring it up with `gaea://starter`, and that is all a client can do: the link carries nothing, and the
/// person adds the set here.
@MainActor @Observable
final class StarterModel {
    /// One step of an add: a plugin's install or a model's download.
    struct Step: Identifiable, Equatable {
        enum State: Equatable { case waiting, running, done, failed(String) }
        var id: String
        var title: String
        var detail = ""
        var fraction: Double?
        var state = State.waiting
    }

    let host: GaeaHost
    var preview: StarterPreview?
    /// The models whose weights the add downloads, or checks when they read as there. The preview's default until the
    /// operator ticks or unticks one.
    var chosen: Set<String> = []
    private var touched = false
    var steps: [Step] = []
    var working = false
    var rootError: String?
    /// Called after an add that installed something, so the console shows it.
    var onAdded: () -> Void = {}

    init(host: GaeaHost) { self.host = host }

    func refresh() async {
        let preview = await host.starterPreview()
        self.preview = preview
        if !touched { chosen = preview.defaultFetch }
    }

    func set(_ model: String, fetched: Bool) {
        touched = true
        if fetched { chosen.insert(model) } else { chosen.remove(model) }
    }

    /// What the button would download, and what the volume lacks for it.
    var downloadBytes: UInt64 { preview?.downloadBytes(fetching: chosen) ?? 0 }
    var shortfall: UInt64? { preview?.shortfall(fetching: chosen) }
    /// Whether there is anything for the button to do.
    var hasWork: Bool {
        guard let preview else { return false }
        return preview.plugins.contains(where: \.addable)
            || preview.plugins.filter { $0.installed || $0.addable }.flatMap(\.models).contains { chosen.contains($0.id) }
    }

    func setModelsRoot(_ url: URL?) async {
        do {
            try await host.scheduler.setModelsRoot(url)
            rootError = nil
        } catch {
            rootError = "\(error)"
        }
        await refresh()
    }

    /// Installs the plugins that are to add, then downloads the chosen weights, one step at a time. A step that fails
    /// stops the rest and says why; what was done stays done.
    func add() async {
        guard let preview, !working, shortfall == nil else { return }
        working = true
        defer { working = false }
        let plugins = preview.plugins.filter(\.addable)
        let models = preview.plugins.filter { $0.installed || $0.addable }
            .flatMap { plugin in plugin.models.filter { chosen.contains($0.id) }.map { (plugin, $0) } }
        steps = plugins.map { Step(id: $0.id, title: "Install \($0.title) \($0.version ?? "")") }
            + models.map {
                Step(id: $0.1.id, title: $0.1.present ? "Check \($0.1.title)" : "Download \($0.1.title)",
                     detail: $0.1.present ? "checking" : "about \(StarterPreview.gb($0.1.downloadBytes))")
            }
        var installed = false
        for plugin in plugins {
            guard await run(plugin.id, { progress in
                try await self.host.addStarter(plugin: plugin.id) { fraction in progress(fraction, nil, nil) }
            }) else { break }
            installed = true
        }
        if !steps.contains(where: { if case .failed = $0.state { true } else { false } }) {
            for (plugin, model) in models {
                guard await run(model.id, { progress in
                    _ = try await self.host.scheduler.fetch(pluginID: plugin.id, model: model.id, lane: model.lane, progress: progress)
                }) else { break }
            }
        }
        if installed { onAdded() }
        // What was fetched is done with; what the operator left unticked stays unticked.
        touched = true
        for step in steps where step.state == .done { chosen.remove(step.id) }
        await refresh()
    }

    /// Runs one step, keeping its line current. False when it failed.
    private func run(_ id: String,
                     _ work: @escaping (@escaping @Sendable (Double, Int64?, Int64?) -> Void) async throws -> Void) async -> Bool {
        update(id) { $0.state = .running }
        do {
            try await work { fraction, done, total in
                Task { @MainActor in
                    self.update(id) { step in
                        guard step.state == .running else { return }
                        step.fraction = fraction
                        if let done, let total, total > 0 {
                            step.detail = "\(StarterPreview.gb(UInt64(max(0, done)))) of \(StarterPreview.gb(UInt64(total)))"
                        }
                    }
                }
            }
            update(id) { $0.state = .done; $0.fraction = 1 }
            return true
        } catch {
            update(id) { $0.state = .failed("\(error)") }
            return false
        }
    }

    private func update(_ id: String, _ change: (inout Step) -> Void) {
        guard let i = steps.firstIndex(where: { $0.id == id }) else { return }
        change(&steps[i])
    }
}

struct StarterView: View {
    @Bindable var model: StarterModel
    var onDone: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Get started with Gaea").font(.title2.weight(.semibold))
                        Text("Gaea runs models as plugins, and a new server has none. This adds the two an image editor needs "
                             + "first. You can add others, or remove these, in the console’s Plugins page.")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                if !model.steps.isEmpty {
                    Section("Progress") { ForEach(model.steps) { StepRow(step: $0) } }
                }
                if let preview = model.preview {
                    Section("This Mac") {
                        LabeledContent("Models folder") {
                            Text(preview.modelsRoot).textSelection(.enabled).lineLimit(2).truncationMode(.middle)
                        }
                        LabeledContent("Free there") { Text(preview.freeBytes.map(StarterPreview.gb) ?? "Unknown") }
                        LabeledContent("Memory budget") { Text(StarterPreview.gb(preview.budgetBytes)) }
                        HStack {
                            Button("Choose Folder…", action: chooseRoot).disabled(model.working)
                            Text("Weights download here, and every plugin shares them.").font(.callout).foregroundStyle(.secondary)
                        }
                        if let error = model.rootError { Text(error).font(.callout).foregroundStyle(.red) }
                    }
                    ForEach(preview.plugins) { plugin in
                        Section { PluginRows(model: model, plugin: plugin, budget: preview.budgetBytes) }
                    }
                } else {
                    Section { ProgressView("Reading the plugins’ releases…") }
                }
            }
            .formStyle(.grouped)
            Divider()
            footer.padding(16)
        }
        .frame(minWidth: 620, minHeight: 560)
        .task { await model.refresh() }
    }

    @ViewBuilder private var footer: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if let short = model.shortfall {
                    Text("The models folder’s volume lacks \(StarterPreview.gb(short)).").foregroundStyle(.red)
                    Text("Choose another folder, or untick a download.").font(.callout).foregroundStyle(.secondary)
                } else if model.preview?.complete == true {
                    Text("The starter set is installed, and its weights are here.")
                } else if model.working {
                    Text("Working. Jobs still run while weights download.").foregroundStyle(.secondary)
                } else if model.hasWork {
                    Text("Downloads about \(StarterPreview.gb(model.downloadBytes)).")
                    if model.preview?.plugins.contains(where: \.addable) == true {
                        Text("Each plugin is checked as any plugin is, and taken only from Gaea’s own team.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                } else if model.preview != nil {
                    Text("Nothing is ticked.").foregroundStyle(.secondary)
                    Text("A model left unticked downloads its weights on its first job.").font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if model.working { ProgressView().controlSize(.small) }
            Button("Close", action: onDone).keyboardShortcut(.cancelAction)
            Button(model.preview?.plugins.contains(where: \.addable) == true ? "Add" : "Download") { Task { await model.add() } }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(model.working || !model.hasWork || model.shortfall != nil)
                .accessibilityIdentifier("starter-add")
        }
    }

    private func chooseRoot() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Use This Folder"
        if let root = model.preview?.modelsRoot { panel.directoryURL = URL(fileURLWithPath: root) }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await model.setModelsRoot(url) }
    }
}

/// One plugin of the set: what it is for, its state here, and a tick for each model's weights.
private struct PluginRows: View {
    @Bindable var model: StarterModel
    let plugin: StarterPreview.Plugin
    let budget: UInt64

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(plugin.title).font(.headline)
                Spacer()
                Text(state).font(.callout).foregroundStyle(.secondary)
            }
            Text(plugin.purpose + ".").foregroundStyle(.secondary)
        }
        if let problem = plugin.problem {
            VStack(alignment: .leading, spacing: 6) {
                Text("Its releases couldn’t be read: \(problem)").font(.callout).foregroundStyle(.red)
                Button("Try Again") { Task { await model.refresh() } }.disabled(model.working)
            }
        } else if !plugin.fits {
            Text("Not offered on this Mac. It needs a memory budget of \(plugin.needBytes.map(StarterPreview.gb) ?? "more"), and this "
                 + "server’s is \(StarterPreview.gb(budget)). Without it, Fill and Expand run with no prompt.")
                .font(.callout)
        } else {
            ForEach(plugin.models) { row in
                Toggle(isOn: Binding(get: { model.chosen.contains(row.id) }, set: { model.set(row.id, fetched: $0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title)
                        Text(detail(row)).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .disabled(!row.fits || model.working)
                .accessibilityLabel(row.present ? "Check \(row.title)’s weights" : "Download \(row.title)’s weights")
                .accessibilityIdentifier("starter-fetch-\(row.id)")
            }
        }
    }

    private var state: String {
        if let installed = plugin.installedVersion { return "Installed (\(installed))" }
        guard plugin.problem == nil, plugin.fits else { return "" }
        return [plugin.version.map { "Version \($0)" }, plugin.bundleBytes.map(StarterPreview.gb)].compactMap { $0 }.joined(separator: " · ")
    }

    private func detail(_ row: StarterPreview.Model) -> String {
        // A folder for each source is there. A download that was cut short looks the same, so a tick checks and finishes it.
        let weights = row.present ? "Weights already here; tick to check them" : "Downloads about \(StarterPreview.gb(row.downloadBytes))"
        let memory = row.needBytes.map { " · uses \(StarterPreview.gb($0)) of memory" + (row.lane.map { " (\($0))" } ?? "") } ?? ""
        return "\(row.purpose). \(weights)\(memory)."
    }
}

private struct StepRow: View {
    let step: StarterModel.Step

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(step.title)
                Spacer()
                switch step.state {
                case .waiting: Text("Waiting").foregroundStyle(.secondary)
                case .running: Text(step.detail).foregroundStyle(.secondary).monospacedDigit()
                case .done: Label("Done", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .failed: Label("Failed", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
            }
            if step.state == .running {
                if let fraction = step.fraction { ProgressView(value: min(1, max(0, fraction))) } else { ProgressView().controlSize(.small) }
            }
            if case .failed(let why) = step.state { Text(why).font(.callout).foregroundStyle(.red).textSelection(.enabled) }
        }
    }
}

@MainActor
final class StarterWindowController {
    private let window: NSWindow
    let model: StarterModel

    init(host: GaeaHost, onAdded: @escaping () -> Void) {
        model = StarterModel(host: host)
        model.onAdded = onAdded
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 660, height: 700), styleMask: [.titled, .closable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "Get Started"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: StarterView(model: model) { [weak window] in window?.close() })
        window.center()
    }

    func show() {
        Task { await model.refresh() }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}

/// What a second Gaea shows when one is already serving on this Mac without a window (G-33): it touches nothing of the
/// running server's, and names the commands that do there what the Get Started window does here.
struct AlreadyRunningView: View {
    /// The `gaea` command as this copy has it: the helper inside its bundle.
    let cli: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Gaea is already running on this Mac").font(.title3.weight(.semibold))
            Text("It was started without a window, so it is run from the command line. This copy of Gaea changes nothing, and "
                 + "quits when you close this.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("To see what it is doing:")
            command("\(cli) status")
            Text("To see the starter set, and to add it:")
            command("\(cli) starter")
            command("\(cli) starter add")
            HStack {
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 600)
    }

    private func command(_ text: String) -> some View {
        HStack {
            Text(text).font(.system(.body, design: .monospaced)).textSelection(.enabled).lineLimit(2)
            Spacer()
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
    }
}

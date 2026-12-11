import AppKit
import Combine
import WorkflowCore

enum LibrarySection: Hashable {
    case all, recent, favorites, collection(String)
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var catalog = Catalog()
    @Published private(set) var session = AppModel.savedSession() { didSet { saveSession() } }
    @Published var query = "" { didSet { if !query.isEmpty { selectedWorkflowID = nil } } }
    @Published var section: LibrarySection = .all
    @Published private(set) var favorites = Set(UserDefaults.standard.stringArray(forKey: "favorites") ?? [])
    /// Workflow IDs, most recently opened or copied first.
    @Published private(set) var recents = UserDefaults.standard.stringArray(forKey: "recents") ?? []
    @Published var selectedWorkflowID: String?
    @Published var selectedStepID: String?
    @Published var folder: URL?
    @Published var message: String?
    @Published var updatedWorkflowID: String?
    @Published var scanning = false
    @Published var copying = false
    @Published var copiedStepID: String?
    @Published var shortcutError: String?
    var showBrowser: (() -> Void)?
    var showSettings: (() -> Void)?
    var showExamplePicker: (() -> Void)?
    var closePanel: (() -> Void)?
    var checkForUpdates: (() -> Void)?
    private var access: URL?
    private var generation = 0
    @Published private var index = SearchIndex([])
    private let watcher = FolderWatcher()
    private var debounce: Task<Void, Never>?
    var workflow: Workflow? { catalog.workflows.first { $0.id == selectedWorkflowID } }
    var collections: [String] {
        Set(catalog.workflows.map(\.collection)).subtracting([""]).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
    /// Workflows in a library section, narrowed by a search. Recent keeps its own order until a search ranks it.
    func workflows(in section: LibrarySection, matching query: String = "") -> [Workflow] {
        let byID = Dictionary(catalog.workflows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let found = index.search(query).compactMap { byID[$0.workflowID] }
        switch section {
        case .all: return found
        case .favorites: return found.filter { favorites.contains($0.id) }
        case .collection(let name): return found.filter { $0.collection == name }
        case .recent:
            let trimmed = query.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty ? recents.compactMap { byID[$0] } : found.filter { recents.contains($0.id) }
        }
    }
    /// Quick search lists recent workflows first when nothing is typed.
    func quickList(_ query: String) -> [Workflow] {
        let found = workflows(in: .all, matching: query)
        guard query.trimmingCharacters(in: .whitespaces).isEmpty else { return found }
        let recent = workflows(in: .recent)
        return recent + found.filter { !recents.contains($0.id) }
    }
    func open(_ workflow: Workflow) {
        selectedWorkflowID = workflow.id; selectedStepID = workflow.steps.first?.id; copiedStepID = nil
        if updatedWorkflowID != workflow.id { updatedWorkflowID = nil }
        touch(workflow.id)
    }
    func closeWorkflow() { selectedWorkflowID = nil; selectedStepID = nil; copiedStepID = nil }
    func isFavorite(_ workflow: Workflow) -> Bool { favorites.contains(workflow.id) }
    func toggleFavorite(_ workflow: Workflow) {
        if favorites.contains(workflow.id) { favorites.remove(workflow.id) } else { favorites.insert(workflow.id) }
        UserDefaults.standard.set(favorites.sorted(), forKey: "favorites")
    }
    private func touch(_ id: String) {
        recents = Array(([id] + recents.filter { $0 != id }).prefix(24))
        UserDefaults.standard.set(recents, forKey: "recents")
    }
    /// A one-step workflow whose inputs are all filled can be copied without opening it.
    func canQuickCopy(_ workflow: Workflow) -> Bool {
        workflow.steps.count == 1 && (try? rendered(workflow.steps[0], workflow: workflow).get()) != nil
    }
    init() {
        watcher.changed = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.scanning = true
                self.debounce?.cancel()
                self.debounce = Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    guard !Task.isCancelled else { return }
                    self.reload()
                }
            }
        }
        if let data = UserDefaults.standard.data(forKey: "workflowFolder") {
            do {
                var stale = false
                let url = try URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI], bookmarkDataIsStale: &stale)
                guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
                access = url; folder = url
                if stale { try persist(url) }
                watcher.start(url.path); reload()
            } catch { message = "Folder access expired or the drive is unavailable. Choose Workflow Folder to reconnect." }
        }
    }
    // Non-secret input values are saved so they survive relaunches.
    private static func savedSession() -> Session {
        guard let data = UserDefaults.standard.data(forKey: "inputValues"), let session = try? JSONDecoder().decode(Session.self, from: data) else { return Session() }
        return session
    }
    private func saveSession() {
        if let data = try? JSONEncoder().encode(session.persistable) { UserDefaults.standard.set(data, forKey: "inputValues") }
    }
    func forgetSavedValues() {
        UserDefaults.standard.removeObject(forKey: "inputValues")
        var fresh = Session(); fresh.reconcile(catalog.workflows); session = fresh; copiedStepID = nil
    }
    private func persist(_ url: URL) throws {
        let data = try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(data, forKey: "workflowFolder")
    }
    func chooseFolder() {
        closePanel?()
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel(); panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.canCreateDirectories = true
        panel.prompt = "Choose Workflow Folder"; panel.message = "Kakashi reads .workflow.yaml and .workflow.yml files in this folder."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let started = url.startAccessingSecurityScopedResource()
        do {
            try persist(url)
            access?.stopAccessingSecurityScopedResource(); access = started ? url : nil
            folder = url; message = nil; catalog = Catalog(); session.reconcile([])
            selectedWorkflowID = nil; selectedStepID = nil; index = SearchIndex([]); query = ""; section = .all
            watcher.start(url.path); reload(); showBrowser?()
        } catch { if started { url.stopAccessingSecurityScopedResource() }; message = error.localizedDescription }
    }
    func reload() {
        guard let folder else { return }
        generation += 1; let ticket = generation; scanning = true
        Task {
            let next = await Task.detached(priority: .userInitiated) { CatalogReader.scan(folder) }.value
            guard ticket == generation else { return }
            apply(next); scanning = false
        }
    }
    private func apply(_ next: Catalog) {
        if let old = workflow, let new = next.workflows.first(where: { $0.id == old.id }), old != new { updatedWorkflowID = old.id }
        catalog = next
        if !next.ioFailure { session.reconcile(next.workflows) }
        if workflow == nil { selectedWorkflowID = nil; selectedStepID = nil }
        else if !workflow!.steps.contains(where: { $0.id == selectedStepID }) { selectedStepID = workflow!.steps.first?.id }
        if case .collection(let name) = section, !next.ioFailure, !next.workflows.contains(where: { $0.collection == name }) { section = .all }
        index = SearchIndex(next.workflows)
    }
    func value(_ input: Input, workflow: Workflow) -> String { session.values[workflow.id]?[input.id] ?? input.defaultValue ?? "" }
    func set(_ value: String, input: Input, workflow: Workflow) { session.set(value, workflow: workflow.id, input: input.id); copiedStepID = nil }
    func apply(_ preset: Preset, workflow: Workflow) { session.apply(preset, workflow: workflow.id); copiedStepID = nil }
    /// Previews mask secret inputs; only Copy renders the real value.
    func rendered(_ step: Step, workflow: Workflow) -> Result<String, Error> { Result { try Template.render(step, workflow: workflow, values: session.values[workflow.id] ?? [:], masked: true) } }
    func copy(_ step: Step, workflow: Workflow) {
        guard let folder, !copying, !scanning else { return }
        copying = true
        Task {
            let next = await Task.detached(priority: .userInitiated) { CatalogReader.scan(folder) }.value
            defer { copying = false }
            guard self.folder == folder else { return }
            generation += 1; apply(next); scanning = false
            guard let current = next.workflows.first(where: { $0.id == workflow.id }), current == workflow,
                  let currentStep = current.steps.first(where: { $0.id == step.id }) else {
                message = "Workflow changed or became invalid. Review the refreshed preview before copying."; return
            }
            do {
                let text = try Template.render(currentStep, workflow: current, values: session.values[current.id] ?? [:])
                let secret = Template.usesSecret(currentStep, workflow: current)
                guard write(text, secret: secret) else { message = "Could not write to the clipboard."; return }
                copiedStepID = current.id + ":" + currentStep.id; touch(current.id)
                Task { try? await Task.sleep(for: .seconds(2)); if copiedStepID == current.id + ":" + currentStep.id { copiedStepID = nil } }
            } catch { message = String(describing: error) }
        }
    }
    // Secret commands are marked so clipboard managers skip them, then cleared if still on the clipboard.
    private func write(_ text: String, secret: Bool) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else { return false }
        guard secret else { return true }
        for marker in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"] { pasteboard.setString("", forType: NSPasteboard.PasteboardType(marker)) }
        let change = pasteboard.changeCount
        Task { try? await Task.sleep(for: .seconds(60)); if pasteboard.changeCount == change { pasteboard.clearContents() } }
        return true
    }
    struct Example: Identifiable { let url: URL; let workflowID: String; let title: String; let description: String; var id: URL { url } }
    func bundledExamples() -> [Example] {
        let urls = Bundle.main.urls(forResourcesWithExtension: "yaml", subdirectory: nil) ?? []
        return urls.filter { $0.lastPathComponent.hasSuffix(".workflow.yaml") }.compactMap { url in
            guard let text = try? String(contentsOf: url, encoding: .utf8), let workflow = try? WorkflowParser.parse(text, source: url) else { return nil }
            return Example(url: url, workflowID: workflow.id, title: workflow.title, description: workflow.description)
        }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }
    func installExamples(_ examples: [Example]) {
        guard let folder else { chooseFolder(); return }
        do {
            var count = 0
            // Examples land in their own subfolder, so they show up as a collection.
            let directory = folder.appendingPathComponent("Examples", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for example in examples where !catalog.workflows.contains(where: { $0.id == example.workflowID }) {
                let source = example.url
                let destination = directory.appendingPathComponent(source.lastPathComponent)
                if FileManager.default.fileExists(atPath: destination.path) { continue }
                // copyItem fails if the destination appears concurrently; it never overwrites.
                try FileManager.default.copyItem(at: source, to: destination); count += 1
            }
            message = count == 0 ? "Selected examples are already in this folder. Existing files were kept." : "Added \(count) example \(count == 1 ? "workflow" : "workflows") to the Examples collection. Existing files were kept."; reload()
        } catch { message = "Could not install examples: \(error.localizedDescription)" }
    }
}

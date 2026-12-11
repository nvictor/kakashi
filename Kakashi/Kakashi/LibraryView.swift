import SwiftUI
import AppKit
import WorkflowCore

/// A collection is a top-level subfolder. Its symbol is derived from the name; every icon uses the accent color.
enum CollectionStyle {
    private static let symbols: [(String, String)] = [
        ("git", "arrow.triangle.branch"), ("release", "shippingbox"), ("deploy", "shippingbox"), ("docker", "cube"),
        ("kube", "point.3.connected.trianglepath.dotted"), ("k8s", "point.3.connected.trianglepath.dotted"),
        ("mac", "macwindow"), ("dock", "dock.rectangle"), ("shell", "terminal"), ("sql", "cylinder.split.1x2"),
        ("data", "cylinder.split.1x2"), ("ffmpeg", "film"), ("video", "film"), ("audio", "waveform"), ("music", "waveform"),
        ("net", "network"), ("ssh", "network"), ("cloud", "cloud"), ("aws", "cloud"), ("env", "leaf"),
        ("daily", "sun.max"), ("agent", "sparkles"), ("ai", "sparkles"), ("xcode", "hammer"), ("swift", "swift"),
        ("build", "hammer"), ("test", "checkmark.seal"), ("example", "lightbulb"), ("file", "doc"), ("ios", "iphone")
    ]
    static func symbol(_ name: String) -> String {
        let key = name.lowercased()
        return symbols.first { key.contains($0.0) }?.1 ?? (name.isEmpty ? "terminal" : "folder")
    }
}

struct CollectionIcon: View {
    let name: String
    var size: CGFloat = 34
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(Color.accentColor.opacity(0.15))
            .frame(width: size, height: size)
            .overlay(Image(systemName: CollectionStyle.symbol(name)).font(.system(size: size * 0.46, weight: .medium)).foregroundStyle(Color.accentColor))
            .accessibilityHidden(true)
    }
}

extension Workflow {
    var summary: String {
        "\(steps.count) step\(steps.count == 1 ? "" : "s") · \(inputs.count) input\(inputs.count == 1 ? "" : "s")"
    }
}

struct LibraryView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("libraryLayout") private var layout = "grid"
    var body: some View {
        NavigationSplitView {
            Sidebar().navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 300)
        } detail: {
            VStack(spacing: 0) {
                if let workflow = model.workflow { WorkflowPage(workflow: workflow).id(workflow.id) }
                else if model.folder == nil { WelcomeView() }
                else if model.catalog.workflows.isEmpty { LibraryEmptyView() }
                else { Gallery(layout: layout) }
                StatusView()
            }
            .navigationTitle(model.workflow.map { $0.collection.isEmpty ? "Kakashi" : $0.collection } ?? "Kakashi")
            .toolbar {
                if let workflow = model.workflow {
                    ToolbarItem(placement: .navigation) {
                        Button { model.closeWorkflow() } label: { Label("Back", systemImage: "chevron.left") }
                            .keyboardShortcut("[", modifiers: .command).help("Back to the library (⌘[)")
                    }
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button { model.toggleFavorite(workflow) } label: {
                            Label(model.isFavorite(workflow) ? "Remove from Favorites" : "Add to Favorites", systemImage: model.isFavorite(workflow) ? "star.fill" : "star")
                        }.help(model.isFavorite(workflow) ? "Remove from Favorites" : "Add to Favorites")
                        Menu {
                            Button("Open Source") { NSWorkspace.shared.open(workflow.source) }
                            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([workflow.source]) }
                        } label: { Label("More", systemImage: "ellipsis.circle") }.help("Workflow source")
                    }
                } else if model.folder != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Picker("Layout", selection: $layout) {
                            Label("Grid", systemImage: "square.grid.2x2").tag("grid")
                            Label("List", systemImage: "list.bullet").tag("list")
                        }.pickerStyle(.segmented).help("Show as grid or list")
                    }
                }
            }
        }
        .searchable(text: $model.query, placement: .toolbar, prompt: "Search workflows")
        // The hosting controller derives the window's minimum from SwiftUI, so the limit lives here.
        .frame(minWidth: 820, minHeight: 540)
    }
}

struct Sidebar: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        let selection = Binding<LibrarySection?>(get: { model.section }, set: { if let next = $0 { model.section = next; model.closeWorkflow() } })
        List(selection: selection) {
            Section("Library") {
                Label("All Workflows", systemImage: "books.vertical").badge(model.catalog.workflows.count).tag(LibrarySection.all)
                Label("Recent", systemImage: "clock").tag(LibrarySection.recent)
                Label("Favorites", systemImage: "star").tag(LibrarySection.favorites)
            }
            if !model.collections.isEmpty {
                Section("Collections") {
                    ForEach(model.collections, id: \.self) { name in
                        Label { Text(name) } icon: { Image(systemName: CollectionStyle.symbol(name)) }
                            .badge(model.catalog.workflows.filter { $0.collection == name }.count)
                            .tag(LibrarySection.collection(name))
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 6) {
                Menu {
                    Button("Choose Workflow Folder…", systemImage: "folder", action: model.chooseFolder)
                    if let folder = model.folder { Button("Reveal in Finder", systemImage: "arrow.up.forward.square") { NSWorkspace.shared.open(folder) } }
                    Button("Install Examples…", systemImage: "square.and.arrow.down") { model.showExamplePicker?() }.disabled(model.folder == nil)
                    Button("Reload", systemImage: "arrow.clockwise", action: model.reload).disabled(model.folder == nil)
                } label: {
                    Label(model.folder?.lastPathComponent ?? "Choose Folder…", systemImage: "folder").lineLimit(1)
                }
                .menuStyle(.borderlessButton).fixedSize(horizontal: false, vertical: true)
                .help(model.folder.map { "Workflow folder: \($0.path)" } ?? "Choose a workflow folder")
                Spacer(minLength: 0)
                if model.scanning { ProgressView().controlSize(.mini) }
            }.foregroundStyle(.secondary).padding(.horizontal, 14).padding(.vertical, 10)
        }
    }
}

struct Gallery: View {
    @EnvironmentObject var model: AppModel
    let layout: String
    private var title: String {
        switch model.section {
        case .all: "All Workflows"
        case .recent: "Recent"
        case .favorites: "Favorites"
        case .collection(let name): name
        }
    }
    var body: some View {
        let workflows = model.workflows(in: model.section, matching: model.query)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.largeTitle.bold())
                    Text("\(workflows.count) workflow\(workflows.count == 1 ? "" : "s")" + (model.query.isEmpty ? "" : " matching “\(model.query)”"))
                        .font(.callout).foregroundStyle(.secondary)
                }
                if workflows.isEmpty {
                    GalleryEmpty().frame(maxWidth: .infinity).padding(.top, 60)
                } else if layout == "list" {
                    VStack(spacing: 0) {
                        ForEach(Array(workflows.enumerated()), id: \.element.id) { i, workflow in
                            if i > 0 { Divider().padding(.leading, 52) }
                            WorkflowRow(workflow: workflow)
                        }
                    }
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 340), spacing: 16)], spacing: 16) {
                        ForEach(workflows) { WorkflowCard(workflow: $0) }
                    }
                }
            }.padding(28).frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}

struct GalleryEmpty: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        if !model.query.isEmpty {
            ContentUnavailableView {
                Label("No matching workflows", systemImage: "magnifyingglass")
            } description: { Text("Try a task name, tag, or command.") } actions: { Button("Clear Search") { model.query = "" } }
        } else if model.section == .favorites {
            ContentUnavailableView("No favorites yet", systemImage: "star", description: Text("Star a workflow to keep it here."))
        } else if model.section == .recent {
            ContentUnavailableView("Nothing recent", systemImage: "clock", description: Text("Workflows you open or copy from show up here."))
        } else {
            ContentUnavailableView("No workflows", systemImage: "folder", description: Text("Add workflow files to this folder."))
        }
    }
}

/// Cards say what a workflow accomplishes. The commands stay on its page.
struct WorkflowCard: View {
    @EnvironmentObject var model: AppModel
    let workflow: Workflow
    @State private var hovering = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                CollectionIcon(name: workflow.collection)
                if !workflow.collection.isEmpty { Text(workflow.collection).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 20)
            Text(workflow.title).font(.headline).lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Text(workflow.summary).font(.caption).foregroundStyle(.secondary).padding(.top, 4)
        }
        .padding(14).frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
        .background(Color.primary.opacity(hovering ? 0.08 : 0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(hovering ? Color.accentColor.opacity(0.6) : Color.primary.opacity(0.08)))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture { model.open(workflow) }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
        .accessibilityAction { model.open(workflow) }
        .overlay(alignment: .topTrailing) { WorkflowQuickActions(workflow: workflow, visible: hovering).padding(12) }
        .onHover { hovering = $0 }
        .contextMenu { WorkflowMenu(workflow: workflow) }
    }
}

struct WorkflowRow: View {
    @EnvironmentObject var model: AppModel
    let workflow: Workflow
    @State private var hovering = false
    var body: some View {
        HStack(spacing: 12) {
            CollectionIcon(name: workflow.collection, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(workflow.title).font(.body.weight(.medium)).lineLimit(1)
                Text(([workflow.collection].filter { !$0.isEmpty } + [workflow.summary]).joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            WorkflowQuickActions(workflow: workflow, visible: hovering)
        }
        .padding(.vertical, 8).padding(.horizontal, 12)
        .background(hovering ? Color.primary.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onTapGesture { model.open(workflow) }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
        .accessibilityAction { model.open(workflow) }
        .onHover { hovering = $0 }
        .contextMenu { WorkflowMenu(workflow: workflow) }
    }
}

/// Favorite star, plus a copy button for one-step workflows that are ready to copy.
struct WorkflowQuickActions: View {
    @EnvironmentObject var model: AppModel
    let workflow: Workflow
    let visible: Bool
    var body: some View {
        let favorite = model.isFavorite(workflow)
        let copied = model.copiedStepID == workflow.id + ":" + (workflow.steps.first?.id ?? "")
        HStack(spacing: 10) {
            if (visible || copied) && model.canQuickCopy(workflow) {
                Button { model.copy(workflow.steps[0], workflow: workflow) } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc") }
                    .foregroundStyle(copied ? Color.accentColor : .secondary)
                    .help("Copy command").accessibilityLabel("Copy \(workflow.title)")
            }
            if visible || favorite {
                Button { model.toggleFavorite(workflow) } label: { Image(systemName: favorite ? "star.fill" : "star") }
                    .foregroundStyle(favorite ? Color.accentColor : .secondary)
                    .help(favorite ? "Remove from Favorites" : "Add to Favorites").accessibilityLabel(favorite ? "Remove from Favorites" : "Add to Favorites")
            }
        }.buttonStyle(.plain).imageScale(.medium)
    }
}

struct WorkflowMenu: View {
    @EnvironmentObject var model: AppModel
    let workflow: Workflow
    var body: some View {
        Button("Open") { model.open(workflow) }
        if model.canQuickCopy(workflow) { Button("Copy Command") { model.copy(workflow.steps[0], workflow: workflow) } }
        Button(model.isFavorite(workflow) ? "Remove from Favorites" : "Add to Favorites") { model.toggleFavorite(workflow) }
        Divider()
        Button("Open Source") { NSWorkspace.shared.open(workflow.source) }
        Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([workflow.source]) }
    }
}

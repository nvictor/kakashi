import SwiftUI
import AppKit
import Carbon
import WorkflowCore

struct LibraryEmptyView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(spacing: 14) {
            if model.scanning {
                ProgressView()
                Text("Reading workflows…").foregroundStyle(.secondary)
            } else {
                Image(systemName: symbol).font(.system(size: 32, weight: .light)).foregroundStyle(.secondary)
                Text(title).font(.title3.weight(.semibold))
                Text(description).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if model.catalog.ioFailure {
                    Button("Choose Folder…", action: model.chooseFolder).buttonStyle(.borderedProminent)
                } else if model.catalog.workflows.isEmpty && model.catalog.diagnostics.isEmpty {
                    Button("Install Examples…", action: { model.showExamplePicker?() }).buttonStyle(.borderedProminent)
                    Button("Choose Another Folder…", action: model.chooseFolder).buttonStyle(.borderless)
                }
            }
        }.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var symbol: String { model.catalog.ioFailure ? "folder.badge.questionmark" : model.catalog.workflows.isEmpty ? "folder" : "magnifyingglass" }
    private var title: String {
        if model.catalog.ioFailure { return "Reconnect your folder" }
        if model.catalog.workflows.isEmpty { return model.catalog.diagnostics.isEmpty ? "Your first workflow starts here" : "Workflows need attention" }
        return "No workflows"
    }
    private var description: String {
        if model.catalog.ioFailure { return "Choose your workflow folder again to restore access." }
        if model.catalog.workflows.isEmpty {
            return model.catalog.diagnostics.isEmpty
                ? "Add workflow files to this folder, or start with editable examples."
                : "Open the source problems below to see which files need fixing."
        }
        return "Try a task name, tag, or command."
    }
}

struct StatusView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let message = model.message { HStack(alignment: .top) { Text(message).font(.callout); Spacer(); Button { model.message = nil } label: { Image(systemName: "xmark") }.buttonStyle(.borderless).accessibilityLabel("Dismiss message").help("Dismiss") } }
            if let error = model.shortcutError { Text(error).font(.caption).foregroundStyle(.orange) }
            if !model.catalog.diagnostics.isEmpty {
                DisclosureGroup("\(model.catalog.diagnostics.count) source \(model.catalog.diagnostics.count == 1 ? "problem" : "problems")") {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(Array(model.catalog.diagnostics.enumerated()), id: \.offset) { _, d in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(d.file + (d.line.map { ":\($0):\(d.column ?? 1)" } ?? "")).font(.caption.monospaced()).textSelection(.enabled)
                                    Text("\(d.field): \(d.message)").font(.caption).textSelection(.enabled)
                                    Button("Reveal Source") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: d.file)]) }.controlSize(.small).help("Show this file in Finder")
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 150)
                }.foregroundStyle(.orange)
            }
        }.padding(model.message != nil || !model.catalog.diagnostics.isEmpty || model.shortcutError != nil ? 12 : 0)
    }
}
struct WelcomeView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(width: 72, height: 72)
                    .accessibilityHidden(true)
                Text("Your personal\ncommand cookbook.").font(.largeTitle.bold())
                Text("Keep workflows as YAML files in a local folder. Subfolders become collections. Kakashi helps you browse them, fill in shared inputs, and copy each command.").foregroundStyle(.secondary)
                Button("Choose Workflow Folder", action: model.chooseFolder).buttonStyle(.borderedProminent).controlSize(.large)
                VStack(alignment: .leading, spacing: 12) {
                    Label("EXAMPLE WORKFLOW", systemImage: "terminal").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text("Inspect a listening port").font(.headline)
                    Text("See which process is listening on a local TCP port.").font(.callout).foregroundStyle(.secondary)
                    Text("lsof -nP -iTCP:8080 -sTCP:LISTEN").font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
                }.padding(16).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
                Text("New to workflows? Choose an empty folder, then install the examples to get started.").font(.caption).foregroundStyle(.secondary)
                Label("Local files. Commands are copied, never run.", systemImage: "lock.shield").font(.caption).foregroundStyle(.secondary)
            }.padding(28).frame(maxWidth: 620, alignment: .leading)
        }
    }
}
struct PreferencesView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("shortcutKey") var key = Int(kVK_Space)
    @AppStorage("shortcutModifiers") var modifiers = Int(optionKey | shiftKey)
    let register: () -> Void
    var body: some View {
        Form {
            Section("Workflow folder") {
                Text(model.folder?.path ?? "No folder selected").textSelection(.enabled).font(.callout)
                HStack { Button("Choose Folder…", action: model.chooseFolder).help("Choose the folder Kakashi reads"); Button("Install Examples…", action: { model.showExamplePicker?() }).disabled(model.folder == nil).help("Choose example workflows to copy into the folder. Existing files are kept.") }
            }
            Section("Quick search shortcut") {
                Picker("Modifiers", selection: $modifiers) {
                    Text("Option + Shift").tag(Int(optionKey | shiftKey))
                    Text("Control + Option").tag(Int(controlKey | optionKey))
                    Text("Command + Shift").tag(Int(cmdKey | shiftKey))
                    Text("Control + Option + Shift").tag(Int(controlKey | optionKey | shiftKey))
                }
                Picker("Key", selection: $key) { Text("Space").tag(Int(kVK_Space)); Text("K").tag(Int(kVK_ANSI_K)); Text("J").tag(Int(kVK_ANSI_J)) }
                if let error = model.shortcutError { Text(error).foregroundStyle(.red) }
            }
            Section("Updates") {
                Button("Check for Updates…") { model.checkForUpdates?() }
            }
            Section("Privacy") {
                Text("Kakashi saves input values on this Mac so they are ready next time. Secret inputs are never saved. Use secret inputs for tokens and passwords: they are hidden in previews, never allowed as defaults, and cleared from the clipboard after 60 seconds.").font(.callout).foregroundStyle(.secondary)
                Button("Forget Saved Values") { model.forgetSavedValues() }
            }
        }.formStyle(.grouped).frame(width: 500, height: 460)
            .onChange(of: key) { _, _ in register() }.onChange(of: modifiers) { _, _ in register() }
    }
}

struct ExamplePickerView: View {
    @EnvironmentObject var model: AppModel
    let close: () -> Void
    @State private var examples: [AppModel.Example] = []
    @State private var selected: Set<URL> = []
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Install Examples").font(.title3.weight(.semibold))
            Text("Choose the workflows to copy into your folder. Existing files are kept.").font(.callout).foregroundStyle(.secondary)
            List(examples) { example in
                Toggle(isOn: Binding(get: { selected.contains(example.id) }, set: { if $0 { selected.insert(example.id) } else { selected.remove(example.id) } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(example.title).font(.headline)
                        Text(example.description).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }.frame(minHeight: 200)
            HStack {
                Button(selected.count == examples.count ? "Select None" : "Select All") { selected = selected.count == examples.count ? [] : Set(examples.map(\.id)) }.buttonStyle(.borderless)
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Install") { model.installExamples(examples.filter { selected.contains($0.id) }); close() }
                    .keyboardShortcut(.defaultAction).disabled(selected.isEmpty)
            }
        }.padding(20).frame(width: 460, height: 420)
        .onAppear { examples = model.bundledExamples(); selected = Set(examples.map(\.id)) }
    }
}

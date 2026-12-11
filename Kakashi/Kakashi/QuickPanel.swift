import SwiftUI
import AppKit
import Carbon
import WorkflowCore

/// A floating search panel. It takes keystrokes without activating Kakashi,
/// so the app you came from keeps focus and is ready for the paste.
final class QuickPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 680, height: 440), styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        titleVisibility = .hidden; titlebarAppearsTransparent = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { standardWindowButton(button)?.isHidden = true }
        isMovableByWindowBackground = true; level = .floating; hidesOnDeactivate = false; isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; animationBehavior = .utilityWindow
    }
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
    override func resignKey() { super.resignKey(); orderOut(nil) }
    /// Upper third of the screen under the pointer, like Spotlight.
    func present() {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        setContentSize(NSSize(width: 680, height: 440))
        if let area = screen?.visibleFrame {
            setFrameTopLeftPoint(NSPoint(x: area.midX - frame.width / 2, y: area.maxY - area.height * 0.2))
        }
        makeKeyAndOrderFront(nil)
    }
}

struct QuickPanelView: View {
    @EnvironmentObject var model: AppModel
    let openInLibrary: (Workflow) -> Void
    let close: () -> Void
    @State private var query = ""
    @State private var selection: String?
    @State private var pending: Workflow?
    @State private var copiedID: String?
    var body: some View {
        let items = model.quickList(query)
        let current = items.first { $0.id == selection } ?? items.first
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.title2).foregroundStyle(.secondary)
                SearchField(text: $query, placeholder: "Search workflows", fontSize: 22,
                            onSubmit: { alternate in if let current { submit(current, alternate: alternate) } },
                            onMove: { move($0, in: items) }, onCancel: close)
                Text("esc").font(.caption).foregroundStyle(.tertiary)
            }.padding(.horizontal, 18).frame(height: 58)
            Divider()
            if items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.title).foregroundStyle(.tertiary)
                    Text(query.isEmpty ? "No workflows yet" : "No matching workflows").foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(items) { workflow in
                                QuickRow(workflow: workflow, selected: workflow.id == current?.id, copied: workflow.id == copiedID)
                                    .id(workflow.id).contentShape(Rectangle())
                                    .onTapGesture { selection = workflow.id; submit(workflow, alternate: false) }
                            }
                        }.padding(8)
                    }.onChange(of: selection) { _, id in if let id { proxy.scrollTo(id) } }
                }
            }
            Divider()
            HStack {
                Text("\(items.count) workflow\(items.count == 1 ? "" : "s")")
                Spacer()
                Text("↑↓ Select"); Text("⌘↵ Open in Library")
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 16).frame(height: 32)
        }
        .frame(width: 680, height: 440)
        .background(PanelBackground())
        .onChange(of: query) { _, _ in selection = nil }
        .onChange(of: model.copiedStepID) { _, id in
            guard let pending, id == pending.id + ":" + pending.steps[0].id else { return }
            copiedID = pending.id; self.pending = nil
            Task { try? await Task.sleep(for: .milliseconds(450)); close() }
        }
        // A copy that fails explains itself on the workflow's page.
        .onChange(of: model.copying) { _, copying in
            if !copying, let pending, copiedID == nil, model.copiedStepID == nil { self.pending = nil; openInLibrary(pending) }
        }
    }
    private func move(_ offset: Int, in items: [Workflow]) {
        guard !items.isEmpty else { return }
        let index = items.firstIndex { $0.id == selection } ?? 0
        selection = items[min(max(index + offset, 0), items.count - 1)].id
    }
    /// Return copies a one-step workflow that is ready. Anything else opens in the library to be filled in.
    private func submit(_ workflow: Workflow, alternate: Bool) {
        guard pending == nil, copiedID == nil else { return }
        if alternate || !model.canQuickCopy(workflow) { openInLibrary(workflow); return }
        guard !model.scanning, !model.copying else { return }
        pending = workflow
        model.copy(workflow.steps[0], workflow: workflow)
    }
}

struct QuickRow: View {
    @EnvironmentObject var model: AppModel
    let workflow: Workflow
    let selected: Bool
    let copied: Bool
    var body: some View {
        let quick = model.canQuickCopy(workflow)
        HStack(spacing: 12) {
            CollectionIcon(name: workflow.collection, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(workflow.title).font(.body.weight(.medium)).lineLimit(1)
                if quick, let command = try? model.rendered(workflow.steps[0], workflow: workflow).get() {
                    Text(command.split(whereSeparator: \.isNewline).first.map(String.init) ?? "")
                        .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                } else {
                    Text(([workflow.collection].filter { !$0.isEmpty } + [workflow.summary]).joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if copied { Label("Copied", systemImage: "checkmark").font(.caption.weight(.medium)).foregroundStyle(Color.accentColor) }
            else if selected { Text(quick ? "↵ Copy" : "↵ Open").font(.caption).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(selected ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct PanelBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover; view.blendingMode = .behindWindow; view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// SwiftUI drops focus requests made before a new field is in a window, so the field
/// takes first responder itself when AppKit attaches it (each time the panel opens).
struct SearchField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    var fontSize: CGFloat = NSFont.systemFontSize
    /// The flag is true when Command is held.
    let onSubmit: (Bool) -> Void
    let onMove: (Int) -> Void
    let onCancel: () -> Void
    final class Field: NSTextField {
        var onCommandReturn: (() -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.makeFirstResponder(self)
        }
        // Command-Return never reaches the field editor as a newline, so catch the key equivalent.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if currentEditor() != nil, event.keyCode == UInt16(kVK_Return), flags == .command { onCommandReturn?(); return true }
            return super.performKeyEquivalent(with: event)
        }
    }
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SearchField
        init(_ parent: SearchField) { self.parent = parent }
        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSTextField { parent.text = field.stringValue }
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveDown(_:)): parent.onMove(1)
            case #selector(NSResponder.moveUp(_:)): parent.onMove(-1)
            case #selector(NSResponder.insertNewline(_:)): parent.onSubmit(false)
            case #selector(NSResponder.cancelOperation(_:)): parent.onCancel()
            default: return false
            }
            return true
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.font = .systemFont(ofSize: fontSize); field.placeholderString = placeholder
        field.cell?.isScrollable = true; field.cell?.wraps = false
        field.setAccessibilityLabel(placeholder); field.delegate = context.coordinator
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return field
    }
    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        field.onCommandReturn = { [coordinator = context.coordinator] in coordinator.parent.onSubmit(true) }
        if field.stringValue != text { field.stringValue = text }
    }
}

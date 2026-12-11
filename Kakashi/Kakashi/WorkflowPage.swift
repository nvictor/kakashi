import SwiftUI
import AppKit
import WorkflowCore

/// A workflow reads like a recipe page: what it does, its inputs, then numbered steps to copy.
struct WorkflowPage: View {
    @EnvironmentObject var model: AppModel
    let workflow: Workflow
    @FocusState private var focused: Bool
    private var isEditingText: Bool { NSApp.keyWindow?.firstResponder is NSText }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        CollectionIcon(name: workflow.collection, size: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(workflow.title).font(.system(size: 28, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                            Text(workflow.summary).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    if !workflow.description.isEmpty {
                        Text(workflow.description).font(.title3).foregroundStyle(.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                    }
                    if model.updatedWorkflowID == workflow.id {
                        Label("Workflow updated. Review the refreshed commands.", systemImage: "arrow.triangle.2.circlepath").font(.callout).foregroundStyle(.orange)
                    }
                }
                if !workflow.inputs.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Inputs").font(.title3.weight(.semibold))
                            Text("Fill in once. Used across the steps below.").font(.caption).foregroundStyle(.secondary)
                        }
                        if !workflow.presets.isEmpty { PresetPicker(workflow: workflow) }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16, alignment: .top)], alignment: .leading, spacing: 16) {
                            ForEach(workflow.inputs) { input in InputField(input: input, workflow: workflow).id(workflow.id + ":" + input.id) }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(Array(workflow.steps.enumerated()), id: \.element.id) { i, step in
                        StepView(step: step, workflow: workflow, number: i + 1)
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    if !workflow.tags.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(workflow.tags, id: \.self) { tag in
                                Text(tag).font(.caption.weight(.medium)).padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(.quaternary.opacity(0.6), in: Capsule())
                            }
                        }
                    }
                    Label("Commands are copied, never run.", systemImage: "lock.shield").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 36).padding(.vertical, 30).frame(maxWidth: 780, alignment: .leading).frame(maxWidth: .infinity)
        }
        .focusable().focused($focused).focusEffectDisabled()
        // Press a step's number to copy it.
        .onKeyPress(characters: .decimalDigits, phases: .down) { press in
            guard !isEditingText, press.modifiers.isEmpty, let n = Int(press.characters), n >= 1, n <= workflow.steps.count else { return .ignored }
            model.copy(workflow.steps[n - 1], workflow: workflow)
            return .handled
        }
        .onAppear { focused = true }
    }
}

struct PresetPicker: View {
    @EnvironmentObject var model: AppModel
    let workflow: Workflow
    var body: some View {
        let selection = Binding(get: { model.session.matchingPreset(workflow)?.name ?? "" }, set: { name in
            if let preset = workflow.presets.first(where: { $0.name == name }) { model.apply(preset, workflow: workflow) }
        })
        HStack(spacing: 10) {
            Text("Preset").font(.callout.weight(.medium))
            Picker("Preset", selection: selection) {
                Text("Custom").tag("")
                ForEach(workflow.presets) { Text($0.name).tag($0.name) }
            }.labelsHidden().fixedSize().accessibilityLabel("Preset")
                .help("Fills several inputs at once and restores what you last typed with it. You can still edit them.")
        }
    }
}

struct InputField: View {
    @EnvironmentObject var model: AppModel
    let input: Input
    let workflow: Workflow
    var value: Binding<String> { Binding(get: { model.value(input, workflow: workflow) }, set: { model.set($0, input: input, workflow: workflow) }) }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(input.label).font(.callout.weight(.medium))
                if !input.required { Text("Optional").font(.caption).foregroundStyle(.secondary) }
            }
            if input.type == .choice {
                Picker(input.label, selection: value) { Text("Choose…").tag(""); ForEach(input.options, id: \.self) { Text($0).tag($0) } }.labelsHidden().accessibilityLabel(input.label)
            } else if input.type == .secret {
                SecureField("Enter a secret", text: value).textFieldStyle(.roundedBorder).accessibilityLabel(input.label)
                    .help("Hidden in previews. Kept in memory only and cleared from the clipboard after 60 seconds.")
            } else {
                TextField(input.type == .path ? "/absolute/path" : "Enter a value", text: value).textFieldStyle(.roundedBorder).accessibilityLabel(input.label)
                    .help(input.type == .path ? "Use an absolute path. ~, variables, and wildcards stay literal." : "")
            }
            if !input.description.isEmpty { Text(input.description).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            if !value.wrappedValue.isEmpty, let error = Template.inputError(input, value: value.wrappedValue) {
                Label(error, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.red)
            }
        }
    }
}

struct StepView: View {
    @EnvironmentObject var model: AppModel
    let step: Step
    let workflow: Workflow
    let number: Int
    @FocusState private var previewFocused: Bool
    var body: some View {
        let result = model.rendered(step, workflow: workflow)
        let ready = (try? result.get()) != nil
        let copied = model.copiedStepID == workflow.id + ":" + step.id
        let missing = missingInputs
        let color = Color.accentColor
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(number)").font(.callout.weight(.semibold).monospacedDigit()).foregroundStyle(color)
                    .frame(width: 24, height: 24).background(color.opacity(0.15), in: Circle())
                Text(step.title).font(.headline)
            }
            if !step.description.isEmpty {
                Text(step.description).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .top, spacing: 0) {
                ScrollView(.horizontal) {
                    Text(((try? result.get()) ?? step.command).trimmingCharacters(in: .newlines))
                        .font(.system(.callout, design: .monospaced)).lineSpacing(4)
                        .foregroundStyle(ready ? .primary : .secondary).textSelection(.enabled)
                        .fixedSize(horizontal: true, vertical: true).padding(14)
                }
                Spacer(minLength: 0)
                Button { model.copy(step, workflow: workflow) } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc").labelStyle(.iconOnly)
                        .foregroundStyle(ready ? Color.accentColor : .secondary).frame(width: 30, height: 30)
                }
                .buttonStyle(.borderless).padding(8)
                .disabled(!ready || model.scanning || model.copying)
                .accessibilityLabel(copied ? "Copied \(step.title)" : "Copy \(step.title)")
                .help(missing.isEmpty ? "Copy to the clipboard (press \(number))" : "Fill in \(missing.joined(separator: ", ")) to copy")
            }
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(copied || previewFocused ? Color.accentColor : .clear, lineWidth: 1.5))
            .focusable(ready).focused($previewFocused).focusEffectDisabled()
            .onKeyPress(keys: ["c"], phases: .down) { press in
                guard previewFocused, press.modifiers == .command else { return .ignored }
                model.copy(step, workflow: workflow); return .handled
            }
            switch result {
            case .success:
                if Template.usesSecret(step, workflow: workflow) {
                    Label("Secret hidden. The copied command includes its value.", systemImage: "lock").font(.caption).foregroundStyle(.secondary)
                }
            case .failure(let error):
                if !missing.isEmpty {
                    Label("Fill in \(missing.joined(separator: ", ")) to prepare this command.", systemImage: "slider.horizontal.3").font(.caption).foregroundStyle(.secondary)
                } else {
                    Label(String(describing: error), systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.orange)
                }
            }
        }
    }
    private var missingInputs: [String] {
        let references = (try? Template.references(step.command, known: Set(workflow.inputs.map(\.id)))) ?? []
        return workflow.inputs.filter { references.contains($0.id) && $0.required && model.value($0, workflow: workflow).isEmpty }.map(\.label)
    }
}

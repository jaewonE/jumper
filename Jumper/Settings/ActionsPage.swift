import AppKit
import SwiftUI

/// Settings → Actions: the list, adding from a file or a prompt, and an
/// editor that opens under the selected action.
struct ActionsPage: View {
    @ObservedObject var controller: LauncherController
    @ObservedObject var navigation: SettingsNavigation
    @State private var openID: String? = ActionsPage.debugOpenAction
    @State private var problem: String?
    @State private var addProblem: String?
    @StateObject private var maker = SettingsMake()

    /// Debug: `JUMPER_SETTINGS_ACTION` opens Settings with that action open.
    private static var debugOpenAction: String? {
        #if DEBUG
        return ProcessInfo.processInfo.environment["JUMPER_SETTINGS_ACTION"]
        #else
        return nil
        #endif
    }

    private var actions: [Action] {
        _ = controller.actionsVersion
        return controller.store.actions
    }

    private var hidden: [ActionProblem] {
        _ = controller.actionsVersion
        return controller.store.problems(for: .action)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            PageTitle(text: L("Actions"), symbol: "bolt")
            makePanel
            defaultActionPanel
            Panel {
                VStack(alignment: .leading, spacing: 10) {
                    if actions.isEmpty {
                        Footnote(text: L("No actions yet. Type make, press Tab and describe one, or add a script file."))
                    }
                    ForEach(actions, id: \.id) { action in
                        VStack(alignment: .leading, spacing: 6) {
                            ActionLine(
                                action: action,
                                open: openID == action.id,
                                toggle: { openID = openID == action.id ? nil : action.id },
                                setEnabled: { enabled in setEnabled(enabled, for: action) }
                            )
                            if openID == action.id {
                                // Kept across saves, so an open icon popover stays open.
                                ActionEditor(action: action, controller: controller, navigation: navigation) { openID = nil }
                                    .id(action.id)
                            }
                        }
                    }
                    if !hidden.isEmpty { hiddenList }
                    HStack {
                        Spacer()
                        Button(L("Open actions folder")) {
                            try? FileManager.default.createDirectory(at: controller.store.directory, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(controller.store.directory)
                        }
                    }
                    .padding(.top, 4)
                    if let problem { Footnote(text: problem, color: Tint.settingsError) }
                }
            }
        }
    }

    private var defaultActionPanel: some View {
        Panel {
            VStack(alignment: .leading, spacing: 8) {
                LabeledLine(title: L("Default action")) {
                    Picker(L("Default action"), selection: Binding(
                        get: { controller.defaultAction.id },
                        set: { id in controller.updateConfig { $0.defaultAction = id == Action.makeName ? nil : id } }
                    )) {
                        Text(verbatim: Action.makeName).tag(Action.makeName)
                        Divider()
                        ForEach(actions.filter(\.isEnabled), id: \.id) { Text(verbatim: $0.name).tag($0.id) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                Footnote(text: L("Used when you press Tab on the first screen before typing anything. With another action chosen, type make and press Tab to make new ones."))
            }
        }
    }

    private var hiddenList: some View {
        VStack(alignment: .leading, spacing: 8) {
            SeparatorLine(indent: 0).padding(.vertical, 4)
            Text(L("Not shown")).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            ForEach(hidden, id: \.folder) { item in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: item.folder.lastPathComponent + "/").font(.system(size: 12, design: .monospaced))
                        Footnote(text: item.reason)
                    }
                    Spacer()
                    Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([item.folder]) }
                        .font(.system(size: 11))
                }
            }
        }
    }

    private var makePanel: some View {
        Panel {
            VStack(alignment: .leading, spacing: 8) {
                CreateHeader(title: L("New action"), detail: L("Describe what it should do and AI writes the script and adds it to the list below."))
                HStack {
                    TextField(L("e.g. Translate the text I type into English"), text: $maker.prompt)
                        .textFieldStyle(.roundedBorder)
                        .disabled(maker.busy)
                        .onSubmit(startMake)
                    Button(maker.busy ? L("Making…") : L("Make action"), action: startMake)
                        .buttonStyle(.borderedProminent)
                        .disabled(maker.busy || maker.prompt.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let status = maker.status {
                    HStack(spacing: 6) {
                        if maker.busy { ProgressView().controlSize(.small) }
                        Text(status).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                if let answer = maker.answer {
                    Label(answer, systemImage: "sparkle").font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                }
                if let error = maker.error {
                    Footnote(text: error.message, color: Tint.settingsError)
                    if error.suggestsSettings {
                        Button(L("Open AI Settings")) { navigation.section = .ai }.controlSize(.small)
                    }
                }
                Footnote(text: controller.providerName.map { L("Uses %@ (Settings → AI). Actions made here are saved but not run.", $0) }
                         ?? L("Choose an AI provider in Settings → AI first. Actions made here are saved but not run."))
                SeparatorLine(indent: 0).padding(.vertical, 2)
                HStack {
                    Text(L("Already have a script?")).font(.system(size: 12)).foregroundStyle(.secondary)
                    Spacer()
                    Button(L("Add from file…"), action: addFromFile)
                }
                if let addProblem { Footnote(text: addProblem, color: Tint.settingsError) }
            }
        }
    }

    private func setEnabled(_ enabled: Bool, for action: Action) {
        var m = action.manifest
        m.enabled = enabled ? nil : false
        do {
            try controller.store.update(action, with: m)
            problem = nil
            controller.actionsChanged()
        } catch {
            problem = error.localizedDescription
        }
    }

    private func startMake() {
        maker.start(controller: controller) { action in openID = action.id }
    }

    private func addFromFile() {
        let chooser = NSOpenPanel()
        chooser.canChooseFiles = true
        chooser.canChooseDirectories = false
        chooser.allowsMultipleSelection = false
        chooser.message = L("Choose a script. .sh runs with bash, .py with python3, anything else as an executable.")
        NSApp.activate(ignoringOtherApps: true)
        guard chooser.runModal() == .OK, let file = chooser.url else { return }
        let runner: ActionManifest.Runner = switch file.pathExtension.lowercased() {
        case "sh", "bash": .bash
        case "py": .python
        default: .executable
        }
        let stem = file.deletingPathExtension().lastPathComponent
        do {
            let added = try controller.store.add(ActionManifest(
                name: controller.store.uniqueName(stem.isEmpty ? "action" : stem, maxLength: 40),
                input: .optional, runner: runner, entry: file.path,
                timeout: ActionManifest.defaultTimeout, origin: "file"))
            controller.actionsChanged()
            openID = added.id
            let runnable = runner != .executable || FileManager.default.isExecutableFile(atPath: file.path)
            addProblem = runnable ? nil : L("The file is not executable: %@ (chmod +x)", file.path)
        } catch {
            addProblem = error.localizedDescription
        }
    }
}

/// `make` run from Settings: same code as the launcher's, without the run.
@MainActor
final class SettingsMake: ObservableObject {
    @Published var prompt = ""
    @Published private(set) var busy = false
    @Published private(set) var status: String?
    @Published private(set) var answer: String?
    @Published private(set) var error: AIError?

    func start(controller: LauncherController, done: @escaping (Action) -> Void) {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        busy = true
        answer = nil
        error = nil
        status = ActionMaker.Stage.generating.label
        let maker = ActionMaker(store: controller.store, config: controller.config)
        Task {
            do {
                let result = try await maker.make(prompt: text, mode: .actionOnly) { stage in
                    Task { @MainActor [weak self] in if self?.busy == true { self?.status = stage.label } }
                }
                controller.rememberModel(result.modelID)
                status = L("Added “%@”.", result.action.name)
                answer = result.finalAnswer
                prompt = ""
                controller.actionsChanged()
                done(result.action)
            } catch {
                status = nil
                self.error = (error as? AIError) ?? .failed(controller.config.aiProvider ?? .claude, error.localizedDescription)
            }
            busy = false
        }
    }
}

/// A row of the action list.
private struct ActionLine: View {
    let action: Action
    let open: Bool
    let toggle: () -> Void
    let setEnabled: (Bool) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Toggle(L("Enable “%@”", action.name), isOn: Binding(
                get: { action.isEnabled },
                set: { setEnabled($0) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .accessibilityLabel(L("Enable “%@”", action.name))

            Button(action: toggle) {
                HStack(spacing: 10) {
                    ActionTile(action: action, size: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(action.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                            if !action.aliases.isEmpty {
                                Text(verbatim: action.aliases.joined(separator: ", "))
                                    .font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1)
                            }
                        }
                        if let about = action.manifest.description, !about.isEmpty {
                            Text(about).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer()
                    if !action.entryExists {
                        Label(L("Script missing"), systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11)).foregroundStyle(.orange)
                    }
                    Text(verbatim: action.manifest.runner.rawValue)
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 9)).foregroundStyle(.tertiary)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 8)
                .background(open ? RowHighlight(corner: Metrics.boxCorner) : nil)
                .contentShape(Rectangle())
                .opacity(action.isEnabled ? 1 : 0.45)
            }
            .buttonStyle(.plain)
            .accessibilityHint(open ? L("Closes the editor") : L("Opens the editor"))
        }
    }
}

/// Name, input, time limit, icon and colour of one action.
private struct ActionEditor: View {
    let action: Action
    @ObservedObject var controller: LauncherController
    @ObservedObject var navigation: SettingsNavigation
    let onDeleted: () -> Void

    @State private var name = ""
    @State private var nameProblem: String?
    @State private var input = ActionManifest.Input.optional
    @State private var seconds = ActionManifest.defaultTimeout
    @State private var saveProblem: String?
    @State private var askDelete = false
    @State private var picking = false
    @State private var loadedFields = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            field(L("Icon")) {
                Button { picking = true } label: {
                    HStack(spacing: 8) {
                        ActionTile(action: action, size: 26)
                        Text(L("Change icon and colour…")).font(.system(size: 12))
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Change icon and colour"))
                .popover(isPresented: $picking, arrowEdge: .trailing) {
                    IconColorPicker(icon: action.manifest.icon, color: action.manifest.color) { icon, color in
                        saveLook(icon: icon, color: color)
                    }
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(L("Name")).frame(width: 90, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    TextField(L("Name"), text: $name)
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .onSubmit { _ = saveName() }
                        .onChange(of: name) { _, new in
                            if new.trimmingCharacters(in: .whitespacesAndNewlines) == action.name {
                                nameProblem = nil
                            }
                        }
                    if let nameProblem {
                        Footnote(text: nameProblem, color: Tint.settingsError)
                    }
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(L("Aliases")).frame(width: 90, alignment: .leading)
                AliasField(action: action, controller: controller, navigation: navigation)
            }
            field(L("Text input")) {
                Picker(L("Text input"), selection: $input) {
                    Text(L("None")).tag(ActionManifest.Input.none)
                    Text(L("Optional")).tag(ActionManifest.Input.optional)
                    Text(L("Required")).tag(ActionManifest.Input.required)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .onChange(of: input) { _, _ in if loadedFields { saveSettings() } }
            }
            field(L("Time limit")) {
                Stepper(value: $seconds, in: 1...3600, step: 5) {
                    Text(L("%d seconds", seconds)).monospacedDigit()
                }
                .onChange(of: seconds) { _, _ in if loadedFields { saveSettings() } }
            }
            if let entry = action.entryURL {
                Text(verbatim: entry.path)
                    .lineLimit(2)
                    .textSelection(.enabled)
                    .pathText()
            }
            if let prompt = action.manifest.prompt, !prompt.isEmpty {
                Footnote(text: L("Prompt: %@", prompt))
            }
            HStack {
                Button(L("Open code")) { if let url = action.entryURL { CodeOpener.open(url) } }
                    .disabled(!action.entryExists)
                Button(L("Show in Finder")) {
                    let target = action.entryExists ? action.entryURL : action.directory
                    if let target { NSWorkspace.shared.activateFileViewerSelecting([target]) }
                }
                Spacer()
                Button(L("Delete…"), role: .destructive) { askDelete = true }
            }
            if let saveProblem { Footnote(text: saveProblem, color: Tint.settingsError) }
        }
        .padding(12)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: Metrics.boxCorner))
        .onAppear(perform: loadFields)
        .onChange(of: action.manifest.name) { _, new in
            name = new
            nameProblem = nil
        }
        .onChange(of: action.manifest.input) { _, new in
            loadedFields = false
            input = new
            loadedFields = true
        }
        .onChange(of: action.manifest.timeout) { _, new in
            loadedFields = false
            seconds = new ?? ActionManifest.defaultTimeout
            loadedFields = true
        }
        .onChange(of: navigation.closeCount) { _, _ in
            saveSettings()
            if !saveName() {
                name = action.name
                nameProblem = nil
            }
        }
        .onDisappear {
            saveSettings()
            _ = saveName()
        }
        .alert(L("Delete “%@”?", action.name), isPresented: $askDelete) {
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Delete"), role: .destructive) {
                try? controller.store.delete(action)
                controller.actionsChanged()
                onDeleted()
            }
        } message: {
            let inside = action.entryURL?.path.hasPrefix(action.directory?.path ?? "/") ?? false
            Text(inside ? L("The action folder and its script are removed.")
                        : L("The action is removed. Your script file is left where it is."))
        }
    }

    private func loadFields() {
        loadedFields = false
        name = action.name
        nameProblem = nil
        saveProblem = nil
        input = action.manifest.input
        seconds = action.manifest.timeout ?? ActionManifest.defaultTimeout
        loadedFields = true
    }

    private func field<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack {
            Text(title).frame(width: 90, alignment: .leading)
            content()
        }
    }

    private func saveSettings() {
        guard let current = controller.store.item(id: action.id) else { return }
        var m = current.manifest
        m.input = input
        m.timeout = seconds
        write(m)
    }

    @discardableResult
    private func saveName() -> Bool {
        // The aliases may have been saved a moment ago, so start from the stored one.
        guard let current = controller.store.item(id: action.id) else { return true }
        if name.trimmingCharacters(in: .whitespacesAndNewlines) == action.manifest.name {
            name = action.name
            nameProblem = nil
            return true
        }
        var m = current.manifest
        m.name = name
        do {
            try controller.store.update(action, with: m)
            nameProblem = nil
            saveProblem = nil
            controller.actionsChanged()
            return true
        } catch let error as ActionStore.StoreError {
            nameProblem = error.localizedDescription
            return false
        } catch {
            saveProblem = error.localizedDescription
            return false
        }
    }

    private func saveLook(icon: String?, color: String?) {
        guard let current = controller.store.item(id: action.id) else { return }
        var m = current.manifest
        m.icon = icon
        m.color = color
        write(m)
    }

    private func write(_ m: ActionManifest) {
        guard m != controller.store.item(id: action.id)?.manifest else { return }
        do {
            try controller.store.update(action, with: m)
            saveProblem = nil
            controller.actionsChanged()
        } catch {
            saveProblem = error.localizedDescription
        }
    }
}

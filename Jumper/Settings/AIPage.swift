import AppKit
import SwiftUI

/// Settings → AI, top to bottom: Python, then the provider, then the model.
/// A step opens only when the one above is done. Nothing is saved for the
/// provider until a real connection check passes.
struct AIPage: View {
    @ObservedObject var controller: LauncherController
    @StateObject private var model = AIPageModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PageTitle(text: L("AI"), symbol: "sparkle")
            Footnote(text: L("make writes actions and routines with one of these command line tools, using your own account. Nothing here runs until you choose it on this page."))
            pythonStep
            providerStep
            modelStep
            if let saved = controller.config.aiProvider, !controller.config.aiCardDismissed {
                ProviderActionCard(provider: saved, controller: controller, offer: controller.providerActionOffer)
            }
            Panel {
                VStack(spacing: 6) {
                    LabeledLine(title: L("Run right after make")) {
                        Toggle(L("Run right after make"), isOn: Binding(
                            get: { controller.config.autoRunAfterMake },
                            set: { on in controller.updateConfig { $0.autoRunAfterMake = on } }))
                            .toggleStyle(.switch).labelsHidden()
                    }
                    Footnote(text: L("A new action or routine runs once, with no input, before you have read its code. Turn this off to read it first."))
                }
            }
        }
        .onAppear { model.attach(controller) }
    }

    // MARK: 1. Python

    private var pythonStep: some View {
        Panel {
            VStack(alignment: .leading, spacing: 8) {
                StepTitle(number: 1, title: L("Python"), done: model.pythonOK)
                HStack {
                    TextField(L("Path to python3"), text: $model.pythonPath)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .onSubmit { model.checkPython() }
                        .onChange(of: model.pythonPath) { _, _ in model.pythonPathEdited() }
                    Button(L("Choose…")) { model.choosePython() }
                    Button(L("Check")) { model.checkPython() }.disabled(model.checkingPython)
                }
                switch model.pythonState {
                case .unchecked: Footnote(text: L("Not checked yet."))
                case .checking: HStack(spacing: 6) { ProgressView().controlSize(.small); Footnote(text: L("Checking…")) }
                case .ok(let version): Footnote(text: L("Python %@ works.", version))
                case .problem(let text): Footnote(text: text, color: Tint.settingsError)
                }
                Footnote(text: L("Used to check scripts that make writes in Python, and to run Python actions and routines."))
            }
        }
    }

    // MARK: 2. Provider

    private var providerStep: some View {
        Panel {
            VStack(alignment: .leading, spacing: 10) {
                StepTitle(number: 2, title: L("Provider"), done: controller.config.aiProvider != nil)
                if !model.pythonOK {
                    Footnote(text: L("Check Python first: the provider can be chosen once Python runs."))
                }
                ForEach(AIProvider.allCases) { p in
                    ProviderChoice(provider: p, model: model, savedAs: controller.config.aiProvider)
                }
            }
            .disabled(!model.pythonOK)
            .opacity(model.pythonOK ? 1 : 0.55)
        }
    }

    // MARK: 3. Model

    private var modelStep: some View {
        Panel {
            VStack(alignment: .leading, spacing: 10) {
                StepTitle(number: 3, title: L("Model"), done: model.choiceIsSaved)
                if let p = model.provider, model.pythonOK {
                    modelControls(p)
                } else {
                    Footnote(text: L("Choose a provider first."))
                }
                if let saved = model.savedSummary {
                    Footnote(text: L("In use: %@", saved))
                }
            }
        }
    }

    @ViewBuilder
    private func modelControls(_ p: AIProvider) -> some View {
        switch model.families {
        case .loading:
            HStack(spacing: 6) { ProgressView().controlSize(.small); Footnote(text: L("Reading the model list…")) }
        case .failed(let message):
            Footnote(text: message, color: Tint.settingsError)
            Button(L("Try again")) { model.loadFamilies() }.controlSize(.small)
        case .loaded(let families):
            LabeledLine(title: L("Model")) {
                Picker(L("Model"), selection: $model.family) {
                    ForEach(families) { Text(verbatim: $0.title).tag($0.key) }
                }
                .labelsHidden()
                .frame(width: 220)
                .onChange(of: model.family) { _, _ in model.familyChanged() }
            }
            LabeledLine(title: L("Reasoning")) {
                Picker(L("Reasoning"), selection: $model.effort) {
                    ForEach(model.effortChoices, id: \.self) { Text(verbatim: $0).tag($0) }
                }
                .labelsHidden()
                .frame(width: 220)
            }
            HStack(spacing: 10) {
                if model.checking {
                    ProgressView().controlSize(.small)
                    Text(L("Sending a short request to %@…", p.displayName)).font(.system(size: 12)).foregroundStyle(.secondary)
                    Button(L("Cancel")) { model.cancelCheck() }
                } else {
                    Button(L("Check connection")) { model.runCheck() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.family.isEmpty || model.choiceIsSaved)
                    if model.choiceIsSaved { Footnote(text: L("This choice is saved.")) }
                }
                Spacer()
            }
            if let result = model.checkMessage {
                Footnote(text: result.text, color: result.ok ? .secondary : Tint.settingsError)
            }
            Footnote(text: L("The check sends one short request with your account. The choice is saved only if it succeeds."))
        case .idle:
            Button(L("Choose a model…")) { model.loadFamilies() }
                .disabled((model.located[p] ?? nil) == nil)
        }
    }
}

private struct StepTitle: View {
    let number: Int
    let title: String
    let done: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(number).circle")
                .foregroundStyle(done ? Color.green : Color.secondary)
            Text(title).font(.system(size: 14, weight: .medium))
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ProviderChoice: View {
    let provider: AIProvider
    @ObservedObject var model: AIPageModel
    let savedAs: AIProvider?
    @State private var editingPath = false

    var body: some View {
        let found = model.located[provider] ?? nil
        let selected = model.provider == provider
        VStack(alignment: .leading, spacing: 6) {
            Button {
                model.choose(provider)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(selected ? Color.accentColor : .secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(verbatim: provider.displayName).font(.system(size: 13, weight: .medium))
                            Text(verbatim: "(\(provider.executableName))").font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                            if savedAs == provider {
                                Text(L("in use")).font(.system(size: 10, weight: .medium))
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(Color.accentColor.opacity(0.15), in: Capsule())
                            }
                        }
                        if let found {
                            Text(verbatim: found).pathText()
                        } else {
                            Text(L("Not installed. Install %@ to use it, or set its path.", provider.toolName))
                                .font(.system(size: 11)).foregroundStyle(.orange)
                        }
                    }
                    Spacer()
                }
                .padding(8)
                .background(selected ? RowHighlight(corner: Metrics.boxCorner) : nil)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(found == nil)
            .accessibilityAddTraits(selected ? .isSelected : [])
            HStack {
                Button(editingPath ? L("Done") : L("Set path…")) { editingPath.toggle() }
                    .buttonStyle(.link).font(.system(size: 11))
                if editingPath {
                    TextField(L("Find on PATH"), text: Binding(
                        get: { model.paths[provider] ?? "" },
                        set: { model.setPath($0, for: provider) }))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                }
            }
            .padding(.leading, 36)
        }
    }
}

/// The page's state and its slow work: checking Python, finding the CLIs,
/// reading model lists, the connection check.
@MainActor
final class AIPageModel: ObservableObject {
    enum PythonState: Equatable { case unchecked, checking, ok(String), problem(String) }
    enum Families { case idle, loading, loaded([ModelFamily]), failed(String) }

    @Published var pythonPath = ""
    @Published private(set) var pythonState = PythonState.unchecked
    @Published private(set) var checkedPythonPath: String?
    @Published private(set) var located: [AIProvider: String?] = [:]
    @Published private(set) var paths: [AIProvider: String] = [:]
    @Published private(set) var provider: AIProvider?
    @Published private(set) var families = Families.idle
    @Published var family = ""
    @Published var effort = "medium"
    @Published private(set) var checking = false
    @Published private(set) var checkMessage: (ok: Bool, text: String)?

    private weak var controller: LauncherController?
    private var pythonTask: Task<Void, Never>?
    private var listTask: Task<Void, Never>?
    private var checkClient: AIClient?
    private var checkTask: Task<Void, Never>?
    private var resolvedID: String?

    var checkingPython: Bool { pythonState == .checking }
    var pythonOK: Bool { AISetup.pythonGateOpen(checkedPath: checkedPythonPath, currentPath: pythonPath) }

    func attach(_ controller: LauncherController) {
        guard self.controller == nil else { return }
        self.controller = controller
        let config = controller.config
        for p in AIProvider.allCases { paths[p] = config.settings(for: p).path }
        locateAll()
        pythonPath = config.pythonPath.isEmpty ? (PythonProbe.autodetect() ?? "") : config.pythonPath
        checkPython()
        if let saved = config.aiProvider {
            provider = saved
            let s = config.settings(for: saved)
            family = s.family
            effort = s.effort
        }
    }

    // MARK: Python

    func pythonPathEdited() {
        // A different path has to be checked again.
        if checkedPythonPath != nil && !pythonOK { pythonState = .unchecked }
        pythonTask?.cancel()
        pythonTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            if !Task.isCancelled { self?.checkPython() }
        }
    }

    func checkPython() {
        let path = pythonPath.trimmingCharacters(in: .whitespaces)
        guard !path.isEmpty else {
            pythonState = .problem(L("No Python was found. Install Python 3 or choose it."))
            checkedPythonPath = nil
            return
        }
        pythonState = .checking
        Task { [weak self] in
            let result = await PythonProbe.verify(path)
            guard let self, self.pythonPath.trimmingCharacters(in: .whitespaces) == path else { return }
            switch result {
            case .success(let version):
                self.pythonState = .ok(version)
                self.checkedPythonPath = path
                self.controller?.updateConfig { $0.pythonPath = path }
            case .failure(let problem):
                self.pythonState = .problem(problem.message)
                self.checkedPythonPath = nil
            }
        }
    }

    func choosePython() {
        let chooser = NSOpenPanel()
        chooser.canChooseFiles = true
        chooser.canChooseDirectories = false
        chooser.treatsFilePackagesAsDirectories = true
        chooser.message = L("Choose a python3 executable.")
        NSApp.activate(ignoringOtherApps: true)
        if chooser.runModal() == .OK, let url = chooser.url {
            pythonPath = url.path
            checkPython()
        }
    }

    // MARK: Provider

    private func locateAll() {
        for p in AIProvider.allCases { located[p] = p.locate(customPath: paths[p] ?? "") }
    }

    func setPath(_ path: String, for p: AIProvider) {
        paths[p] = path
        located[p] = p.locate(customPath: path)
        if provider == p {
            families = .idle
            if located[p] != nil { loadFamilies() }
        }
    }

    func choose(_ p: AIProvider) {
        guard (located[p] ?? nil) != nil else { return }
        if provider != p {
            provider = p
            let s = controller?.config.settings(for: p) ?? ProviderSettings()
            family = s.family
            effort = s.effort
            checkMessage = nil
        }
        loadFamilies()
    }

    func loadFamilies() {
        guard let p = provider, let exe = located[p] ?? nil else { return }
        listTask?.cancel()
        families = .loading
        listTask = Task { [weak self] in
            do {
                let list = try await ModelCatalog.load(p, executable: exe)
                guard let self, !Task.isCancelled, self.provider == p else { return }
                self.families = .loaded(list)
                if !list.contains(where: { $0.key == self.family }) {
                    self.family = list.first { $0.key == p.defaultFamily }?.key ?? list.first?.key ?? ""
                }
                self.familyChanged()
            } catch {
                guard let self, self.provider == p else { return }
                self.families = .failed((error as? ModelCatalog.ListError)?.message ?? error.localizedDescription)
            }
        }
    }

    private var currentFamily: ModelFamily? {
        if case .loaded(let list) = families { return list.first { $0.key == family } }
        return nil
    }

    var effortChoices: [String] { currentFamily?.efforts ?? [] }

    func familyChanged() {
        guard let f = currentFamily else { return }
        if !f.efforts.contains(effort) { effort = f.defaultEffort }
        checkMessage = nil
    }

    // MARK: Check

    /// The choice on screen, as it would be saved.
    private var draft: AISetup.Choice? {
        guard let p = provider, let f = currentFamily, let id = f.modelID(effort: effort) else { return nil }
        return AISetup.Choice(provider: p, settings: ProviderSettings(
            path: (paths[p] ?? "").trimmingCharacters(in: .whitespaces), family: f.key, effort: effort, modelID: id))
    }

    var choiceIsSaved: Bool {
        guard let controller, let d = draft, controller.config.aiProvider == d.provider else { return false }
        let s = controller.config.settings(for: d.provider)
        return s.family == d.settings.family && s.effort == d.settings.effort && s.path == d.settings.path
    }

    var savedSummary: String? {
        guard let controller, let p = controller.config.aiProvider else { return nil }
        let s = controller.config.settings(for: p)
        return "\(p.displayName) · \(s.family.capitalized) · \(s.effort)"
    }

    func runCheck() {
        guard let controller, let choice = draft, let exe = located[choice.provider] ?? nil, !checking else { return }
        let client = AIClient(provider: choice.provider, executable: exe, modelID: choice.settings.modelID,
                              effort: choice.settings.effort, timeout: 60)
        checkClient = client
        checking = true
        checkMessage = nil
        checkTask = Task { [weak self] in
            let result = await AISetup.connect(choice, into: { @MainActor in controller.config }) {
                try await ConnectionCheck.run(client)
            }
            guard let self else { return }
            self.checking = false
            self.checkClient = nil
            switch result {
            case .success(let saved):
                controller.replaceConfig(saved)
                self.checkMessage = (true, L("Connected. %@ · %@ is saved.", choice.provider.displayName, self.currentFamily?.title ?? choice.settings.family))
            case .failure(let error):
                let kept = controller.config.aiProvider.map { L("The previous setting (%@) is kept.", $0.displayName) }
                    ?? L("Nothing was saved.")
                self.checkMessage = (false, error.message + "\n" + kept)
            }
        }
    }

    func cancelCheck() {
        checkClient?.cancel()
    }
}

/// Suggests creating an action that asks the saved AI provider directly.
private struct ProviderActionCard: View {
    let provider: AIProvider
    @ObservedObject var controller: LauncherController
    @ObservedObject var offer: ProviderActionOffer
    @Environment(\.colorScheme) private var scheme

    private var alreadyExists: Bool {
        _ = controller.actionsVersion
        return controller.store.isNameTaken(provider.displayName)
    }

    private var isBusyForThis: Bool {
        if case .making(let p, _) = offer.status, p == provider { return true }
        return false
    }

    var body: some View {
        let brand = Tint.color(hex: provider.brandColor)
        let buttonFill = Tint.color(hex: provider.brandButtonColor)
        let shape = RoundedRectangle(cornerRadius: Metrics.boxCorner, style: .continuous)

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Button {
                    offer.cancel()
                    controller.updateConfig { $0.aiCardDismissed = true }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Close"))
                .help(L("Close"))

                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(brand)
                    .frame(width: 24, height: 24)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(L("Add a “%@” action?", provider.displayName))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(L("%@ writes an action that sends your question to %@ and shows the answer.",
                           provider.toolName, provider.displayName))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                if !isBusyForThis {
                    if alreadyExists {
                        Button(L("Added")) {}
                            .buttonStyle(BrandActionButtonStyle(fill: nil))
                            .disabled(true)
                    } else {
                        Button(L("Add")) { offer.start(controller: controller) }
                            .buttonStyle(BrandActionButtonStyle(fill: buttonFill))
                    }
                }
            }

            switch offer.status {
            case .making(let p, let stage) where p == provider:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(stage.label).font(.system(size: 12)).foregroundStyle(.secondary)
                    Spacer()
                    Button(L("Cancel")) { offer.cancel() }
                }
                .padding(.leading, 32)
            case .added(let p, let name) where p == provider:
                Footnote(text: L("Added “%@”.", name))
                    .padding(.leading, 32)
            case .failed(let p, let message) where p == provider:
                Footnote(text: message, color: Tint.settingsError)
                    .padding(.leading, 32)
            default:
                EmptyView()
            }
        }
        .padding(14)
        .background(shape.fill(brand.opacity(scheme == .dark ? 0.24 : 0.16)))
        .overlay(shape.strokeBorder(brand.opacity(0.45), lineWidth: 1))
    }
}

private struct BrandActionButtonStyle: ButtonStyle {
    let fill: Color?

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(fill == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.white))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                shape.fill(fill.map { $0.opacity(configuration.isPressed ? 0.8 : 1) } ?? Color.primary.opacity(0.08))
            )
            .contentShape(shape)
    }
}

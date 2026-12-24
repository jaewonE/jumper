import AppKit
import SwiftUI

/// Connects the launcher state to the app: runs what the state asks for and
/// feeds results back.
@MainActor
final class LauncherController: ObservableObject {
    @Published private(set) var state: LauncherState! = nil
    @Published private(set) var config: JumperConfig
    /// When the current run or `make` started, for the progress display.
    @Published private(set) var busySince: Date?
    /// "Running…" is shown once a run has taken longer than 150 ms.
    @Published private(set) var showsRunningStatus = false
    /// A transient line in the footer ("Press ⌘⌫ again to delete").
    @Published private(set) var notice: String?
    /// Bumped when the action list changes, for Settings.
    @Published private(set) var actionsVersion = 0

    let appIndex = AppIndex()
    let store: ActionStore
    let usage: UsageStore

    weak var queryField: NSTextField?
    /// Set by the panel.
    var isPanelVisible: () -> Bool = { false }
    var closePanel: () -> Void = {}
    var panelDidChangeContent: () -> Void = {}
    /// Set by the app: open Settings, or its AI page.
    var openSettings: () -> Void = {}
    var openAISettings: () -> Void = {}
    /// The last `make` failed in a way Settings → AI can fix.
    @Published private(set) var suggestsAISettings = false

    private var runTask: Task<Void, Never>?
    private var processRunner: ProcessRunner?
    private var maker: ActionMaker?
    private var deleteArmedFor: String?
    private var noticeTask: Task<Void, Never>?
    /// App icons by bundle path, drawn once.
    private var appIcons: [String: NSImage] = [:]

    init() {
        let configDir = Paths.configDirectory
        config = JumperConfig.load(from: configDir)
        store = ActionStore(configDirectory: configDir)
        usage = UsageStore(directory: configDir)
        state = LauncherState(
            search: { [unowned self] q in self.search(q) },
            actions: { [unowned self] in self.store.allActions }
        )
        appIndex.refresh { [weak self] in self?.state.refresh() }
    }

    // MARK: - Search

    private func search(_ query: String) -> [ResultItem] {
        let snapshot = appIndex.current
        var candidates: [SearchCandidate<ResultItem>] = snapshot.apps.map { app in
            let system = snapshot.systemUsage[app.path] ?? UsageStats()
            return SearchCandidate(
                item: .app(app), names: app.searchNames,
                usage: system.merged(with: usage.stats(for: app.usageKey))
            )
        }
        candidates += store.allActions.map { a in
            SearchCandidate(item: .action(a), names: [a.name], usage: usage.stats(for: UsageStore.actionKey(a.name)))
        }
        var results = SearchRanker.rank(query, candidates).map(\.item)
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { results.append(.web(trimmed)) }
        return results
    }

    func icon(for app: AppEntry) -> NSImage {
        if let known = appIcons[app.path] { return known }
        let image = NSWorkspace.shared.icon(forFile: app.path)
        image.size = CGSize(width: 32, height: 32)
        appIcons[app.path] = image
        return image
    }

    /// The chosen provider's name for the UI, or nil before one is set up.
    var providerName: String? { config.aiProvider?.displayName }

    // MARK: - Input from the panel

    func textChanged(_ text: String) {
        state.setQuery(text)
    }

    /// A command from the query field. Returns true when it was used.
    func command(_ selector: Selector, text: String, composing: Bool) -> Bool {
        if composing { return false }
        // The committed text, which the input method may have just finished.
        if text != state.query { state.setQuery(text) }
        let flags = NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask) ?? []
        let key: LauncherKey?
        switch selector {
        case #selector(NSResponder.insertNewline(_:)),
             #selector(NSResponder.insertLineBreak(_:)),
             #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            key = flags.contains(.command) ? .commandEnter : .enter
        case #selector(NSResponder.insertTab(_:)): key = .tab
        case #selector(NSResponder.insertBacktab(_:)): return true
        case #selector(NSResponder.cancelOperation(_:)): key = .escape
        case #selector(NSResponder.moveUp(_:)): key = .up
        case #selector(NSResponder.moveDown(_:)): key = .down
        case #selector(NSResponder.deleteBackward(_:)):
            guard text.isEmpty else { return false }
            key = .backspaceOnEmpty
        default:
            return false
        }
        guard let key else { return false }
        send(key)
        return true
    }

    func send(_ key: LauncherKey) {
        if key != .deleteAction { deleteArmedFor = nil }
        perform(state.handle(key))
    }

    func selectResult(_ index: Int) { state.select(index) }

    func activateResult(_ index: Int) {
        state.select(index)
        send(.enter)
    }

    func copyOutputLine(_ index: Int) {
        guard let line = state.output?.lines[safe: index] else { return }
        state.selectOutputLine(index)
        perform([.copy(line)])
    }

    // MARK: - Panel lifecycle

    func willShow() {
        store.reload()
        config = JumperConfig.load()
        state.prepareForShow()
        appIndex.refresh { [weak self] in self?.state.refresh() }
    }

    func didHide() {
        state.didHide()
        notice = nil
        deleteArmedFor = nil
    }

    var keepsWindowOpen: Bool { state.keepsWindowOpen }

    // MARK: - Effects

    private func perform(_ effects: [LauncherEffect]) {
        for effect in effects {
            switch effect {
            case .openApp(let app):
                usage.record(app.usageKey)
                NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app.path),
                                                   configuration: NSWorkspace.OpenConfiguration())
            case .webSearch(let q):
                if let url = config.webSearchURL(for: q) { NSWorkspace.shared.open(url) }
            case .run(let action, let input):
                run(action, input: input)
            case .make(let prompt):
                make(prompt)
            case .cancel:
                processRunner?.cancel()
                maker?.cancel()
            case .close:
                closePanel()
            case .copy(let text):
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(text, forType: .string)
            case .openCode(let action):
                openCode(action)
            case .deleteAction(let action):
                armOrDelete(action)
            }
        }
    }

    private func run(_ action: Action, input: String?) {
        suggestsAISettings = false
        usage.record(UsageStore.actionKey(action.name))
        let runner = ActionRunner(pythonPath: config.pythonPath)
        let process = ProcessRunner()
        processRunner = process
        let started = Date()
        busySince = started
        showsRunningStatus = false
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard let self, self.busySince == started, self.state.phase == .running else { return }
            self.showsRunningStatus = true
        }
        runTask = Task { [weak self] in
            let outcome = await runner.run(action, input: input, runner: process)
            guard let self else { return }
            self.busySince = nil
            self.showsRunningStatus = false
            self.processRunner = nil
            self.perform(self.state.runFinished(action, outcome: outcome, visible: self.isPanelVisible()))
            self.panelDidChangeContent()
        }
    }

    private func make(_ prompt: String) {
        suggestsAISettings = false
        let maker = ActionMaker(store: store, config: config)
        self.maker = maker
        busySince = Date()
        runTask = Task { [weak self] in
            do {
                let result = try await maker.make(prompt: prompt) { stage in
                    Task { @MainActor [weak self] in self?.state.makeProgress(stage) }
                }
                guard let self else { return }
                self.maker = nil
                self.rememberModel(result.modelID)
                self.actionsVersion += 1
                let effects = self.state.makeFinished(
                    result.action, answer: result.finalAnswer,
                    autoRun: self.config.autoRunAfterMake, visible: self.isPanelVisible()
                )
                if effects.isEmpty { self.busySince = nil }
                self.perform(effects)
            } catch {
                guard let self else { return }
                self.maker = nil
                self.busySince = nil
                let failure = error as? AIError
                self.suggestsAISettings = failure?.suggestsSettings ?? false
                self.state.makeFailed(failure?.message ?? error.localizedDescription, visible: self.isPanelVisible())
            }
            self?.panelDidChangeContent()
        }
    }

    private func openCode(_ action: Action) {
        guard let url = action.entryURL else { return }
        // Never "open" the script itself: Launch Services may run it.
        let editor = NSWorkspace.shared.urlForApplication(toOpen: .plainText)
            ?? URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        closePanel()
        NSWorkspace.shared.open([url], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
    }

    private func armOrDelete(_ action: Action) {
        if deleteArmedFor == action.id {
            deleteArmedFor = nil
            try? store.delete(action)
            actionsVersion += 1
            state.actionRemoved(action)
            show(notice: L("Deleted “%@”.", action.name))
        } else {
            deleteArmedFor = action.id
            show(notice: L("Press ⌘⌫ again to delete “%@”.", action.name))
        }
    }

    private func show(notice text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled { self?.notice = nil; self?.deleteArmedFor = nil }
        }
    }

    // MARK: - Settings

    /// Puts `youtube` in on the first run (DefaultActions).
    func installDefaultActions() {
        let done = DefaultActions.installMissing(into: store, installed: config.installedDefaults)
        if done != config.installedDefaults {
            updateConfig { $0.installedDefaults = done }
            actionsChanged()
        }
    }

    /// After a successful `make`: the model ID that answered becomes the
    /// one to fall back on when the model list cannot be read.
    func rememberModel(_ id: String) {
        guard let p = config.aiProvider, config.settings(for: p).modelID != id else { return }
        updateConfig { c in
            var s = c.settings(for: p)
            s.modelID = id
            c.setSettings(s, for: p)
        }
    }

    /// Takes a config that was already written (Settings → AI).
    func replaceConfig(_ c: JumperConfig) {
        config = c
    }

    func updateConfig(_ change: (inout JumperConfig) -> Void) {
        var c = config
        change(&c)
        guard c != config else { return }
        config = c
        c.save()
    }

    func actionsChanged() {
        store.reload()
        actionsVersion += 1
        if let pinned = state.pinned, !pinned.isMake {
            if let updated = store.actions.first(where: { $0.id == pinned.id }) {
                state.actionUpdated(updated)
            } else {
                state.actionRemoved(pinned)
            }
        }
        state.refresh()
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

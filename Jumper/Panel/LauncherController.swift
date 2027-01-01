import AppKit
import SwiftUI

/// Connects the launcher state to the app: runs what the state asks for and
/// feeds results back.
@MainActor
final class LauncherController: ObservableObject {
    @Published private(set) var state: LauncherState! = nil
    /// Whatever sets this also puts the app's language and scheduler config in line with it.
    @Published private(set) var config: JumperConfig {
        didSet {
            applyLanguage()
            scheduler?.updateConfig(missedPolicy: config.missedRoutines, pythonPath: config.pythonPath)
            state?.updateFirstScreen(showsAppGrid: config.showAppGrid, tabAction: defaultAction)
        }
    }
    /// When the current run or `make` started, for the progress display.
    @Published private(set) var busySince: Date?
    /// "Running…" is shown once a run has taken longer than 150 ms.
    @Published private(set) var showsRunningStatus = false
    /// Bumped when the action or routine list changes, for Settings.
    @Published private(set) var actionsVersion = 0
    /// Bumped when a routine run starts or finishes, so running status & results refresh.
    @Published private(set) var routinesVersion = 0
    /// All installed apps sorted for the first-screen grid; rebuilt only when
    /// the app list or language changes.
    @Published private(set) var gridApps: [AppEntry] = []
    /// Bumped on reopen so the grid scroll view starts at the top.
    @Published private(set) var gridResetID = 0
    /// Vertical space available below the query bar for the app grid and output pane.
    @Published var availableBodyHeight: CGFloat = Metrics.outputLimit

    /// `availableBodyHeight` less the running-routines strip when it is up.
    var bodyHeight: CGFloat {
        max(0, availableBodyHeight - (state.routineActivity.isEmpty ? 0 : Metrics.routineStripHeight))
    }

    let appIndex = AppIndex()
    let store: ActionStore
    let usage: UsageStore
    private(set) var scheduler: RoutineScheduler! = nil
    /// Tracks the provider action suggestion card across Settings tab switches.
    let providerActionOffer = ProviderActionOffer()

    weak var queryField: NSTextField?
    /// Set by the panel.
    var isPanelVisible: () -> Bool = { false }
    var closePanel: () -> Void = {}
    var refocusQuery: () -> Void = {}
    var panelDidChangeContent: () -> Void = {}
    /// Set by the app: open Settings, its AI page, or its Routines page.
    var openSettings: () -> Void = {}
    var openAISettings: () -> Void = {}
    var openRoutineSettings: (String?) -> Void = { _ in }
    /// Set by the app: open the Full Disk Access guide, for a routine that needs it.
    var openFullDiskAccessGuide: (String?) -> Void = { _ in }
    /// As of the last refresh; looked at again when a window opens or a run ends.
    @Published private(set) var hasFullDiskAccess = FullDiskAccess.isGranted()
    /// The last `make` failed in a way Settings → AI can fix.
    @Published private(set) var suggestsAISettings = false

    private var runTask: Task<Void, Never>?
    private var processRunner: ProcessRunner?
    private var maker: ActionMaker?
    /// App icons by bundle path, drawn once.
    private var appIcons: [String: NSImage] = [:]
    private let iconLoader = DispatchQueue(label: "jumper.icons", qos: .utility)

    init() {
        let configDir = Paths.configDirectory
        let loaded = JumperConfig.load(from: configDir)
        // `didSet` does not run in init; the language must be right before any text is drawn.
        AppLanguage.current = loaded.language
        config = loaded
        store = ActionStore(configDirectory: configDir)
        usage = UsageStore(directory: configDir)
        scheduler = RoutineScheduler(
            store: store,
            missedPolicy: loaded.missedRoutines,
            pythonPath: loaded.pythonPath
        )
        scheduler.onRunStateChange = { [weak self] in
            DispatchQueue.main.async { [weak self] in
                self?.routinesVersion += 1
                self?.syncRoutineActivity()
                self?.refreshFullDiskAccess()
            }
        }
        state = LauncherState(
            search: { [unowned self] q in self.search(q) },
            actions: { [unowned self] in self.store.launcherActions }
        )
        state.updateFirstScreen(
            actions: usage.sortedActions(store.actions.filter(\.isEnabled)),
            apps: gridApps,
            showsAppGrid: loaded.showAppGrid,
            gridColumns: Metrics.gridColumns,
            tabAction: defaultAction
        )
        appIndex.refresh { [weak self] in self?.appsDidRefresh() }
    }

    /// Puts the language of `L()` in line with the config, and rebuilds the
    /// app list when it changed (the names shown follow the language).
    private func applyLanguage() {
        guard AppLanguage.current != config.language else { return }
        AppLanguage.current = config.language
        rebuildGridApps()
        state.refresh()
        appIndex.refresh { [weak self] in self?.appsDidRefresh() }
    }

    private func appsDidRefresh() {
        rebuildGridApps()
        let livePaths = Set(gridApps.map(\.path))
        appIcons = appIcons.filter { livePaths.contains($0.key) }
        state.refresh()
        preloadIcons(for: gridApps)
    }

    private func rebuildGridApps() {
        let sorted = AppEntry.sortedForGrid(appIndex.current.apps)
        if sorted != gridApps {
            gridApps = sorted
            state.updateFirstScreen(apps: sorted)
        }
    }

    /// Reads uncached app icons off the main thread so opening the grid and
    /// typing the first letter stay responsive.
    private func preloadIcons(for apps: [AppEntry]) {
        let missing = apps.map(\.path).filter { appIcons[$0] == nil }
        guard !missing.isEmpty else { return }
        let batchSize = Metrics.gridColumns * Metrics.gridVisibleRows
        iconLoader.async { [weak self] in
            var start = 0
            while start < missing.count {
                let end = min(start + batchSize, missing.count)
                let batch = missing[start..<end].map { path -> (String, NSImage) in
                    let image = NSWorkspace.shared.icon(forFile: path)
                    image.size = CGSize(width: 64, height: 64)
                    return (path, image)
                }
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        for (path, image) in batch where self.appIcons[path] == nil {
                            self.appIcons[path] = image
                        }
                    }
                }
                start = end
            }
        }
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
        candidates += store.launcherActions.map { a in
            SearchCandidate(item: .action(a), names: a.searchNames, usage: usage.stats(for: UsageStore.actionKey(a.name)))
        }
        var results = SearchRanker.rank(query, candidates).map(\.item)
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { results.append(.web(trimmed)) }
        return results
    }

    func icon(for app: AppEntry) -> NSImage {
        if let known = appIcons[app.path] { return known }
        let image = NSWorkspace.shared.icon(forFile: app.path)
        image.size = CGSize(width: 64, height: 64)
        appIcons[app.path] = image
        return image
    }

    /// What Tab pins on the first screen.
    var defaultAction: Action { store.defaultAction(id: config.defaultAction) }

    /// The chosen provider's name for the UI, or nil before one is set up.
    var providerName: String? { config.aiProvider?.displayName }

    // MARK: - Input from the panel

    func textChanged(_ text: String) {
        state.setQuery(text)
        consumeVisibleAlertIfNeeded()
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
        case #selector(NSResponder.moveUp(_:)):
            guard let k = state.directionalKey(.up, composing: composing) else { return false }
            key = k
        case #selector(NSResponder.moveDown(_:)):
            guard let k = state.directionalKey(.down, composing: composing) else { return false }
            key = k
        case #selector(NSResponder.moveLeft(_:)):
            guard let k = state.directionalKey(.left, composing: composing) else { return false }
            key = k
        case #selector(NSResponder.moveRight(_:)):
            guard let k = state.directionalKey(.right, composing: composing) else { return false }
            key = k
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
        perform(state.handle(key))
        consumeVisibleAlertIfNeeded()
    }

    func selectResult(_ index: Int) { state.select(index) }

    func activateResult(_ index: Int) {
        state.select(index)
        send(.enter)
    }

    func openApp(_ app: AppEntry) {
        perform([.openApp(app), .close])
    }

    func clickActionChip(_ action: Action) {
        perform(state.activateFirstScreenAction(action))
        refocusQuery()
    }

    /// Opens a finished routine's result; a running one does not react.
    func clickRoutineChip(_ routine: Action) {
        perform(state.openRoutine(routine))
        refocusQuery()
    }

    func cancelRoutine(_ routine: Action) {
        scheduler.cancelRun(routineID: routine.id)
        refocusQuery()
    }

    func clickAlertBody() {
        perform(state.openAlert())
    }

    func clickAlertDismiss() {
        perform(state.dismissAlert())
        refocusQuery()
    }

    func clickHint(_ action: () -> Void) {
        action()
        refocusQuery()
    }

    func copyOutputLine(_ index: Int) {
        guard let line = state.output?.lines[safe: index] else { return }
        state.selectOutputLine(index)
        perform([.copy(line)])
    }

    // MARK: - Panel lifecycle

    func willShow() {
        refreshFullDiskAccess()
        let storeChanged = store.reload()
        let loadedConfig = JumperConfig.load()
        if loadedConfig != config { config = loadedConfig }
        if storeChanged {
            scheduler.recalculate()
        }

        var next = state!
        next.prepareForShow()

        // Snapshot alert once from in-memory routine states (no disk read on main thread).
        let alertItems = store.routines.compactMap { routine -> RoutineAlertItem? in
            guard let dir = routine.directory else { return nil }
            let st = scheduler.stateStore.loadState(for: dir)
            return RoutineAlertItem(routineID: routine.id, name: routine.name, state: st)
        }
        let alert = RoutineAlert.summarize(alertItems)
        next.setAlert(alert)

        // Sort enabled actions once on panel open (excludes `make` and routines).
        let stripActions = usage.sortedActions(store.actions.filter(\.isEnabled))
        next.updateFirstScreen(
            actions: stripActions,
            apps: gridApps,
            showsAppGrid: config.showAppGrid,
            gridColumns: Metrics.gridColumns,
            tabAction: defaultAction
        )
        state = next

        if state.showsAppGrid { gridResetID += 1 }
        appIndex.refresh { [weak self] in self?.appsDidRefresh() }
    }

    /// Runs right after the panel appears: persists clearing of actually visible
    /// success alerts (or successes hidden behind a visible failure alert) off the main thread.
    func didShow() {
        consumeVisibleAlertIfNeeded()
    }

    private func consumeVisibleAlertIfNeeded() {
        guard isPanelVisible() else { return }
        let snapshots = state.consumeVisibleAlertIfNeeded()
        guard !snapshots.isEmpty else { return }
        let items = snapshots.compactMap { snap -> (directory: URL, count: Int, lastAt: Date)? in
            guard let dir = store.routine(id: snap.routineID)?.directory else { return nil }
            return (dir, snap.count, snap.lastAt)
        }
        guard !items.isEmpty else { return }
        scheduler.stateStore.consumeUnseenSuccesses(items, asyncWrite: true)
    }

    func didHide() {
        state.didHide()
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
            case .openRoutine(let routine):
                openRoutine(routine)
            case .openAlert(let alert):
                openAlert(alert)
            case .dismissAlert(let alert):
                let items = alert.shownFailures.compactMap { snap -> (directory: URL, upTo: Date)? in
                    guard let dir = store.routine(id: snap.routineID)?.directory else { return nil }
                    return (dir, snap.at)
                }
                if !items.isEmpty {
                    scheduler.stateStore.acknowledgeFailures(items)
                }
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
            }
        }
    }

    private func openAlert(_ alert: RoutineAlert) {
        switch alert.kind {
        case .failure:
            openRoutineSettings(alert.routineIDs.first)
        case .success:
            if let id = alert.singleRoutineID, let routine = store.routine(id: id) {
                openRoutine(routine)
            } else {
                openRoutineSettings(nil)
            }
        }
    }

    private func openRoutine(_ routine: Action) {
        suggestsAISettings = false
        let current = store.routine(id: routine.id) ?? routine
        usage.record(UsageStore.actionKey(current.name))
        syncRoutineActivity()
        guard !state.isRoutineRunning(current.id) else {
            // It started just now, or an alert pointed at it: its chip shows the progress.
            if state.pinned?.id == current.id { state.reset() }
            return
        }
        let saved = current.directory.flatMap { scheduler.stateStore.loadOutput(for: $0) }
        state.showRoutineOutput(current, saved: saved, visible: isPanelVisible())
        panelDidChangeContent()
    }

    /// Puts the running chips in line with the scheduler.
    private func syncRoutineActivity() {
        let running = scheduler.runningRoutines.compactMap { run in
            store.routine(id: run.id).map { RoutineActivity(routine: $0, startedAt: run.startedAt) }
        }
        state.setRunningRoutines(running)
    }

    /// Read-only query bar placeholder when a routine is pinned:
    /// e.g. `09:00 실행 · 다음 내일 09:00` / `Ran 09:00 · Next tomorrow 09:00`.
    func routinePlaceholder(for routine: Action, now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) -> String {
        _ = routinesVersion
        _ = actionsVersion
        let g = RoutineSchedule.gregorianCalendar(from: calendar)
        if scheduler.isRunning(routine.id) {
            return L("Running…")
        }
        let state = routine.directory.map { scheduler.stateStore.loadState(for: $0) }
        let lastPart: String
        if let finished = state?.lastFinishedAt {
            lastPart = L("Ran %@", Self.relativeDateTime(finished, now: now, calendar: g))
        } else {
            lastPart = L("Not run yet")
        }
        let nextPart: String
        if let next = scheduler.nextRun(for: routine) {
            nextPart = Self.nextRunLabel(next, now: now, calendar: g)
        } else if routine.manifest.schedule != nil && !routine.isEnabled {
            nextPart = L("Paused")
        } else {
            nextPart = L("No schedule")
        }
        return lastPart + " · " + nextPart
    }

    static func relativeDateTime(_ date: Date, now: Date, calendar: Calendar) -> String {
        let g = RoutineSchedule.gregorianCalendar(from: calendar)
        let hm = timeString(date, calendar: g)
        if g.isDate(date, inSameDayAs: now) { return hm }
        return ActionMaker.formatDateHourMinute(date, calendar: g)
    }

    static func nextRunLabel(_ date: Date, now: Date, calendar: Calendar) -> String {
        let g = RoutineSchedule.gregorianCalendar(from: calendar)
        let hm = timeString(date, calendar: g)
        if g.isDate(date, inSameDayAs: now) {
            return L("Next %@", hm)
        }
        if let tomorrow = g.date(byAdding: .day, value: 1, to: now), g.isDate(date, inSameDayAs: tomorrow) {
            return L("Next tomorrow %@", hm)
        }
        return L("Next %@", ActionMaker.formatDateHourMinute(date, calendar: g))
    }

    private static func timeString(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    private func run(_ action: Action, input: String?) {
        suggestsAISettings = false
        usage.record(UsageStore.actionKey(action.name))
        if action.isRoutine {
            let started = Date()
            Task { [weak self] in
                guard let self else { return }
                let outcome = await self.scheduler.runNow(action)
                self.syncRoutineActivity()
                let latest = self.store.routine(id: action.id) ?? action
                self.state.routineFinished(latest, startedAt: started, outcome: outcome)
            }
            return
        }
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
            self.refreshFullDiskAccess()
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
            guard let self else { return }
            do {
                let result = try await maker.makeAndRun(
                    prompt: prompt,
                    mode: .auto,
                    autoRun: self.config.autoRunAfterMake,
                    stateStore: self.scheduler.stateStore,
                    stage: { [weak self] stage in
                        Task { @MainActor [weak self] in
                            self?.state.makeProgress(stage)
                            self?.panelDidChangeContent()
                        }
                    }
                )
                self.maker = nil
                self.busySince = nil
                if result.outcome != nil && !result.action.isRoutine {
                    self.usage.record(UsageStore.actionKey(result.action.name))
                }
                self.rememberModel(result.modelID)
                self.actionsChanged()
                let nextRun = result.action.isRoutine ? self.scheduler.nextRun(for: result.action) : nil
                let answer = ActionMaker.formattedAnswer(for: result, nextRun: nextRun)
                self.suggestsAISettings = result.retrySuggestsSettings
                self.state.makeCompleted(result, answer: answer, visible: self.isPanelVisible())
            } catch {
                self.maker = nil
                self.busySince = nil
                let failure = error as? AIError
                self.suggestsAISettings = failure?.suggestsSettings ?? false
                self.state.makeFailed(failure?.message ?? error.localizedDescription, visible: self.isPanelVisible())
            }
            self.panelDidChangeContent()
        }
    }

    // MARK: - Full Disk Access

    func refreshFullDiskAccess() {
        let now = FullDiskAccess.isGranted()
        if now != hasFullDiskAccess { hasFullDiskAccess = now }
    }

    /// Whether to offer the guide beside a result that says it lacked access.
    func needsFullDiskAccess(_ texts: [String], failed: Bool) -> Bool {
        !hasFullDiskAccess && FullDiskAccess.isBlamed(in: texts, failed: failed)
    }

    /// The same for what the launcher is showing.
    var outputNeedsFullDiskAccess: Bool {
        guard let output = state.output else { return false }
        return needsFullDiskAccess([output.lines.suffix(50).joined(separator: "\n"), output.error ?? ""],
                                   failed: output.error != nil)
    }

    /// Runs the routine that was stopped, showing it in Settings. One that
    /// was paused starts its schedule if the run succeeds, as after `make`.
    func runAfterFullDiskAccess(_ routine: Action) {
        guard let current = store.routine(id: routine.id) else { return }
        openRoutineSettings(current.id)
        usage.record(UsageStore.actionKey(current.name))
        Task { [weak self] in
            guard let self else { return }
            let outcome = await self.scheduler.runNow(current)
            guard outcome.kind == .success, !FullDiskAccess.isBlamed(for: outcome),
                  let latest = self.store.routine(id: current.id),
                  latest.manifest.schedule != nil, !latest.isEnabled else { return }
            var m = latest.manifest
            m.enabled = nil
            try? self.store.update(latest, with: m)
            self.actionsChanged()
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
        if c.aiProvider != config.aiProvider {
            providerActionOffer.cancel()
        }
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
        scheduler.recalculate()
        actionsVersion += 1
        state.updateFirstScreen(actions: usage.sortedActions(store.actions.filter(\.isEnabled)), tabAction: defaultAction)
        if let pinned = state.pinned, !pinned.isMake {
            if let updated = store.item(id: pinned.id), updated.isRoutine || updated.isEnabled {
                state.actionUpdated(updated)
            } else {
                state.actionRemoved(pinned)
            }
        }
        if case .added(let p, _) = providerActionOffer.status, !store.isNameTaken(p.displayName) {
            providerActionOffer.clearAdded()
        }
        state.refresh()
        consumeVisibleAlertIfNeeded()
    }
}

/// Manages generating the suggested AI provider action from Settings → AI.
/// Owned by LauncherController so work continues across tab switches and
/// window closes; cancellation invalidates any in-flight result.
@MainActor
final class ProviderActionOffer: ObservableObject {
    enum Status: Equatable {
        case idle
        case making(AIProvider, ActionMaker.Stage)
        case added(AIProvider, String)
        case failed(AIProvider, String)
    }

    @Published private(set) var status: Status = .idle

    private var maker: ActionMaker?
    private var task: Task<Void, Never>?
    private var generation = 0

    var isBusy: Bool {
        if case .making = status { return true }
        return false
    }

    func start(controller: LauncherController) {
        guard !isBusy, let provider = controller.config.aiProvider else { return }
        generation += 1
        let token = generation
        let maker = ActionMaker(store: controller.store, config: controller.config)
        self.maker = maker
        status = .making(provider, .generating)
        task = Task { [weak self, weak controller] in
            do {
                let result = try await maker.makeProviderAction { stage in
                    Task { @MainActor [weak self] in
                        guard let self, self.generation == token, self.isBusy else { return }
                        self.status = .making(provider, stage)
                    }
                }
                guard let self, self.generation == token else { return }
                self.maker = nil
                self.task = nil
                controller?.rememberModel(result.modelID)
                controller?.actionsChanged()
                self.status = .added(provider, result.action.name)
            } catch {
                guard let self, self.generation == token else { return }
                self.maker = nil
                self.task = nil
                if (error as? AIError) == .cancelled {
                    self.status = .idle
                } else {
                    let message = (error as? AIError)?.message ?? error.localizedDescription
                    self.status = .failed(provider, message)
                }
            }
        }
    }

    func cancel() {
        generation += 1
        let currentMaker = maker
        let currentTask = task
        maker = nil
        task = nil
        status = .idle
        currentMaker?.cancel()
        currentTask?.cancel()
    }

    func clearAdded() {
        if case .added = status { status = .idle }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

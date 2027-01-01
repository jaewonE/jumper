import Foundation

/// A row in the result list.
enum ResultItem: Equatable {
    case app(AppEntry)
    case action(Action)
    /// "Search the web for …", always last.
    case web(String)

    var action: Action? {
        if case .action(let a) = self { return a }
        return nil
    }
}

/// What the output area shows.
struct OutputContent: Equatable {
    /// Claude's final answer after `make`.
    var answer: String?
    /// Copyable output lines.
    var lines: [String] = []
    /// An error message, with stderr if there was any.
    var error: String?
    /// Grey status shown when a routine has no output or has never run.
    var emptyMessage: String? = nil
}

/// Keys the state machine reacts to. Plain typing arrives as `setQuery`;
/// Backspace only arrives here when the field is already empty.
enum LauncherKey: Equatable {
    case enter, commandEnter, tab, up, down, left, right, backspaceOnEmpty, escape
    case copyAll
}

/// Which control on the empty first screen holds the keyboard selection.
/// Text focus always stays in the query field; this only moves the selection highlight.
enum FirstScreenFocus: Equatable {
    case input
    case alert
    case action(Int)
    case app(Int)
}

/// Snapshot of what the first screen is currently showing, kept in state so
/// keyboard navigation stays UI-free and fully testable.
struct FirstScreenContext: Equatable {
    var alert: RoutineAlert? = nil
    var actions: [Action] = []
    var apps: [AppEntry] = []
    var showsAppGrid: Bool = true
    var gridColumns: Int = 6
    /// What Tab pins (Settings → Actions → Default action).
    var tabAction: Action = .make

    var visibleApps: [AppEntry] { showsAppGrid ? apps : [] }
}

/// A routine run shown as a chip above the footer. Routines run beside the
/// launcher's screens, so they are never a `LauncherState.Phase`.
struct RoutineActivity: Equatable, Identifiable {
    enum Status: Equatable { case running, succeeded, failed }

    let routine: Action
    let startedAt: Date
    var status: Status = .running

    var id: String { routine.id }
}

/// Things the state asks the app to do.
enum LauncherEffect: Equatable {
    case openApp(AppEntry)
    case webSearch(String)
    case run(Action, input: String?)
    case openRoutine(Action)
    case openAlert(RoutineAlert)
    case dismissAlert(RoutineAlert)
    case make(prompt: String)
    case cancel
    case close
    case copy(String)
}

/// The launcher's screens and key table (DESIGN 4), with no UI in it.
struct LauncherState {
    enum Phase: Equatable {
        case search
        /// After Tab found several actions.
        case candidates
        case pinned
        case running
        case making(ActionMaker.Stage)
        case output
    }

    private(set) var query = ""
    private(set) var pinned: Action?
    private(set) var phase: Phase = .search
    private(set) var results: [ResultItem] = []
    private(set) var selection = 0
    /// The selection was moved with the arrow keys.
    private(set) var selectionChosen = false
    private(set) var output: OutputContent?
    private(set) var outputSelection: Int?
    /// A copy just happened; the view shows "Copied".
    private(set) var copied = false
    /// After `make` finishes the window stays up over whatever the new
    /// action opened, until a click outside or Esc.
    private(set) var stickyAfterMake = false
    /// Output arrived while the window was hidden; shown once on next open.
    private(set) var unseenOutput = false
    /// Current keyboard selection on the empty first screen.
    private(set) var focus: FirstScreenFocus = .input
    /// Alert, action strip and app grid shown on the first screen.
    private(set) var firstScreen = FirstScreenContext()
    /// True once the current `firstScreen.alert` has actually appeared on screen.
    private(set) var alertConsumed = false

    /// Routines running now, and reruns from the launcher that ended and
    /// whose result has not been opened yet.
    private(set) var routineActivity: [RoutineActivity] = []

    /// Last selected action chip index, restored when moving up from the grid's first row.
    private var lastActionIndex = 0
    /// Claude's answer, held while the new action runs.
    private var pendingAnswer: String?
    private var runningFromMake = false

    let search: (String) -> [ResultItem]
    let actions: () -> [Action]

    init(search: @escaping (String) -> [ResultItem], actions: @escaping () -> [Action]) {
        self.search = search
        self.actions = actions
    }

    var selectedItem: ResultItem? {
        results.indices.contains(selection) ? results[selection] : nil
    }

    var isBusy: Bool {
        switch phase {
        case .running, .making: return true
        default: return false
        }
    }

    /// True when the query bar does not accept typed characters (busy, or viewing a routine).
    var isFieldReadOnly: Bool {
        isBusy || pinned?.isRoutine == true
    }

    /// True when the text insertion cursor should be hidden (read-only field, or
    /// keyboard selection is on the alert, action strip, or app grid below the input).
    var isCursorHidden: Bool {
        isFieldReadOnly || (showsFirstScreen && focus != .input)
    }

    /// The empty first screen (no query, nothing pinned, not busy, no output).
    var showsFirstScreen: Bool {
        phase == .search && pinned == nil && query.isEmpty && output == nil
    }

    /// The "F3 Settings" hint in the footer: only on the first screen,
    /// before anything is typed. Composing text counts as typed, since the
    /// query follows the field's marked text.
    var showsSettingsHint: Bool {
        showsFirstScreen
    }

    /// The all-apps grid on the empty first screen. Shares the same rules
    /// as the settings hint; the user preference is checked by the view.
    var showsAppGrid: Bool {
        showsFirstScreen
    }

    /// Alert banner currently visible on screen:
    /// - Failures show on the first screen and during search, hidden when pinned/running/making/output.
    /// - Successes show only on the empty first screen and vanish permanently once typed.
    var visibleAlert: RoutineAlert? {
        guard let alert = firstScreen.alert else { return nil }
        switch alert.kind {
        case .failure:
            return (phase == .search || phase == .candidates) && pinned == nil ? alert : nil
        case .success:
            return showsFirstScreen ? alert : nil
        }
    }

    /// Whether losing focus should leave the window up.
    var keepsWindowOpen: Bool {
        if case .making = phase { return true }
        return runningFromMake || stickyAfterMake
    }

    // MARK: - Routine activity

    func isRoutineRunning(_ id: String) -> Bool {
        routineActivity.contains { $0.id == id && $0.status == .running }
    }

    /// Replaces the running routines, keeping finished ones that did not start again.
    mutating func setRunningRoutines(_ running: [RoutineActivity]) {
        let ids = Set(running.map(\.id))
        let finished = routineActivity.filter { $0.status != .running && !ids.contains($0.id) }
        let next = finished + running
        if next != routineActivity { routineActivity = next }
    }

    /// A rerun from the launcher ended: its chip stays to open the result.
    /// A cancelled one leaves nothing behind.
    mutating func routineFinished(_ routine: Action, startedAt: Date, outcome: ActionOutcome) {
        guard !isRoutineRunning(routine.id) else { return }
        routineActivity.removeAll { $0.id == routine.id }
        let status: RoutineActivity.Status
        switch outcome.kind {
        case .cancelled: return
        case .success: status = .succeeded
        case .failure: status = .failed
        }
        routineActivity.append(RoutineActivity(routine: routine, startedAt: startedAt, status: status))
    }

    /// Opens a routine's last result, or does nothing while it is running
    /// or while an action or `make` has the launcher.
    mutating func openRoutine(_ routine: Action) -> [LauncherEffect] {
        guard !isBusy, !isRoutineRunning(routine.id) else { return [] }
        pin(routine)
        return [.openRoutine(routine)]
    }

    // MARK: - First screen data

    /// Updates the alert, action strip, and app grid snapshot. If the currently
    /// focused item no longer exists, returns focus to `.input`.
    mutating func updateFirstScreen(
        alert: RoutineAlert? = nil,
        keepAlert: Bool = true,
        actions: [Action]? = nil,
        apps: [AppEntry]? = nil,
        showsAppGrid: Bool? = nil,
        gridColumns: Int? = nil,
        tabAction: Action? = nil
    ) {
        if !keepAlert {
            firstScreen.alert = alert
            alertConsumed = false
        }
        if let actions { firstScreen.actions = actions }
        if let apps { firstScreen.apps = apps }
        if let showsAppGrid { firstScreen.showsAppGrid = showsAppGrid }
        if let tabAction { firstScreen.tabAction = tabAction }
        if let gridColumns { firstScreen.gridColumns = max(1, gridColumns) }
        clampFocus()
    }

    /// Sets the alert snapshot once when the panel opens.
    mutating func setAlert(_ alert: RoutineAlert?) {
        firstScreen.alert = alert
        alertConsumed = false
        clampFocus()
    }

    /// Marks the currently visible alert as presented to the user (once per snapshot)
    /// and returns the success snapshots that should now be consumed.
    mutating func consumeVisibleAlertIfNeeded() -> [RoutineAlert.SuccessSnapshot] {
        guard !alertConsumed, let alert = visibleAlert else { return [] }
        alertConsumed = true
        return alert.consumedSuccesses
    }

    /// Dismisses the currently shown alert (e.g. clicking X).
    mutating func dismissAlert() -> [LauncherEffect] {
        guard let alert = firstScreen.alert else { return [] }
        firstScreen.alert = nil
        if focus == .alert { focus = .input }
        return alert.kind == .failure ? [.dismissAlert(alert)] : []
    }

    /// Activates an action from the first-screen action strip using the same
    /// path as activating a search result.
    mutating func activateFirstScreenAction(_ action: Action) -> [LauncherEffect] {
        focus = .input
        return activate(.action(action))
    }

    /// Opens the currently shown alert (clicking the alert body).
    mutating func openAlert() -> [LauncherEffect] {
        guard let alert = firstScreen.alert else { return [] }
        focus = .input
        if alert.kind == .success {
            alertConsumed = true
            firstScreen.alert = nil
        }
        return [.openAlert(alert)]
    }

    private mutating func clampFocus() {
        if firstScreen.actions.isEmpty {
            lastActionIndex = 0
        } else {
            lastActionIndex = min(lastActionIndex, firstScreen.actions.count - 1)
        }
        switch focus {
        case .input:
            break
        case .alert:
            if visibleAlert == nil { focus = .input }
        case .action(let i):
            if !firstScreen.actions.indices.contains(i) { focus = .input }
        case .app(let i):
            if !firstScreen.visibleApps.indices.contains(i) { focus = .input }
        }
    }

    // MARK: - Typing

    mutating func setQuery(_ text: String) {
        // While a run or `make` is going, the field is read-only.
        guard text != query, !isBusy else { return }
        query = text
        copied = false
        stickyAfterMake = false
        focus = .input
        if !text.isEmpty, alertConsumed, firstScreen.alert?.kind == .success {
            // Success alert disappears permanently once the user starts typing after seeing it.
            firstScreen.alert = nil
        }
        if pinned != nil {
            if phase == .output { clearOutput() }
            return
        }
        refreshResults()
    }

    /// The app list or actions changed underneath.
    mutating func refresh() {
        if pinned == nil && !isBusy { refreshResults(keepSelection: true) }
    }

    private mutating func refreshResults(keepSelection: Bool = false) {
        let previous = selectedItem
        phase = .search
        results = query.trimmingCharacters(in: .whitespaces).isEmpty ? [] : search(query)
        if keepSelection, let previous, let i = results.firstIndex(of: previous) {
            selection = i
        } else {
            selection = 0
            selectionChosen = false
        }
    }

    /// Maps a directional arrow command to a `LauncherKey`, or nil when the text
    /// field should handle it itself (during Hangul composition, or horizontal
    /// arrows while focus is in the text input).
    func directionalKey(_ direction: LauncherKey, composing: Bool) -> LauncherKey? {
        guard !composing else { return nil }
        switch direction {
        case .up, .down:
            return direction
        case .left, .right:
            return (showsFirstScreen && focus != .input) ? direction : nil
        default:
            return nil
        }
    }

    // MARK: - Keys

    mutating func handle(_ key: LauncherKey) -> [LauncherEffect] {
        copied = false
        if key != .escape { stickyAfterMake = false }
        switch phase {
        case .search, .candidates: return handleSearch(key)
        case .pinned: return handlePinned(key)
        case .running, .making: return key == .escape ? [.cancel] : []
        case .output: return handleOutput(key)
        }
    }

    private mutating func handleSearch(_ key: LauncherKey) -> [LauncherEffect] {
        if showsFirstScreen {
            return handleFirstScreen(key)
        }
        switch key {
        case .enter:
            guard let item = selectedItem else { return [] }
            return activate(item)
        case .commandEnter:
            let q = query.trimmingCharacters(in: .whitespaces)
            return q.isEmpty ? [] : [.webSearch(q), .close]
        case .tab:
            return tab()
        case .up: moveSelection(-1); return []
        case .down: moveSelection(1); return []
        case .left, .right: return []
        case .escape:
            if query.isEmpty { return [.close] }
            setQuery("")
            return []
        case .backspaceOnEmpty, .copyAll:
            return []
        }
    }

    private mutating func handleFirstScreen(_ key: LauncherKey) -> [LauncherEffect] {
        let hasAlert = visibleAlert != nil
        let actions = firstScreen.actions
        let apps = firstScreen.visibleApps
        let cols = max(1, firstScreen.gridColumns)

        switch key {
        case .tab:
            // Tab from anywhere on the first screen pins the default action.
            pin(firstScreen.tabAction)
            return []
        case .escape:
            if focus != .input {
                focus = .input
                return []
            }
            return [.close]
        case .down:
            switch focus {
            case .input:
                if hasAlert {
                    focus = .alert
                } else if !actions.isEmpty {
                    focus = .action(0)
                    lastActionIndex = 0
                } else if !apps.isEmpty {
                    focus = .app(0)
                }
            case .alert:
                if !actions.isEmpty {
                    focus = .action(0)
                    lastActionIndex = 0
                } else if !apps.isEmpty {
                    focus = .app(0)
                }
            case .action:
                if !apps.isEmpty {
                    focus = .app(0)
                }
            case .app(let i):
                guard !apps.isEmpty else { focus = .input; return [] }
                let row = i / cols
                let lastRow = (apps.count - 1) / cols
                if row < lastRow {
                    focus = .app(min(i + cols, apps.count - 1))
                }
            }
            return []
        case .up:
            switch focus {
            case .input:
                break
            case .alert:
                focus = .input
            case .action:
                focus = hasAlert ? .alert : .input
            case .app(let i):
                let row = i / cols
                if row > 0 {
                    focus = .app(i - cols)
                } else if !actions.isEmpty {
                    let target = min(lastActionIndex, actions.count - 1)
                    focus = .action(target)
                } else if hasAlert {
                    focus = .alert
                } else {
                    focus = .input
                }
            }
            return []
        case .left:
            switch focus {
            case .action(let i) where i > 0:
                focus = .action(i - 1)
                lastActionIndex = i - 1
            case .app(let i) where i % cols > 0:
                focus = .app(i - 1)
            default:
                break
            }
            return []
        case .right:
            switch focus {
            case .action(let i) where i + 1 < actions.count:
                focus = .action(i + 1)
                lastActionIndex = i + 1
            case .app(let i) where (i % cols) + 1 < cols && i + 1 < apps.count:
                focus = .app(i + 1)
            default:
                break
            }
            return []
        case .enter:
            switch focus {
            case .input:
                return []
            case .alert:
                return openAlert()
            case .action(let i) where actions.indices.contains(i):
                return activateFirstScreenAction(actions[i])
            case .app(let i) where apps.indices.contains(i):
                focus = .input
                return [.openApp(apps[i]), .close]
            default:
                focus = .input
                return []
            }
        case .backspaceOnEmpty:
            if focus == .alert {
                return dismissAlert()
            }
            return []
        case .commandEnter, .copyAll:
            return []
        }
    }

    private mutating func activate(_ item: ResultItem) -> [LauncherEffect] {
        switch item {
        case .app(let app):
            return [.openApp(app), .close]
        case .web(let q):
            return [.webSearch(q), .close]
        case .action(let action):
            if action.isRoutine { return openRoutine(action) }
            // From the list an action runs at once with no input, unless it
            // cannot run without one.
            if action.isMake || action.manifest.input == .required {
                pin(action)
                return []
            }
            return startRun(action, input: nil)
        }
    }

    private mutating func tab() -> [LauncherEffect] {
        let highlighted = selectedItem?.action
        let resolution = ActionResolver.resolve(
            query: query,
            actions: actions(),
            chosen: selectionChosen ? highlighted : nil,
            highlighted: highlighted
        )
        switch resolution {
        case .pin(let a):
            if a.isRoutine { return openRoutine(a) }
            pin(a)
        case .complete(let text, let candidates):
            query = text
            showCandidates(candidates)
        case .list(let candidates):
            showCandidates(candidates)
        case .none:
            break
        }
        return []
    }

    private mutating func showCandidates(_ candidates: [Action]) {
        var list = search(query)
        // Every candidate is listed even if the ranker would drop it.
        for a in candidates.reversed() where !list.contains(.action(a)) {
            list.insert(.action(a), at: 0)
        }
        results = list
        phase = .candidates
        selection = results.firstIndex { item in candidates.contains { item == .action($0) } } ?? 0
        selectionChosen = false
    }

    private mutating func moveSelection(_ delta: Int) {
        guard !results.isEmpty else { return }
        selection = min(max(0, selection + delta), results.count - 1)
        selectionChosen = true
    }

    mutating func select(_ index: Int) {
        guard results.indices.contains(index) else { return }
        selection = index
        selectionChosen = true
    }

    mutating func pin(_ action: Action) {
        pinned = action
        phase = .pinned
        query = ""
        results = []
        selection = 0
        selectionChosen = false
        focus = .input
        lastActionIndex = 0
        output = nil
        outputSelection = nil
    }

    private mutating func unpin(restoringName: Bool) {
        let name = pinned?.name ?? ""
        pinned = nil
        output = nil
        outputSelection = nil
        focus = .input
        lastActionIndex = 0
        query = restoringName ? name : ""
        refreshResults()
    }

    private mutating func handlePinned(_ key: LauncherKey) -> [LauncherEffect] {
        guard let action = pinned else { return [] }
        switch key {
        case .enter:
            return enterOnPinned(action)
        case .backspaceOnEmpty:
            unpin(restoringName: true)
            return []
        case .escape:
            unpin(restoringName: false)
            return []
        default:
            return []
        }
    }

    private mutating func enterOnPinned(_ action: Action) -> [LauncherEffect] {
        let input = query
        if action.isMake {
            let prompt = input.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !prompt.isEmpty else { return [] }
            phase = .making(.generating)
            output = nil
            return [.make(prompt: prompt)]
        }
        if action.manifest.input == .required && input.trimmingCharacters(in: .whitespaces).isEmpty {
            return []
        }
        return startRun(action, input: input.isEmpty ? nil : input)
    }

    private mutating func startRun(_ action: Action, input: String?) -> [LauncherEffect] {
        if pinned?.id != action.id {
            // Run from the list: the action takes the field over, as if pinned.
            pinned = action
            query = ""
            results = []
        }
        phase = .running
        output = nil
        outputSelection = nil
        return [.run(action, input: input)]
    }

    private mutating func handleOutput(_ key: LauncherKey) -> [LauncherEffect] {
        guard let action = pinned else { return [] }
        let lines = output?.lines ?? []
        switch key {
        case .enter:
            if let i = outputSelection, lines.indices.contains(i) {
                copied = true
                return [.copy(lines[i])]
            }
            if action.isRoutine { return [] }
            clearOutput()
            return enterOnPinned(action)
        case .commandEnter:
            guard action.isRoutine, !isRoutineRunning(action.id) else { return [] }
            // It runs beside the launcher, which goes back to the first screen.
            unpin(restoringName: false)
            return [.run(action, input: nil)]
        case .up:
            if let i = outputSelection { outputSelection = max(0, i - 1) }
            return []
        case .down:
            if let i = outputSelection { outputSelection = min(lines.count - 1, i + 1) }
            else if !lines.isEmpty { outputSelection = 0 }
            return []
        case .copyAll:
            guard !lines.isEmpty else { return [] }
            copied = true
            return [.copy(lines.joined(separator: "\n"))]
        case .escape:
            stickyAfterMake = false
            if action.isRoutine {
                unpin(restoringName: false)
                return []
            }
            clearOutput()
            return []
        case .backspaceOnEmpty:
            if action.isRoutine {
                stickyAfterMake = false
                unpin(restoringName: true)
                return []
            }
            clearOutput()
            return []
        case .tab, .left, .right:
            return []
        }
    }

    private mutating func clearOutput() {
        output = nil
        outputSelection = nil
        phase = pinned == nil ? .search : .pinned
    }

    mutating func selectOutputLine(_ index: Int) {
        guard let lines = output?.lines, lines.indices.contains(index) else { return }
        outputSelection = index
        copied = true
    }

    // MARK: - Results from the app

    /// A run ended. Returns `.close` when the window should go away: a clean
    /// exit with nothing printed, unless the run came from `make`.
    mutating func runFinished(_ action: Action, outcome: ActionOutcome, visible: Bool = true) -> [LauncherEffect] {
        let fromMake = runningFromMake
        runningFromMake = false
        let answer = pendingAnswer
        pendingAnswer = nil
        pinned = pinned ?? action

        switch outcome.kind {
        case .cancelled:
            if fromMake {
                show(OutputContent(answer: answer, lines: [], error: L("Cancelled.")), visible: visible)
                stickyAfterMake = true
            } else {
                phase = .pinned
            }
            return []
        case .success:
            let lines = outcome.lines
            if lines.isEmpty && !fromMake {
                // Done, nothing to show.
                reset()
                return [.close]
            }
            show(OutputContent(answer: answer, lines: lines, error: nil), visible: visible)
        case .failure(let message):
            let stderr = outcome.errorOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            let error = stderr.isEmpty ? message : stderr + "\n" + message
            show(OutputContent(answer: answer, lines: outcome.lines, error: error), visible: visible)
        }
        if fromMake { stickyAfterMake = true }
        return []
    }

    /// Shows a routine's saved output (or empty/never-run grey placeholder).
    mutating func showRoutineOutput(_ routine: Action, saved: RoutineOutput?, visible: Bool = true) {
        routineActivity.removeAll { $0.id == routine.id && $0.status != .running }
        pinned = routine
        query = ""
        results = []
        selection = 0
        selectionChosen = false
        guard let saved else {
            show(OutputContent(emptyMessage: L("Not run yet.")), visible: visible)
            return
        }
        let lines = ActionOutcome.lines(of: saved.stdout)
        if saved.succeeded {
            if lines.isEmpty {
                show(OutputContent(emptyMessage: L("No output.")), visible: visible)
            } else {
                show(OutputContent(lines: lines), visible: visible)
            }
        } else {
            let stderr = saved.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            let base = saved.error ?? L("Exited with an error.")
            let error = stderr.isEmpty ? base : stderr + "\n" + base
            show(OutputContent(lines: lines, error: error), visible: visible)
        }
    }

    /// Completes `make` + optional first run / retry in one step.
    mutating func makeCompleted(_ result: ActionMaker.RunResult, answer: String, visible: Bool = true) {
        pinned = result.action
        query = ""
        results = []
        runningFromMake = false
        pendingAnswer = nil
        stickyAfterMake = true

        guard let outcome = result.outcome else {
            show(OutputContent(answer: answer), visible: visible)
            return
        }
        switch outcome.kind {
        case .cancelled:
            show(OutputContent(answer: answer, lines: [], error: L("Cancelled.")), visible: visible)
        case .success:
            let lines = outcome.lines
            let empty = (result.action.isRoutine && lines.isEmpty) ? L("No output.") : nil
            show(OutputContent(answer: answer, lines: lines, error: nil, emptyMessage: empty), visible: visible)
        case .failure(let message):
            let stderr = outcome.errorOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            var error = stderr.isEmpty ? message : stderr + "\n" + message
            if let note = result.retryNote, !note.isEmpty {
                error += "\n" + note
            }
            show(OutputContent(answer: answer, lines: outcome.lines, error: error), visible: visible)
        }
    }

    mutating func makeProgress(_ stage: ActionMaker.Stage) {
        if case .making = phase { phase = .making(stage) }
    }

    /// `make` registered `action`. Runs it at once (without input) unless
    /// auto-run is off or the action needs input.
    mutating func makeFinished(_ action: Action, answer: String, autoRun: Bool, visible: Bool = true) -> [LauncherEffect] {
        pinned = action
        query = ""
        results = []
        if autoRun && action.manifest.input != .required {
            pendingAnswer = answer
            runningFromMake = true
            phase = .running
            return [.run(action, input: nil)]
        }
        show(OutputContent(answer: answer), visible: visible)
        stickyAfterMake = true
        return []
    }

    /// `make` failed: the prompt stays in the field for another try.
    mutating func makeFailed(_ message: String, visible: Bool = true) {
        show(OutputContent(error: message), visible: visible)
        stickyAfterMake = true
    }

    private mutating func show(_ content: OutputContent, visible: Bool) {
        output = content
        outputSelection = content.lines.isEmpty ? nil : 0
        phase = .output
        if !visible { unseenOutput = true }
    }

    /// The action was deleted.
    mutating func actionRemoved(_ action: Action) {
        routineActivity.removeAll { $0.id == action.id }
        if pinned?.id == action.id { reset() }
        else { refresh() }
    }

    /// A pinned action was edited elsewhere.
    mutating func actionUpdated(_ action: Action) {
        if pinned?.id == action.id { pinned = action }
    }

    mutating func reset() {
        pinned = nil
        output = nil
        outputSelection = nil
        pendingAnswer = nil
        runningFromMake = false
        stickyAfterMake = false
        unseenOutput = false
        focus = .input
        lastActionIndex = 0
        query = ""
        results = []
        selection = 0
        selectionChosen = false
        phase = .search
    }

    /// The window is about to open. Work in progress and output that
    /// arrived while hidden are kept; anything else starts over, keeping
    /// a plain search's text so it can be selected and retyped.
    mutating func prepareForShow() {
        focus = .input
        lastActionIndex = 0
        if isBusy { return }
        if unseenOutput { unseenOutput = false; return }
        if phase == .search || phase == .candidates {
            let q = query
            reset()
            query = q
            refreshResults()
        } else {
            reset()
        }
    }

    /// The window closed.
    mutating func didHide() {
        stickyAfterMake = false
        copied = false
        // Finished chips were on screen; those that end while hidden show next time.
        routineActivity.removeAll { $0.status != .running }
    }
}

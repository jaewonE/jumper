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
}

/// Keys the state machine reacts to. Plain typing arrives as `setQuery`;
/// Backspace only arrives here when the field is already empty.
enum LauncherKey: Equatable {
    case enter, commandEnter, tab, up, down, backspaceOnEmpty, escape
    case copyAll, openCode, deleteAction
}

/// Things the state asks the app to do.
enum LauncherEffect: Equatable {
    case openApp(AppEntry)
    case webSearch(String)
    case run(Action, input: String?)
    case make(prompt: String)
    case cancel
    case close
    case copy(String)
    case openCode(Action)
    case deleteAction(Action)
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

    /// The "F3 Settings" hint in the footer: only on the first screen,
    /// before anything is typed. Composing text counts as typed, since the
    /// query follows the field's marked text.
    var showsSettingsHint: Bool {
        phase == .search && pinned == nil && query.isEmpty && output == nil
    }

    /// Whether losing focus should leave the window up.
    var keepsWindowOpen: Bool {
        if case .making = phase { return true }
        return runningFromMake || stickyAfterMake
    }

    // MARK: - Typing

    mutating func setQuery(_ text: String) {
        // While a run or `make` is going, the field is read-only.
        guard text != query, !isBusy else { return }
        query = text
        copied = false
        stickyAfterMake = false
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
        case .escape:
            if query.isEmpty { return [.close] }
            setQuery("")
            return []
        case .backspaceOnEmpty, .copyAll, .openCode, .deleteAction:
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
        output = nil
        outputSelection = nil
    }

    private mutating func unpin(restoringName: Bool) {
        let name = pinned?.name ?? ""
        pinned = nil
        output = nil
        outputSelection = nil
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
        case .openCode:
            return action.isMake ? [] : [.openCode(action)]
        case .deleteAction:
            return action.isMake ? [] : [.deleteAction(action)]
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
            clearOutput()
            return enterOnPinned(action)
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
            clearOutput()
            return []
        case .backspaceOnEmpty:
            clearOutput()
            return []
        case .openCode:
            return action.isMake ? [] : [.openCode(action)]
        case .deleteAction:
            return action.isMake ? [] : [.deleteAction(action)]
        case .tab, .commandEnter:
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
    }
}

import AppKit
import SwiftUI

/// The launcher window's content: the query bar on top, then whatever the
/// current screen has (results, progress, output), then key hints.
struct LauncherView: View {
    @ObservedObject var controller: LauncherController

    var body: some View {
        let state = controller.state!
        VStack(spacing: 0) {
            QueryBar(controller: controller, state: state)
            middle(state)
            if !state.routineActivity.isEmpty {
                SeparatorLine()
                RoutineActivityStrip(controller: controller, activity: state.routineActivity)
            }
            HintFooter(controller: controller, state: state)
        }
        .frame(width: Metrics.panelWidth)
        .fixedSize(horizontal: false, vertical: true)
        .onPanelGlass()
    }

    @ViewBuilder
    private func middle(_ state: LauncherState) -> some View {
        switch state.phase {
        case .search, .candidates, .pinned:
            if !state.results.isEmpty {
                SeparatorLine()
                if let alert = state.visibleAlert {
                    AlertBanner(
                        alert: alert,
                        selected: false,
                        onOpen: { controller.clickAlertBody() },
                        onDismiss: { controller.clickAlertDismiss() }
                    )
                    .padding(.top, Metrics.gutter)
                }
                let alertOverhead: CGFloat = state.visibleAlert != nil ? (Metrics.alertHeight + Metrics.gutter) : 0
                ResultList(
                    controller: controller,
                    state: state,
                    maxHeight: max(Metrics.listHeight(rows: 2, rowHeight: Metrics.resultRow),
                                   min(Metrics.resultListLimit, controller.bodyHeight - alertOverhead))
                )
            } else if state.showsFirstScreen && FirstScreen.hasContent(for: state) {
                SeparatorLine()
                FirstScreen(controller: controller, state: state)
            }
        case .running:
            // Quick runs are over before this would show (150 ms).
            if controller.showsRunningStatus {
                SeparatorLine()
                ProgressLine(text: L("Running…"), since: controller.busySince)
            }
        case .making(let stage):
            SeparatorLine()
            ProgressLine(text: stage.label, detail: stage.detail, since: controller.busySince)
        case .output:
            if let output = state.output {
                SeparatorLine()
                OutputPane(output: output, selected: state.outputSelection,
                           maxHeight: controller.bodyHeight,
                           onCopy: { controller.copyOutputLine($0) },
                           onOpenSettings: controller.suggestsAISettings ? { controller.openAISettings() } : nil,
                           onAllowAccess: controller.outputNeedsFullDiskAccess ? {
                               controller.openFullDiskAccessGuide(state.pinned?.isRoutine == true ? state.pinned?.id : nil)
                           } : nil)
            }
        }
    }
}

extension ActionMaker.Stage {
    var label: String {
        switch self {
        case .generating: return L("Making…")
        case .checking: return L("Checking the code…")
        case .retrying: return L("Fixing the code…")
        case .registering: return L("Saving…")
        case .running: return L("Running…")
        case .fixingRuntime: return L("Fixing a runtime error… (retry 1/1)")
        case .runningRetry: return L("Running again…")
        }
    }

    var detail: String? {
        if case .fixingRuntime(let errorLine) = self, !errorLine.isEmpty {
            return errorLine
        }
        return nil
    }
}

// MARK: - Query bar

private struct QueryBar: View {
    @ObservedObject var controller: LauncherController
    let state: LauncherState

    /// What the empty field says, which depends on the pinned action or routine.
    private var prompt: String {
        guard let action = state.pinned else { return L("Search apps, actions, and routines") }
        if action.isMake { return L("Describe an action or routine to make…") }
        if action.isRoutine { return controller.routinePlaceholder(for: action) }
        return [ActionManifest.Input.none: L("Press Enter to run"),
                .optional: L("Input (optional)…"),
                .required: L("Input…")][action.manifest.input]!
    }

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let action = state.pinned {
                    PinnedChip(action: action)
                } else {
                    Image(systemName: "magnifyingglass")
                        .accessibilityHidden(true)
                        .foregroundStyle(.tertiary)
                        .font(.system(size: 20, weight: .medium))
                }
            }
            .allowsHitTesting(false)
            ZStack(alignment: .leading) {
                // The placeholder is drawn here, not by the field, so it
                // changes with the pinned action at once and can use the
                // brighter dark colour. Text being composed counts as text.
                Text(prompt)
                    .font(.system(size: 18))
                    .lineLimit(1)
                    .foregroundStyle(Color(nsColor: Tint.placeholder))
                    .padding(.leading, 2)
                    .opacity(state.query.isEmpty ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                QueryField(controller: controller, placeholder: prompt)
                // With no text to select, the field moves the window too.
                if state.query.isEmpty {
                    WindowDragArea(onPress: { controller.refocusQuery() })
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 20)
        .frame(height: Metrics.barHeight)
        .background(WindowDragArea())
    }
}

/// The pinned action or routine chip where the magnifying glass was.
struct PinnedChip: View {
    let action: Action
    var showMissingWarning: Bool = false

    var body: some View {
        let tint = Tint.icon(for: action)
        if action.isRoutine {
            HStack(spacing: 6) {
                RoutineRing(action: action, size: 20)
                Text(action.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
            }
            .padding(.leading, 4)
            .padding(.trailing, 11)
            .frame(height: 28)
            .overlay(Capsule().strokeBorder(tint.opacity(0.55), lineWidth: 1))
            .fixedSize()
        } else {
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            HStack(spacing: 5) {
                Image(systemName: SymbolName.forAction(action))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                Text(action.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                if showMissingWarning && !action.entryExists {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                        .help(L("The script is missing."))
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(shape.fill(tint.opacity(ActionColor.tileAlpha)))
            .overlay(shape.strokeBorder(tint.opacity(0.35), lineWidth: 0.5))
            .fixedSize()
        }
    }
}

/// A routine's icon inside a broken ring indicating repetition.
struct RoutineRing: View {
    let action: Action
    var size: CGFloat = 24

    var body: some View {
        let tint = Tint.icon(for: action)
        ZStack {
            Circle()
                .trim(from: 0.06, to: 0.94)
                .stroke(tint, style: StrokeStyle(lineWidth: size / 14, lineCap: .round))
                .rotationEffect(.degrees(-45))
            Image(systemName: SymbolName.forAction(action))
                .resizable()
                .scaledToFit()
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size * 0.48, height: size * 0.48)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct TightLabel: LabelStyle {
    var spacing: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: spacing) {
            configuration.icon
            configuration.title
        }
    }
}

/// The symbol drawn for an action: its own if this Mac has it.
enum SymbolName {
    private static let lock = NSLock()
    private static var cache: [String: Bool] = [:]

    static func forAction(_ action: Action) -> String {
        if let name = action.manifest.icon, exists(name) { return name }
        return action.isMake ? "wand.and.stars" : "bolt.fill"
    }

    static func exists(_ name: String) -> Bool {
        lock.lock()
        if let known = cache[name] {
            lock.unlock()
            return known
        }
        lock.unlock()
        let ok = NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        lock.lock()
        cache[name] = ok
        lock.unlock()
        return ok
    }
}

/// An action's icon on a small tile of its colour.
struct ActionTile: View {
    let action: Action
    var size: CGFloat = 24

    var body: some View {
        let tint = Tint.icon(for: action)
        Image(systemName: SymbolName.forAction(action))
            .font(.system(size: size * 0.58, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size / 4, style: .continuous).fill(tint.opacity(ActionColor.tileAlpha)))
            .accessibilityHidden(true)
    }
}

// MARK: - Results

private struct ResultList: View {
    @ObservedObject var controller: LauncherController
    let state: LauncherState
    let maxHeight: CGFloat
    @State private var topRow = 0

    var body: some View {
        let count = state.results.count
        ScrollViewReader { scroller in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: Metrics.rowGap) {
                    ForEach(state.results.indices, id: \.self) { i in
                        let running = state.results[i].action.map { state.isRoutineRunning($0.id) } ?? false
                        ResultLine(item: state.results[i], controller: controller,
                                   selected: i == state.selection, running: running)
                            .id(i)
                            .allowsHitTesting(!running)
                            .onTapGesture(count: 2) { controller.activateResult(i) }
                            .onTapGesture { controller.selectResult(i) }
                    }
                }
            }
            .contentMargins(.vertical, Metrics.gutter, for: .scrollContent)
            .clippedToGutter()
            .frame(height: min(Metrics.listHeight(rows: min(count, Metrics.visibleRows), rowHeight: Metrics.resultRow),
                               maxHeight))
            .onChange(of: state.selection) { _, selected in
                guard let target = Metrics.scrollTarget(for: selected, top: topRow) else { return }
                topRow = target
                scroller.scrollTo(target, anchor: .top)
            }
            .onChange(of: count) { _, _ in topRow = 0 }
        }
    }
}

private struct ResultLine: View {
    let item: ResultItem
    let controller: LauncherController
    let selected: Bool
    /// A routine that is running cannot be opened or started again.
    let running: Bool

    var body: some View {
        HStack(spacing: 14) {
            leading.frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                if let detail, !detail.isEmpty {
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            if case .action(let action) = item, !action.entryExists {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help(L("The script is missing."))
            }
        }
        .opacity(running ? 0.5 : 1)
        .padding(.horizontal, 10)
        .frame(height: Metrics.resultRow)
        .background(selected ? RowHighlight() : nil)
        .padding(.horizontal, Metrics.gutter)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    @ViewBuilder private var leading: some View {
        switch item {
        case .app(let app):
            Image(nsImage: controller.icon(for: app)).resizable().scaledToFit()
        case .action(let action):
            if action.isRoutine {
                RoutineRing(action: action)
            } else {
                ActionTile(action: action)
            }
        case .web:
            Image(systemName: "globe").font(.system(size: 17)).foregroundStyle(.secondary)
        }
    }

    private var title: String {
        switch item {
        case .app(let app): return app.displayName
        case .action(let action): return action.name
        case .web(let query): return L("Search the web for “%@”", query)
        }
    }

    private var detail: String? {
        switch item {
        case .app: return L("Application")
        case .web: return L("Default browser")
        case .action(let action):
            if action.isMake {
                return controller.providerName.map { L("Make a new action or routine with %@", $0) } ?? L("Make a new action or routine with AI")
            }
            let about = (action.manifest.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return about.isEmpty ? nil : about
        }
    }

    private var trailing: String? {
        guard case .action(let action) = item, action.isRoutine else { return nil }
        if running { return L("Running…") }
        return action.manifest.schedule?.summary ?? L("No schedule")
    }

    private var accessibilityText: String {
        switch item {
        case .app(let app):
            return "\(app.displayName), \(L("Application"))"
        case .web(let query):
            return L("Search the web for “%@”", query)
        case .action(let action):
            let kindLabel = action.isRoutine ? L("Routine") : L("Action")
            var parts = [action.name, kindLabel]
            if let detail, !detail.isEmpty { parts.append(detail) }
            if let trailing { parts.append(trailing) }
            return parts.joined(separator: ", ")
        }
    }
}

// MARK: - Running routines

/// Routines running beside the launcher, as chips like the action strip's.
private struct RoutineActivityStrip: View {
    let controller: LauncherController
    let activity: [RoutineActivity]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(activity) { item in
                    RoutineActivityChip(
                        item: item,
                        onOpen: { controller.clickRoutineChip(item.routine) },
                        onCancel: { controller.cancelRoutine(item.routine) }
                    )
                }
            }
            .padding(.horizontal, 20)
        }
        .frame(height: Metrics.routineStripHeight - 1)
    }
}

private struct RoutineActivityChip: View {
    let item: RoutineActivity
    let onOpen: () -> Void
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            if item.status == .running {
                // Not a button: a running routine cannot be opened or started again.
                PinnedChip(action: item.routine)
                    .opacity(0.6)
                    .accessibilityLabel("\(item.routine.name), \(L("Running…"))")
                ProgressView().controlSize(.small)
                TimelineView(.periodic(from: item.startedAt, by: 1)) { tick in
                    Text(verbatim: "\(max(0, Int(tick.date.timeIntervalSince(item.startedAt))))s")
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Button(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .help(L("Cancel"))
                .accessibilityLabel("\(L("Cancel")), \(item.routine.name)")
            } else {
                let failed = item.status == .failed
                Button(action: onOpen) {
                    HStack(spacing: 6) {
                        PinnedChip(action: item.routine)
                        Image(systemName: failed ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(failed ? Tint.launcherError : Color.green)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .help(L("view result"))
                .accessibilityLabel("\(item.routine.name), \(failed ? L("Failed") : L("Succeeded")), \(L("view result"))")
            }
        }
        .fixedSize()
    }
}

// MARK: - Progress

/// "Making the action… 3s", with an optional monospaced detail line underneath.
private struct ProgressLine: View {
    let text: String
    var detail: String? = nil
    let since: Date?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tick in
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(text).font(.system(size: 13))
                    if let since {
                        Text(verbatim: "\(max(0, Int(tick.date.timeIntervalSince(since))))s")
                            .font(.system(size: 13).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .padding(.leading, 26)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(minHeight: 44)
        }
    }
}

// MARK: - Footer

private struct HintFooter: View {
    @ObservedObject var controller: LauncherController
    let state: LauncherState

    struct Hint: Identifiable {
        let keys: [String]
        let label: String
        var help: String? = nil
        let tap: () -> Void
        var id: String { keys.joined() + ":" + label }
    }

    var body: some View {
        HStack(spacing: 8) {
            if state.copied {
                Label(L("Copied"), systemImage: "checkmark").hintText(weight: .medium)
            }
            Spacer(minLength: 0)
            ForEach(hints) { hint in
                HintButton(hint: hint) {
                    controller.clickHint(hint.tap)
                }
            }
        }
        .frame(minHeight: 22)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(WindowDragArea())
        .footerStrip()
    }

    private var hints: [Hint] {
        let pinnedIsMake = state.pinned?.isMake == true
        switch state.phase {
        case .search, .candidates:
            if state.showsFirstScreen {
                var list: [Hint] = []
                let tabAction = state.firstScreen.tabAction
                switch state.focus {
                case .input: break
                case .alert:
                    list.append(Hint(keys: ["↵"], label: L("open"), tap: { controller.send(.enter) }))
                case .action:
                    list.append(Hint(keys: ["↵"], label: L("run"), tap: { controller.send(.enter) }))
                case .app:
                    list.append(Hint(keys: ["↵"], label: L("open"), tap: { controller.send(.enter) }))
                }
                list.append(Hint(keys: ["Tab"], label: tabAction.isMake ? L("make") : tabAction.name, tap: { controller.send(.tab) }))
                list.append(Hint(keys: ["F3"], label: L("settings"), help: L("Open Settings"), tap: { controller.openSettings() }))
                return list
            }
            var list: [Hint] = []
            switch state.selectedItem {
            case .app?:
                list.append(Hint(keys: ["↵"], label: L("open"), tap: { controller.send(.enter) }))
            case .action(let a)? where state.isRoutineRunning(a.id):
                break
            case .action(let a)? where a.isRoutine:
                list.append(Hint(keys: ["↵"], label: L("view result"), tap: { controller.send(.enter) }))
            case .action?:
                list.append(Hint(keys: ["↵"], label: L("run"), tap: { controller.send(.enter) }))
            case .web?:
                list.append(Hint(keys: ["↵"], label: L("search"), tap: { controller.send(.enter) }))
            case nil:
                break
            }
            list.append(Hint(keys: ["Tab"], label: L("select"), tap: { controller.send(.tab) }))
            if let item = state.selectedItem, !isWeb(item) {
                list.append(Hint(keys: ["⌘", "↵"], label: L("web"), tap: { controller.send(.commandEnter) }))
            }
            return list
        case .pinned:
            return [
                Hint(keys: ["↵"], label: pinnedIsMake ? L("make") : L("run"), tap: { controller.send(.enter) }),
                Hint(keys: ["esc"], label: L("back"), tap: { controller.send(.escape) }),
            ]
        case .running, .making:
            return [Hint(keys: ["esc"], label: L("cancel"), tap: { controller.send(.escape) })]
        case .output:
            let lineCount = state.output?.lines.count ?? 0
            var list: [Hint] = []
            if lineCount > 0 {
                list.append(Hint(keys: ["↵"], label: L("copy"), tap: { controller.send(.enter) }))
                if lineCount > 1 {
                    list.append(Hint(keys: ["⌘", "⇧", "C"], label: L("copy all"), tap: { controller.send(.copyAll) }))
                }
                if canRerunRoutine {
                    list.append(Hint(keys: ["⌘", "↵"], label: L("rerun"), help: L("Run again"), tap: { controller.send(.commandEnter) }))
                }
            } else if state.pinned?.isRoutine == true {
                if canRerunRoutine {
                    list.append(Hint(keys: ["⌘", "↵"], label: L("rerun"), help: L("Run again"), tap: { controller.send(.commandEnter) }))
                }
                list.append(Hint(keys: ["esc"], label: L("back"), tap: { controller.send(.escape) }))
            } else {
                if canRunPinnedOutput {
                    list.append(Hint(keys: ["↵"], label: pinnedIsMake ? L("make") : L("run"), tap: { controller.send(.enter) }))
                }
                list.append(Hint(keys: ["esc"], label: L("back"), tap: { controller.send(.escape) }))
            }
            return list
        }
    }

    private var canRerunRoutine: Bool {
        guard let pinned = state.pinned, pinned.isRoutine else { return false }
        return !state.isRoutineRunning(pinned.id)
    }

    private var canRunPinnedOutput: Bool {
        guard let action = state.pinned else { return false }
        if action.isMake {
            return !state.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if action.manifest.input == .required {
            return !state.query.trimmingCharacters(in: .whitespaces).isEmpty
        }
        return true
    }

    private func isWeb(_ item: ResultItem) -> Bool {
        if case .web = item { return true }
        return false
    }
}

/// A clickable hint pill: subtle hover fill shows it can be clicked without taking text focus.
private struct HintButton: View {
    let hint: HintFooter.Hint
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                ForEach(hint.keys, id: \.self) { KeyCap(label: $0) }
                Text(hint.label)
                    .font(.system(size: 11))
                    .foregroundStyle(hovered ? .primary : .secondary)
                    .padding(.leading, 3)
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(hovered ? Color(nsColor: Tint.rowFill) : .clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { hovered = $0 }
        .help(hint.help ?? hint.label)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// The footer's small grey text.
    func hintText(weight: Font.Weight = .regular) -> some View {
        font(.system(size: 11, weight: weight)).foregroundStyle(.secondary)
    }

    /// Wrapping text the user can select and copy.
    func selectableParagraph() -> some View {
        textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
}

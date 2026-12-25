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
                ResultList(controller: controller, state: state)
            } else if controller.config.showAppGrid && state.showsAppGrid && !controller.gridApps.isEmpty {
                SeparatorLine()
                AppGrid(controller: controller)
            }
        case .running:
            // Quick runs are over before this would show (150 ms).
            if controller.showsRunningStatus {
                SeparatorLine()
                ProgressLine(text: L("Running…"), since: controller.busySince)
            }
        case .making(let stage):
            SeparatorLine()
            ProgressLine(text: stage.label, since: controller.busySince)
        case .output:
            if let output = state.output {
                SeparatorLine()
                OutputPane(output: output, selected: state.outputSelection,
                           maxHeight: controller.availableBodyHeight,
                           onCopy: { controller.copyOutputLine($0) },
                           onOpenSettings: controller.suggestsAISettings ? { controller.openAISettings() } : nil)
            }
        }
    }
}

extension ActionMaker.Stage {
    var label: String {
        switch self {
        case .generating: return L("Making the action…")
        case .checking: return L("Checking the code…")
        case .retrying: return L("Fixing the code…")
        case .registering: return L("Saving…")
        }
    }
}

// MARK: - Query bar

private struct QueryBar: View {
    @ObservedObject var controller: LauncherController
    let state: LauncherState

    /// What the empty field says, which depends on the pinned action.
    private var prompt: String {
        guard let action = state.pinned else { return L("Search apps and actions") }
        if action.isMake { return L("Describe the action to make…") }
        return [ActionManifest.Input.none: L("Press Enter to run"),
                .optional: L("Input (optional)…"),
                .required: L("Input…")][action.manifest.input]!
    }

    var body: some View {
        HStack(spacing: 12) {
            if let action = state.pinned {
                PinnedChip(action: action)
            } else {
                Image(systemName: "magnifyingglass")
                    .accessibilityHidden(true)
                    .foregroundStyle(.tertiary)
                    .font(.system(size: 20, weight: .medium))
            }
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
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 20)
        .frame(height: Metrics.barHeight)
    }
}

/// The pinned action where the magnifying glass was.
struct PinnedChip: View {
    let action: Action

    var body: some View {
        let tint = Tint.icon(for: action)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Label {
            Text(action.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
        } icon: {
            Image(systemName: SymbolName.forAction(action))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
        }
        .labelStyle(TightLabel(spacing: 5))
        .padding(.horizontal, 9)
        .frame(height: 26)
        .background(shape.fill(tint.opacity(ActionColor.tileAlpha)))
        .overlay(shape.strokeBorder(tint.opacity(0.35), lineWidth: 0.5))
        .fixedSize()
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
    static func forAction(_ action: Action) -> String {
        if let name = action.manifest.icon, exists(name) { return name }
        return action.isMake ? "wand.and.stars" : "bolt.fill"
    }

    static func exists(_ name: String) -> Bool {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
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

// MARK: - App grid

private struct AppGrid: View {
    @ObservedObject var controller: LauncherController

    private static let columns = Array(
        repeating: GridItem(.flexible(), spacing: Metrics.gridColumnGap),
        count: Metrics.gridColumns
    )

    var body: some View {
        let apps = controller.gridApps
        let totalRows = (apps.count + Metrics.gridColumns - 1) / Metrics.gridColumns
        let visibleRows = Metrics.fittingGridRows(totalRows: totalRows, availableHeight: controller.availableBodyHeight)
        let height = Metrics.gridHeight(rows: visibleRows)
        ScrollView(.vertical, showsIndicators: true) {
            LazyVGrid(columns: Self.columns, spacing: Metrics.gridRowGap) {
                ForEach(apps, id: \.path) { app in
                    AppGridTile(
                        name: app.displayName,
                        icon: controller.icon(for: app),
                        onOpen: { controller.openApp(app) }
                    )
                }
            }
            .padding(.horizontal, Metrics.gutter)
        }
        .id(controller.gridResetID)
        .contentMargins(.vertical, Metrics.gutter, for: .scrollContent)
        .clippedToGutter()
        .frame(height: height)
    }
}

private struct AppGridTile: View {
    let name: String
    let icon: NSImage
    let onOpen: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: onOpen) {
            VStack(spacing: 6) {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: Metrics.gridIconSize, height: Metrics.gridIconSize)
                    .accessibilityHidden(true)
                Text(name)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 4)
            }
            .frame(maxWidth: .infinity)
            .frame(height: Metrics.gridRow)
            .background(hovered ? RowHighlight() : nil)
            .contentShape(RoundedRectangle(cornerRadius: Metrics.rowCorner, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { hovered = $0 }
        .help(name)
        .accessibilityLabel(name)
    }
}

// MARK: - Results

private struct ResultList: View {
    @ObservedObject var controller: LauncherController
    let state: LauncherState
    @State private var topRow = 0

    var body: some View {
        let count = state.results.count
        ScrollViewReader { scroller in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: Metrics.rowGap) {
                    ForEach(state.results.indices, id: \.self) { i in
                        ResultLine(item: state.results[i], controller: controller, selected: i == state.selection)
                            .id(i)
                            .onTapGesture(count: 2) { controller.activateResult(i) }
                            .onTapGesture { controller.selectResult(i) }
                    }
                }
            }
            .contentMargins(.vertical, Metrics.gutter, for: .scrollContent)
            .clippedToGutter()
            .frame(height: min(Metrics.listHeight(rows: min(count, Metrics.visibleRows), rowHeight: Metrics.resultRow),
                               Metrics.resultListLimit))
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

    var body: some View {
        HStack(spacing: 14) {
            leading.frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if case .action(let action) = item, !action.entryExists {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help(L("The script is missing."))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: Metrics.resultRow)
        .background(selected ? RowHighlight() : nil)
        .padding(.horizontal, Metrics.gutter)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var leading: some View {
        switch item {
        case .app(let app):
            Image(nsImage: controller.icon(for: app)).resizable().scaledToFit()
        case .action(let action):
            ActionTile(action: action)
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

    private var detail: String {
        switch item {
        case .app: return L("Application")
        case .web: return L("Default browser")
        case .action(let action):
            if action.isMake {
                return controller.providerName.map { L("Make a new action with %@", $0) } ?? L("Make a new action with AI")
            }
            let about = action.manifest.description ?? ""
            return about.isEmpty ? L("Action") : L("Action") + " · " + about
        }
    }
}

// MARK: - Progress

/// "Making the action… 3s".
private struct ProgressLine: View {
    let text: String
    let since: Date?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tick in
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
            .padding(.horizontal, 20)
            .frame(height: 44)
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
        var tap: (() -> Void)?
        var id: String { label }
    }

    var body: some View {
        HStack(spacing: 12) {
            if state.copied {
                Label(L("Copied"), systemImage: "checkmark").hintText(weight: .medium)
            }
            Spacer(minLength: 0)
            ForEach(hints) { hint in
                if let tap = hint.tap {
                    Button(action: tap) { HintLabel(hint: hint) }
                        .buttonStyle(.plain)
                        .help(L("Open Settings"))
                } else {
                    HintLabel(hint: hint)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .footerStrip()
    }

    private var hints: [Hint] {
        let pinnedIsMake = state.pinned?.isMake == true
        switch state.phase {
        case .search, .candidates:
            var list: [Hint] = []
            switch state.selectedItem {
            case .app?: list.append(Hint(keys: ["↵"], label: L("open")))
            case .action?: list.append(Hint(keys: ["↵"], label: L("run")))
            case .web?: list.append(Hint(keys: ["↵"], label: L("search")))
            case nil: break
            }
            list.append(Hint(keys: ["Tab"], label: L("action")))
            if let item = state.selectedItem, !isWeb(item) {
                list.append(Hint(keys: ["⌘", "↵"], label: L("web")))
            }
            if state.showsSettingsHint {
                list.append(Hint(keys: ["F3"], label: L("settings"), tap: { controller.openSettings() }))
            }
            return list
        case .pinned:
            return [
                Hint(keys: ["↵"], label: pinnedIsMake ? L("make") : L("run")),
                Hint(keys: ["esc"], label: L("back")),
            ]
        case .running, .making:
            return [Hint(keys: ["esc"], label: L("cancel"))]
        case .output:
            let lineCount = state.output?.lines.count ?? 0
            var list: [Hint] = []
            if lineCount > 0 { list.append(Hint(keys: ["↵"], label: L("copy"))) }
            if lineCount > 1 { list.append(Hint(keys: ["⌘", "⇧", "C"], label: L("copy all"))) }
            return list
        }
    }

    private func isWeb(_ item: ResultItem) -> Bool {
        if case .web = item { return true }
        return false
    }
}

/// A hint's keycaps followed by what they do.
private struct HintLabel: View {
    let hint: HintFooter.Hint

    var body: some View {
        HStack(spacing: 3) {
            ForEach(hint.keys, id: \.self) { KeyCap(label: $0) }
            Text(hint.label).hintText().padding(.leading, 3)
        }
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

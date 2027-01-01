import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A page title with its symbol.
struct PageTitle: View {
    let text: String
    let symbol: String

    var body: some View {
        Label {
            Text(text).font(.system(size: 18, weight: .semibold))
        } icon: {
            Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(.secondary)
        }
        .labelStyle(TightLabel(spacing: 8))
    }
}

/// A group of settings on a faint rounded panel.
struct Panel<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(16)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: Metrics.boxCorner, style: .continuous))
    }
}

/// A label on the left, its control on the right.
struct LabeledLine<Control: View>: View {
    let title: String
    @ViewBuilder var control: Control

    var body: some View {
        HStack {
            Text(title).font(.system(size: 14))
            Spacer(minLength: 12)
            control
        }
    }
}

/// Small grey explanation under a control.
struct Footnote: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A warning with a button that goes to where it can be fixed.
struct FixableWarning: View {
    let text: String
    var buttonTitle = L("Fix")
    let fix: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(.orange)
            Text(text).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(buttonTitle, action: fix).buttonStyle(TextLinkStyle())
        }
        .padding(10)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: Metrics.boxCorner, style: .continuous))
    }
}

/// Shown beside a result that macOS blocked, leading to the guide.
struct FullDiskAccessNotice: View {
    let allow: () -> Void

    var body: some View {
        FixableWarning(text: L("macOS blocked this: Jumper needs Full Disk Access."), buttonTitle: L("Set up…"), fix: allow)
    }
}

/// A row of the Settings sidebar.
struct SidebarButton: View {
    let section: SettingsSection
    let selected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 8) {
                Image(systemName: section.symbol).font(.system(size: 13)).frame(width: 18)
                Text(section.title).font(.system(size: 14))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(selected ? RowHighlight(corner: Metrics.boxCorner) : nil)
            .foregroundStyle(selected ? .primary : .secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Keycaps of a shortcut, drawn the way the launcher draws key hints.
struct KeycapRow: View {
    let keys: [String]
    var size: CGFloat = 12

    var body: some View {
        HStack(spacing: 4) {
            ForEach(keys.indices, id: \.self) { KeyCap(label: keys[$0], size: size) }
        }
    }
}

/// The launcher shortcut: the current keys as a button that opens a list.
struct ShortcutMenuButton: View {
    let current: String
    let pick: (String) -> Void
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 6) {
                KeycapRow(keys: ShortcutChoice.named(current)?.keycaps ?? [current])
                Image(systemName: "chevron.down").font(.system(size: 8)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: Metrics.boxCorner, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("Hotkey") + " " + current)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(spacing: 2) {
                ForEach(ShortcutChoice.all, id: \.title) { choice in
                    Button {
                        pick(choice.title)
                        open = false
                    } label: {
                        HStack {
                            KeycapRow(keys: choice.keycaps)
                            Spacer()
                            ChosenMark(shown: choice.title == current)
                        }
                    }
                    .buttonStyle(ListChoiceStyle(selected: choice.title == current))
                    .accessibilityAddTraits(choice.title == current ? .isSelected : [])
                }
            }
            .frame(width: 198)
            .padding(6)
        }
    }
}

/// The tick beside the chosen entry of a list.
struct ChosenMark: View {
    let shown: Bool

    var body: some View {
        Image(systemName: "checkmark")
            .opacity(shown ? 1 : 0)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Color.accentColor)
            .accessibilityHidden(true)
    }
}

extension View {
    /// File paths and executable locations: small, monospaced, grey.
    func pathText() -> some View {
        font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
    }
}

/// A rounded, softly filled button, as in About.
struct PillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13))
            .padding(EdgeInsets(top: 7, leading: 14, bottom: 7, trailing: 14))
            .background(Color.primary.opacity(configuration.isPressed ? 0.14 : 0.08),
                        in: RoundedRectangle(cornerRadius: Metrics.boxCorner, style: .continuous))
    }
}

/// Plain accent-coloured text that acts as a button.
struct TextLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color.accentColor.opacity(configuration.isPressed ? 0.6 : 1))
    }
}

/// A row of a short pick list, highlighted when chosen.
struct ListChoiceStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10))
            .background(selected ? RowHighlight(corner: Metrics.boxCorner) : nil)
            .contentShape(Rectangle())
    }
}

/// A pill that opens a web page.
struct LinkPill: View {
    let title: String
    let symbol: String
    let url: String

    var body: some View {
        Button {
            if let u = URL(string: url) { NSWorkspace.shared.open(u) }
        } label: {
            Label(title, systemImage: symbol)
        }
        .buttonStyle(PillStyle())
    }
}

/// Opens a script in the default text editor. Never with `open` alone:
/// Launch Services might run it.
enum CodeOpener {
    static func open(_ url: URL) {
        let editor = NSWorkspace.shared.urlForApplication(toOpen: .plainText)
            ?? URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open([url], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
    }
}

/// Heads the panel where a new action or routine is made.
struct CreateHeader: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(title).font(.system(size: 15, weight: .semibold))
            } icon: {
                Image(systemName: "plus.circle.fill").font(.system(size: 15)).foregroundStyle(Color.accentColor)
            }
            .labelStyle(TightLabel(spacing: 6))
            .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The aliases of an action or routine, separated by commas. Saved on
/// Return, when the field loses focus, and when the editor goes away.
struct AliasField: View {
    let action: Action
    let controller: LauncherController
    @ObservedObject var navigation: SettingsNavigation

    @State private var text = ""
    @State private var problem: String?
    @FocusState private var focused: Bool

    private var saved: String { action.aliases.joined(separator: ", ") }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField(L("Aliases"), text: $text, prompt: Text(L("e.g. tube, yt")))
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
                .focused($focused)
                .onSubmit { save() }
            if let problem {
                Footnote(text: problem, color: Tint.settingsError)
            } else {
                Footnote(text: L("Other names to find it by in search and with Tab. Separate them with commas."))
            }
        }
        .onAppear { text = saved }
        .onChange(of: saved) { _, new in
            text = new
            problem = nil
        }
        .onChange(of: focused) { _, now in if !now { save() } }
        .onChange(of: navigation.closeCount) { _, _ in
            if !save() {
                text = saved
                problem = nil
            }
        }
        .onDisappear { save() }
    }

    @discardableResult
    private func save() -> Bool {
        // The name may have been saved a moment ago, so start from the stored one.
        guard let current = controller.store.item(id: action.id) else { return true }
        var m = current.manifest
        m.aliases = ActionManifest.aliases(from: text)
        m.tidyNames()
        problem = nil
        guard m.aliases != current.manifest.aliases else {
            text = current.aliases.joined(separator: ", ")
            return true
        }
        do {
            try controller.store.update(current, with: m)
            controller.actionsChanged()
            return true
        } catch {
            problem = error.localizedDescription
            return false
        }
    }
}

import AppKit
import SwiftUI

/// The popover of Settings → Actions → Icon: a colour page and an icon
/// page. Changes show in the preview at once and are saved a moment after
/// the last one (dragging on the wheel saves once it stops), and again
/// when the popover closes.
struct IconColorPicker: View {
    let commit: (_ icon: String?, _ color: String?) -> Void
    private let originalIcon: String?
    private let originalColor: String?

    @State private var icon: String?
    @State private var color: String?
    @State private var page = Page.color
    @State private var pendingSave: Task<Void, Never>?
    @State private var saved: (String?, String?)?

    enum Page: Hashable { case color, icon }

    init(icon: String?, color: String?, commit: @escaping (String?, String?) -> Void) {
        self.commit = commit
        originalIcon = icon
        originalColor = ActionColor.normalized(color ?? "")
        _icon = State(initialValue: icon)
        _color = State(initialValue: ActionColor.normalized(color ?? ""))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                preview
                Picker(L("Page"), selection: $page) {
                    Text(L("Colour")).tag(Page.color)
                    Text(L("Icon")).tag(Page.icon)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            switch page {
            case .color: ColorPage(color: $color)
            case .icon: SymbolPage(selected: $icon)
            }
        }
        .padding(14)
        .frame(width: 360)
        .onChange(of: icon) { _, _ in scheduleSave() }
        .onChange(of: color) { _, _ in scheduleSave() }
        .onDisappear {
            pendingSave?.cancel()
            save()
        }
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        pendingSave = Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            if !Task.isCancelled { save() }
        }
    }

    private func save() {
        let last = saved ?? (originalIcon, originalColor)
        guard icon != last.0 || color != last.1 else { return }
        saved = (icon, color)
        commit(icon, color)
    }

    private var preview: some View {
        let shown = previewAction
        return ActionTile(action: shown, size: 34)
            .accessibilityElement()
            .accessibilityLabel(L("Preview"))
            .accessibilityValue((icon ?? "") + ", " + (color ?? L("Default colour")))
    }

    private var previewAction: Action {
        Action(id: "preview", manifest: ActionManifest(name: "preview", icon: icon, color: color, runner: .bash, entry: ""),
               directory: URL(fileURLWithPath: "/"))
    }
}

// MARK: - Colour

private struct ColorPage: View {
    @Binding var color: String?
    @State private var hsb = HSB(h: 0.58, s: 0.75, b: 0.9)
    @State private var hexText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                HueSaturationWheel(hsb: $hsb) { apply(hsb.rgb) }
                    .frame(width: 140, height: 140)
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Brightness")).font(.system(size: 11)).foregroundStyle(.secondary)
                    Slider(value: Binding(get: { hsb.b }, set: { hsb.b = $0; apply(hsb.rgb) }), in: 0...1)
                        .accessibilityLabel(L("Brightness"))
                    Text(L("HEX")).font(.system(size: 11)).foregroundStyle(.secondary)
                    TextField("#RRGGBB", text: $hexText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .onSubmit(readHex)
                        .accessibilityLabel(L("HEX colour"))
                    if !hexText.isEmpty && ActionColor.normalized(hexText) == nil {
                        Text(L("Use #RRGGBB.")).font(.system(size: 11)).foregroundStyle(Tint.settingsError)
                    }
                    Button(L("Default colour")) {
                        color = nil
                        hexText = ""
                    }
                    .disabled(color == nil)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 12), spacing: 6) {
                ForEach(ActionColor.suggestions, id: \.self) { hex in
                    Button {
                        if let rgb = ActionColor.parse(hex) { hsb = HSB(rgb); apply(rgb) }
                    } label: {
                        Circle()
                            .fill(Color(rgb: ActionColor.parse(hex)!))
                            .frame(width: 20, height: 20)
                            .overlay(Circle().strokeBorder(.primary.opacity(color == hex ? 0.8 : 0.15), lineWidth: color == hex ? 2 : 0.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(hex)
                    .accessibilityAddTraits(color == hex ? .isSelected : [])
                }
            }
            Footnote(text: L("Very light or dark colours are drawn a little darker or lighter so the icon stays visible. The saved value is kept as chosen."))
        }
        .onAppear {
            if let rgb = ActionColor.parse(color) { hsb = HSB(rgb) }
            hexText = color ?? ""
        }
    }

    private func apply(_ rgb: RGB) {
        let hex = ActionColor.hex(rgb)
        color = hex
        hexText = hex
    }

    private func readHex() {
        guard let hex = ActionColor.normalized(hexText), let rgb = ActionColor.parse(hex) else { return }
        hsb = HSB(rgb)
        color = hex
        hexText = hex
    }
}

/// Hue around the circle, saturation from the centre out. Drag to pick;
/// with the keyboard, arrows turn the hue (left, right) and change the
/// saturation (up, down).
private struct HueSaturationWheel: View {
    @Binding var hsb: HSB
    let changed: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let radius = side / 2
            ZStack {
                Circle().fill(AngularGradient(
                    gradient: Gradient(colors: stride(from: 0.0, through: 1.0, by: 1.0 / 12).map { Color(hue: $0, saturation: 1, brightness: 1) }),
                    center: .center, angle: .degrees(0)))
                Circle().fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center, startRadius: 0, endRadius: radius))
                Circle().fill(.black.opacity(1 - hsb.b))
                Circle()
                    .strokeBorder(.white, lineWidth: 2)
                    .background(Circle().fill(Color(rgb: hsb.rgb)))
                    .frame(width: 16, height: 16)
                    .shadow(radius: 1)
                    .position(knob(radius: radius))
            }
            .frame(width: side, height: side)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                pick(drag.location, radius: radius)
            })
        }
        .focusable()
        .focused($focused)
        .overlay(Circle().strokeBorder(Color.accentColor.opacity(focused ? 0.6 : 0), lineWidth: 2))
        .onKeyPress(.leftArrow) { turn(-1 / 36.0); return .handled }
        .onKeyPress(.rightArrow) { turn(1 / 36.0); return .handled }
        .onKeyPress(.upArrow) { saturate(0.05); return .handled }
        .onKeyPress(.downArrow) { saturate(-0.05); return .handled }
        .accessibilityElement()
        .accessibilityLabel(L("Colour wheel"))
        .accessibilityValue(L("Hue %d°, saturation %d%%", Int(hsb.h * 360), Int(hsb.s * 100)))
        .accessibilityAdjustableAction { direction in
            turn(direction == .increment ? 1 / 36.0 : -1 / 36.0)
        }
    }

    /// The knob: angle 0 at the right, counter-clockwise like the gradient.
    private func knob(radius: CGFloat) -> CGPoint {
        let angle = hsb.h * 2 * .pi
        let r = hsb.s * Double(radius)
        return CGPoint(x: Double(radius) + cos(angle) * r, y: Double(radius) + sin(angle) * r)
    }

    private func pick(_ p: CGPoint, radius: CGFloat) {
        let dx = Double(p.x - radius), dy = Double(p.y - radius)
        var angle = atan2(dy, dx) / (2 * .pi)
        if angle < 0 { angle += 1 }
        hsb.h = angle
        hsb.s = min(1, (dx * dx + dy * dy).squareRoot() / Double(radius))
        changed()
    }

    private func turn(_ by: Double) {
        hsb.h = (hsb.h + by + 1).truncatingRemainder(dividingBy: 1)
        changed()
    }

    private func saturate(_ by: Double) {
        hsb.s = min(1, max(0, hsb.s + by))
        changed()
    }
}

extension Color {
    init(rgb: RGB) {
        self.init(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b)
    }
}

// MARK: - Icon

/// The symbol list, read once in the background the first time it is
/// needed. Until then (and if the system files are unusable) the
/// built-in list is shown.
@MainActor
final class SymbolLibrary: ObservableObject {
    static let shared = SymbolLibrary()
    @Published private(set) var catalog = SymbolCatalog.fallback { SymbolName.exists($0) }
    private var loading = false

    func loadIfNeeded() {
        guard !loading, !catalog.isFromSystem else { return }
        loading = true
        Task.detached(priority: .userInitiated) {
            let full = SymbolCatalog.load { SymbolName.exists($0) }
            await MainActor.run { SymbolLibrary.shared.catalog = full }
        }
    }
}

private struct SymbolPage: View {
    @Binding var selected: String?
    @ObservedObject private var library = SymbolLibrary.shared
    @State private var query = ""
    @State private var results: [String] = []
    @State private var cursor = 0
    @FocusState private var focus: Focus?

    enum Focus: Hashable { case search, grid }

    private static let columns = 7

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(L("Search symbols (English or Korean)"), text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($focus, equals: .search)
                .onKeyPress(.downArrow) { focus = .grid; return .handled }
                .onSubmit { focus = .grid }
            grid
            HStack {
                Text(L("%d symbols", results.count)).font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button(L("Default icon")) { selected = nil }.disabled(selected == nil).controlSize(.small)
            }
        }
        .onAppear {
            library.loadIfNeeded()
            refresh()
            DispatchQueue.main.async { focus = .search }
        }
        .onChange(of: query) { _, _ in refresh() }
        .onChange(of: library.catalog.names.count) { _, _ in refresh() }
    }

    private var grid: some View {
        ScrollViewReader { scroller in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: Self.columns), spacing: 4) {
                    ForEach(results.indices, id: \.self) { i in
                        SymbolCell(name: results[i], chosen: results[i] == selected,
                                   underCursor: focus == .grid && i == cursor)
                            .id(i)
                            .onTapGesture { cursor = i; selected = results[i] }
                            .accessibilityAction { selected = results[i] }
                    }
                }
                .padding(4)
            }
            .frame(height: 230)
            .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: Metrics.boxCorner))
            .focusable()
            .focused($focus, equals: .grid)
            .onKeyPress(.leftArrow) { move(-1, scroller); return .handled }
            .onKeyPress(.rightArrow) { move(1, scroller); return .handled }
            .onKeyPress(.upArrow) {
                if cursor < Self.columns { focus = .search } else { move(-Self.columns, scroller) }
                return .handled
            }
            .onKeyPress(.downArrow) { move(Self.columns, scroller); return .handled }
            .onKeyPress(.return) { choose(); return .handled }
            .onKeyPress(.space) { choose(); return .handled }
            .overlay {
                if results.isEmpty {
                    Text(L("No symbols match.")).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func refresh() {
        results = library.catalog.search(query)
        cursor = results.firstIndex(of: selected ?? "") ?? 0
    }

    private func move(_ by: Int, _ scroller: ScrollViewProxy) {
        guard !results.isEmpty else { return }
        cursor = min(max(0, cursor + by), results.count - 1)
        scroller.scrollTo(cursor)
    }

    private func choose() {
        if results.indices.contains(cursor) { selected = results[cursor] }
    }
}

private struct SymbolCell: View {
    let name: String
    let chosen: Bool
    let underCursor: Bool

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 16))
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(chosen ? RoundedRectangle(cornerRadius: 7).fill(Color.accentColor.opacity(0.25)) : nil)
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.accentColor, lineWidth: underCursor ? 1.5 : 0))
            .contentShape(Rectangle())
            .help(name)
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
    }
}

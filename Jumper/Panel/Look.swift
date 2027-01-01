import AppKit
import SwiftUI

/// Sizes the launcher and Settings share.
///
/// Rounded shapes nest: a row's corner is the panel's corner less the gap
/// between their edges, so the two curves stay parallel.
enum Metrics {
    static let panelCorner: CGFloat = 24
    /// The gap between the panel edge and rows, the footer and the list.
    static let gutter: CGFloat = 10
    static let rowCorner: CGFloat = panelCorner - gutter
    /// Cards, fields and small boxes.
    static let boxCorner: CGFloat = 10

    /// The query bar is the same height on every screen, so the list below
    /// never jumps when the screen changes.
    static let barHeight: CGFloat = 52
    /// The key hints, with the margin under them.
    static let footerHeight: CGFloat = 44
    static let panelWidth: CGFloat = 680

    static let rowGap: CGFloat = 2
    /// Lists show whole rows only and scroll by whole rows.
    static let visibleRows = 7
    static let resultRow: CGFloat = 48
    static let outputRow: CGFloat = 30
    static let outputLimit: CGFloat = 420
    static let outputMinLimit: CGFloat = outputRow * 2 + rowGap

    static let gridColumns = 6
    static let gridVisibleRows = 4
    static let gridMinVisibleRows = 2
    static let gridRow: CGFloat = 92
    static let gridRowGap: CGFloat = 4
    static let gridColumnGap: CGFloat = 6
    static let gridIconSize: CGFloat = 52

    static let alertHeight: CGFloat = 34
    static let actionStripHeight: CGFloat = 30
    static let firstScreenSectionGap: CGFloat = 10
    /// The running-routines strip above the footer, hairline included.
    static let routineStripHeight: CGFloat = 45

    /// A list of `rows` rows of `rowHeight`, with the gutter above and below.
    static func listHeight(rows: Int, rowHeight: CGFloat) -> CGFloat {
        guard rows > 0 else { return gutter * 2 }
        return gutter * 2 + rowHeight * CGFloat(rows) + rowGap * CGFloat(rows - 1)
    }

    static func gridHeight(rows: Int) -> CGFloat {
        guard rows > 0 else { return gutter * 2 }
        return gutter * 2 + gridRow * CGFloat(rows) + gridRowGap * CGFloat(rows - 1)
    }

    /// The whole launcher on the first screen, for placing it. The alert and
    /// running routines come and go, so they are left out to keep its place.
    static func firstScreenHeight(hasActions: Bool, showsGrid: Bool) -> CGFloat {
        var height = barHeight + footerHeight
        if hasActions { height += gutter + actionStripHeight + (showsGrid ? firstScreenSectionGap : gutter) }
        if showsGrid { height += gridHeight(rows: gridVisibleRows) }
        return height
    }

    /// Whole grid rows that fit inside `availableHeight`, shrinking to 1 row
    /// when space is tight (e.g. alert + action strip on a short screen).
    static func fittingGridRows(totalRows: Int, availableHeight: CGFloat, maxRows: Int = gridVisibleRows) -> Int {
        guard totalRows > 0 else { return 0 }
        let cap = min(totalRows, maxRows)
        let floor = min(totalRows, availableHeight >= gridHeight(rows: gridMinVisibleRows) ? gridMinVisibleRows : 1)
        for rows in stride(from: cap, through: floor, by: -1) {
            if gridHeight(rows: rows) <= availableHeight { return rows }
        }
        return floor
    }

    static var resultListLimit: CGFloat { listHeight(rows: visibleRows, rowHeight: resultRow) }

    /// Where a list showing rows from `top` must scroll so row `index` is
    /// on screen; nil when it already is.
    static func scrollTarget(for index: Int, top: Int) -> Int? {
        if index < top { return index }
        let bottom = top + visibleRows - 1
        return index > bottom ? index - (visibleRows - 1) : nil
    }
}

/// Colours that follow light and dark mode.
///
/// Light mode takes far less tint than dark: the same amount on a bright
/// glass piles up into grey smudges. Highlights are neutral, not the
/// accent colour, so the icon and text inside them stay the loudest thing.
enum Tint {
    static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    static func adaptive(_ pick: @escaping (_ dark: Bool) -> NSColor) -> NSColor {
        NSColor(name: nil) { pick(isDark($0)) }
    }

    /// Black in light mode, white in dark, at the given opacities.
    static func wash(light: Double, dark: Double) -> NSColor {
        adaptive { $0 ? NSColor(white: 1, alpha: dark) : NSColor(white: 0, alpha: light) }
    }

    static let rowFill = wash(light: 0.07, dark: DarkPalette.selectionAlpha)
    static let rowEdge = wash(light: 0.06, dark: 0.10)
    static let separator = wash(light: 0.08, dark: 0.08)
    static let footerFill = wash(light: 0.035, dark: 0.06)
    static let panelEdge = wash(light: 0.12, dark: DarkPalette.edgeAlpha)

    /// Dark mode only: a dark layer over the glass so it stays dark in
    /// front of white windows (see DarkPalette).
    static let darkVeil = adaptive { dark in
        guard dark else { return .clear }
        let c = DarkPalette.scrim
        return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: DarkPalette.scrimAlpha)
    }

    /// The system placeholder in light mode; brighter in dark.
    static let placeholder = adaptive { dark in
        dark ? NSColor(white: 1, alpha: DarkPalette.placeholderAlpha) : .placeholderTextColor
    }

    /// Errors: system red in light mode (softened to 85% in the launcher),
    /// a lighter red in dark mode where the system one is too dim.
    static func error(lightOpacity: Double) -> NSColor {
        adaptive { dark in
            if dark {
                let c = DarkPalette.errorText
                return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1)
            }
            return NSColor.systemRed.withAlphaComponent(lightOpacity)
        }
    }

    static let launcherError = Color(nsColor: error(lightOpacity: 0.85))
    static let settingsError = Color(nsColor: error(lightOpacity: 1))

    /// Alert banner fills & borders tuned for both light and dark glass.
    static let alertFailureFill = adaptive { dark in
        dark ? NSColor(srgbRed: 1.0, green: 0.34, blue: 0.34, alpha: 0.24)
             : NSColor.systemRed.withAlphaComponent(0.14)
    }
    static let alertFailureEdge = adaptive { dark in
        dark ? NSColor(srgbRed: 1.0, green: 0.48, blue: 0.48, alpha: 0.38)
             : NSColor.systemRed.withAlphaComponent(0.24)
    }
    static let alertFailureFocus = adaptive { dark in
        dark ? NSColor(srgbRed: 1.0, green: 0.54, blue: 0.54, alpha: 0.85)
             : NSColor.systemRed.withAlphaComponent(0.65)
    }
    static let alertSuccessFill = adaptive { dark in
        dark ? NSColor(srgbRed: 0.28, green: 0.60, blue: 1.0, alpha: 0.24)
             : NSColor.systemBlue.withAlphaComponent(0.14)
    }
    static let alertSuccessEdge = adaptive { dark in
        dark ? NSColor(srgbRed: 0.46, green: 0.72, blue: 1.0, alpha: 0.38)
             : NSColor.systemBlue.withAlphaComponent(0.24)
    }
    static let alertSuccessFocus = adaptive { dark in
        dark ? NSColor(srgbRed: 0.52, green: 0.78, blue: 1.0, alpha: 0.85)
             : NSColor.systemBlue.withAlphaComponent(0.65)
    }

    /// Glass for floating windows. The HUD glass turns muddy over light
    /// windows, so light mode uses the popover glass.
    static func glass(dark: Bool) -> NSVisualEffectView.Material {
        dark ? .hudWindow : .popover
    }

    /// An action's icon colour as drawn: its own, kept visible on the panel
    /// in either appearance; the accent colour when it has none.
    static func icon(for action: Action) -> Color {
        guard let rgb = ActionColor.parse(action.manifest.color) else { return .accentColor }
        return Color(nsColor: adaptive { dark in
            let c = ActionColor.forDisplay(rgb, dark: dark)
            return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1)
        })
    }

    /// Parses a `#RRGGBB` string into a SwiftUI Color.
    static func color(hex: String) -> Color {
        guard let rgb = ActionColor.parse(hex) else { return .accentColor }
        return Color(nsColor: NSColor(srgbRed: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1))
    }
}

// MARK: - Glass

/// NSVisualEffectView in SwiftUI, for real blur behind the window.
struct GlassView: NSViewRepresentable {
    var material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.blendingMode = .behindWindow
        v.state = .active
        v.isEmphasized = true
        v.material = material
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        if v.material != material { v.material = material }
    }
}

/// Glass, the dark veil, and a faint light from the top edge.
struct PanelGlass: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            GlassView(material: Tint.glass(dark: scheme == .dark))
            if scheme == .dark { Color(nsColor: Tint.darkVeil) }
            LinearGradient(colors: [.white.opacity(0.06), .clear], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// The Settings window's background: the same glass and veil, in AppKit
/// because the window's content view is this view.
final class SettingsGlass: NSVisualEffectView {
    private let veil = FillView(color: Tint.darkVeil)

    override init(frame: NSRect) {
        super.init(frame: frame)
        blendingMode = .behindWindow
        state = .active
        veil.frame = bounds
        veil.autoresizingMask = [.width, .height]
        addSubview(veil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        material = Tint.glass(dark: Tint.isDark(effectiveAppearance))
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        material = Tint.glass(dark: Tint.isDark(effectiveAppearance))
    }
}

/// A layer-backed view filled with a dynamic colour, recoloured whenever
/// the appearance changes. Clicks pass through.
final class FillView: NSView {
    private let color: NSColor
    private let border: CGFloat

    init(color: NSColor, border: CGFloat = 0, corner: CGFloat = 0) {
        self.color = color
        self.border = border
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = corner
        layer?.cornerCurve = .continuous
        layer?.borderWidth = border
    }

    override var wantsUpdateLayer: Bool { true }

    required init?(coder: NSCoder) { nil }

    /// Decoration only: clicks go to what is underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            if border > 0 { layer?.borderColor = color.cgColor } else { layer?.backgroundColor = color.cgColor }
        }
    }

    /// A CGColor is fixed once made, so it is made again for the new look.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateLayer()
    }
}

/// An invisible area that moves the window when dragged. SwiftUI content
/// covers the whole window, so `isMovableByWindowBackground` never sees a click.
struct WindowDragArea: NSViewRepresentable {
    var onPress: () -> Void = {}

    func makeNSView(context: Context) -> DragView { DragView() }

    func updateNSView(_ view: DragView, context: Context) { view.onPress = onPress }

    final class DragView: NSView {
        var onPress: () -> Void = {}

        /// Takes left clicks only, so a field underneath keeps its context menu and cursor.
        override func hitTest(_ point: NSPoint) -> NSView? {
            switch NSApp.currentEvent?.type {
            case .leftMouseDown, .leftMouseDragged, .leftMouseUp: return super.hitTest(point)
            default: return nil
            }
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            onPress()
            window?.performDrag(with: event)
        }
    }
}

enum PanelOutline {
    /// Rounds `view` and draws its hairline edge on the same shape.
    ///
    /// Both are on the view's layer, not drawn by SwiftUI: the window
    /// server traces the layer mask for the shadow, and a separately drawn
    /// stroke wanders off that outline at the corners.
    @MainActor
    static func apply(to view: NSView, corner: CGFloat) {
        view.wantsLayer = true
        view.layer?.cornerRadius = corner
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        let edge = FillView(color: Tint.panelEdge, border: 0.5, corner: corner)
        edge.frame = view.bounds
        edge.autoresizingMask = [.width, .height]
        view.addSubview(edge)
    }
}

// MARK: - Pieces

/// The rounded highlight under a selected row.
struct RowHighlight: View {
    var corner: CGFloat = Metrics.rowCorner

    var body: some View {
        RoundedRectangle(cornerRadius: corner, style: .continuous)
            .fill(Color(nsColor: Tint.rowFill))
            .overlay {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(Color(nsColor: Tint.rowEdge), lineWidth: 0.5)
            }
    }
}

/// A thin line between sections, indented to line up with the rows.
struct SeparatorLine: View {
    var indent: CGFloat = Metrics.gutter

    var body: some View {
        Color(nsColor: Tint.separator)
            .frame(height: 0.5)
            .padding(.horizontal, indent)
    }
}

/// A key drawn as a keycap: lit from above, with a one-point ledge.
struct KeyCap: View {
    let label: String
    var size: CGFloat = 10
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let height = size + 8
        let shape = RoundedRectangle(cornerRadius: height * 0.28, style: .continuous)
        let dark = scheme == .dark
        Text(label)
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .foregroundStyle(.secondary)
            .padding(.horizontal, size * 0.45)
            .frame(minWidth: height, minHeight: height, maxHeight: height)
            .background(
                shape
                    .fill(LinearGradient(colors: [.primary.opacity(0.13), .primary.opacity(0.07)],
                                         startPoint: .top, endPoint: .bottom))
                    .shadow(color: .black.opacity(dark ? 0.45 : 0.15), radius: 0, y: 1)
            )
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(dark ? 0.16 : 0.7), .primary.opacity(0.06)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.5)
            )
    }
}

extension View {
    /// The launcher's glass background. The window draws the shadow and
    /// PanelOutline the edge.
    func onPanelGlass() -> some View {
        background(PanelGlass())
    }

    /// Hides what scrolls into a list's top and bottom gutter, where a
    /// half row would otherwise peek out.
    func clippedToGutter() -> some View {
        mask(Rectangle().padding(.vertical, Metrics.gutter - Metrics.rowGap / 2))
    }

    /// A rounded strip at the bottom of the panel, at the rows' inset and
    /// corner, for the footer. Only the strip is inset, not the content.
    func footerStrip() -> some View {
        background(
            RoundedRectangle(cornerRadius: Metrics.rowCorner, style: .continuous)
                .fill(Color(nsColor: Tint.footerFill))
                .padding(.horizontal, Metrics.gutter)
        )
        .padding(.bottom, Metrics.gutter)
    }
}

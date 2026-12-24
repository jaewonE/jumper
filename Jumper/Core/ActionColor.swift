import Foundation

/// An action's icon colour: `#RRGGBB` in `action.json`, nudged lighter or
/// darker when drawn so the icon keeps 3:1 against its tile in light and
/// dark mode. The stored value is never changed.
enum ActionColor {
    /// The tint behind an icon: the colour at this opacity over the panel.
    static let tileAlpha = 0.18
    /// The least contrast an icon keeps against its tile (WCAG 1.4.11).
    static let minimumContrast = 3.0

    /// Panel colours the icon may sit on, per appearance. Light mode spans
    /// the bright popover glass; dark mode the scrimmed glass over white
    /// and over black windows.
    static let lightBackgrounds = [RGB(gray: 1.0), RGB(gray: 0.90)]
    static var darkBackgrounds: [RGB] {
        [DarkPalette.background(over: DarkPalette.glassOverWhite),
         DarkPalette.background(over: DarkPalette.glassOverBlack)]
    }

    /// A few colours offered in the picker.
    static let suggestions = [
        "#FF3B30", "#FF9500", "#FFCC00", "#34C759", "#00C7BE",
        "#30B0C7", "#007AFF", "#5856D6", "#AF52DE", "#FF2D55", "#A2845E", "#8E8E93",
    ]

    /// `#rrggbb` → `#RRGGBB`; nil for anything else.
    static func normalized(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard t.count == 7, t.first == "#" else { return nil }
        let digits = t.dropFirst()
        guard digits.allSatisfy({ $0.isHexDigit }) else { return nil }
        return "#" + digits.uppercased()
    }

    static func parse(_ text: String?) -> RGB? {
        guard let text, let hex = normalized(text), let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        return RGB(Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255)
    }

    static func hex(_ c: RGB) -> String {
        func byte(_ v: Double) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.r), byte(c.g), byte(c.b))
    }

    /// The icon against its own tile on `background`.
    static func contrast(_ c: RGB, on background: RGB) -> Double {
        Contrast.ratio(c, Contrast.over(c, alpha: tileAlpha, background))
    }

    static func meetsContrast(_ c: RGB, dark: Bool) -> Bool {
        (dark ? darkBackgrounds : lightBackgrounds).allSatisfy { contrast(c, on: $0) >= minimumContrast - 0.0001 }
    }

    /// `c`, or the nearest mix toward black (light mode) or white (dark
    /// mode) that is visible enough.
    static func forDisplay(_ c: RGB, dark: Bool) -> RGB {
        if meetsContrast(c, dark: dark) { return c }
        let toward: RGB = dark ? .white : .black
        var t = 0.02
        while t < 1 {
            let mixed = Contrast.over(toward, alpha: t, c)
            if meetsContrast(mixed, dark: dark) { return mixed }
            t += 0.02
        }
        return toward
    }
}

/// Hue, saturation and brightness, 0…1 each, for the colour wheel.
struct HSB: Equatable {
    var h: Double, s: Double, b: Double

    init(h: Double, s: Double, b: Double) { self.h = h; self.s = s; self.b = b }

    init(_ c: RGB) {
        let maxV = max(c.r, c.g, c.b), minV = min(c.r, c.g, c.b)
        let delta = maxV - minV
        b = maxV
        s = maxV == 0 ? 0 : delta / maxV
        guard delta > 0 else { h = 0; return }
        var hue: Double
        if maxV == c.r { hue = (c.g - c.b) / delta }
        else if maxV == c.g { hue = 2 + (c.b - c.r) / delta }
        else { hue = 4 + (c.r - c.g) / delta }
        hue /= 6
        h = hue < 0 ? hue + 1 : hue
    }

    var rgb: RGB {
        let sector = (h.truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1) * 6
        let i = Int(sector) % 6
        let f = sector - Double(Int(sector))
        let p = b * (1 - s), q = b * (1 - s * f), t = b * (1 - s * (1 - f))
        switch i {
        case 0: return RGB(b, t, p)
        case 1: return RGB(q, b, p)
        case 2: return RGB(p, b, t)
        case 3: return RGB(p, q, b)
        case 4: return RGB(t, p, b)
        default: return RGB(b, p, q)
        }
    }
}

import Foundation

/// An sRGB colour, components 0…1.
struct RGB: Equatable {
    var r: Double, g: Double, b: Double

    init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
    init(gray: Double) { self.init(gray, gray, gray) }

    static let white = RGB(gray: 1)
    static let black = RGB(gray: 0)
}

/// WCAG 2 contrast arithmetic.
enum Contrast {
    static func luminance(_ c: RGB) -> Double {
        func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }

    static func ratio(_ a: RGB, _ b: RGB) -> Double {
        let (la, lb) = (luminance(a), luminance(b))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// `top` at `alpha` painted over `bottom`.
    static func over(_ top: RGB, alpha: Double, _ bottom: RGB) -> RGB {
        RGB(top.r * alpha + bottom.r * (1 - alpha),
            top.g * alpha + bottom.g * (1 - alpha),
            top.b * alpha + bottom.b * (1 - alpha))
    }
}

/// Dark mode colours of the panels. The window glass (`.hudWindow`) takes
/// its colour from what is behind it: in front of a white window it is
/// nearly white itself, far too light for white text. A dark scrim over
/// the glass keeps the background dark whatever is behind, and still lets
/// a little of the blur through. Light mode is left as it was.
enum DarkPalette {
    /// The scrim over the glass.
    static let scrim = RGB(0.06, 0.06, 0.07)
    static let scrimAlpha = 0.84

    /// The glass alone, in front of a white and a black window. The white
    /// value is worked back from the screen: with the earlier scrim (0.70)
    /// the panel measured RGB 85-90 there, which only a glass of about 250
    /// gives. (The 165 first assumed, read off a capture of the bare glass
    /// before the scrim existed, made the model 25 levels too dark.)
    static let glassOverWhite = RGB(gray: 250.0 / 255)
    static let glassOverBlack = RGB(gray: 30.0 / 255)

    /// Text, as white at these opacities (the system's label colours in
    /// dark mode are white with alpha; the placeholder is raised from the
    /// system's 0.25).
    static let primaryTextAlpha = 0.85
    static let secondaryTextAlpha = 0.55
    static let placeholderAlpha = 0.55

    /// Error text: a lighter red than the system's, which is too dark on
    /// the panel.
    static let errorText = RGB(1.0, 0.48, 0.44)

    /// The selected row (search results, output lines, Settings lists and
    /// sidebar all use it) and the panel edge, white at these. The row is
    /// kept faint so white text on it keeps 5:1.
    static let selectionAlpha = 0.12
    static let edgeAlpha = 0.15

    static func background(over glass: RGB) -> RGB {
        Contrast.over(scrim, alpha: scrimAlpha, glass)
    }

    static func white(_ alpha: Double, over background: RGB) -> RGB {
        Contrast.over(.white, alpha: alpha, background)
    }
}

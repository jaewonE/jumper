import XCTest

/// Dark mode contrast on the composited colours (DESIGN of FIX3): glass,
/// then the scrim, then text, over a white and a black window behind.
final class ContrastTests: XCTestCase {
    func testRatioArithmetic() {
        XCTAssertEqual(Contrast.ratio(.white, .black), 21, accuracy: 0.01)
        XCTAssertEqual(Contrast.ratio(.white, .white), 1, accuracy: 0.0001)
        // #767676 on white is the classic 4.5:1 gray.
        XCTAssertEqual(Contrast.ratio(RGB(gray: 118.0 / 255), .white), 4.54, accuracy: 0.02)
        let mid = Contrast.over(.white, alpha: 0.5, .black)
        XCTAssertEqual(mid.r, 0.5, accuracy: 0.0001)
    }

    /// The problem as found: white text on bare glass in front of a white
    /// window falls short.
    func testBareGlassOverWhiteWasTooLight() {
        let bg = DarkPalette.glassOverWhite
        let secondary = DarkPalette.white(DarkPalette.secondaryTextAlpha, over: bg)
        XCTAssertLessThan(Contrast.ratio(secondary, bg), 3)
    }

    /// The model reproduces what QA4 measured on screen with the previous
    /// values (scrim 0.70, selection 0.18, white window behind): panel
    /// RGB 85-90, selected row 120-121, its title 3.7:1.
    func testModelMatchesQA4Measurement() {
        let bg = Contrast.over(DarkPalette.scrim, alpha: 0.70, DarkPalette.glassOverWhite)
        XCTAssertEqual(bg.r * 255, 87.5, accuracy: 3.5)
        let selected = DarkPalette.white(0.18, over: bg)
        XCTAssertEqual(selected.r * 255, 120.5, accuracy: 6)  // the model lands 4-5 under
        let title = DarkPalette.white(DarkPalette.primaryTextAlpha, over: selected)
        XCTAssertEqual(Contrast.ratio(title, selected), 3.72, accuracy: 0.25)
    }

    private var backgrounds: [(String, RGB)] {
        [("white behind", DarkPalette.background(over: DarkPalette.glassOverWhite)),
         ("black behind", DarkPalette.background(over: DarkPalette.glassOverBlack))]
    }

    /// Body text 5:1 (the 4.5:1 target with room to spare), on the panel
    /// and on a selected row.
    func testBodyTextAtLeast5() {
        for (name, bg) in backgrounds {
            let text = DarkPalette.white(DarkPalette.primaryTextAlpha, over: bg)
            XCTAssertGreaterThanOrEqual(Contrast.ratio(text, bg), 5, name)
            let selected = DarkPalette.white(DarkPalette.selectionAlpha, over: bg)
            let onSelected = DarkPalette.white(DarkPalette.primaryTextAlpha, over: selected)
            XCTAssertGreaterThanOrEqual(Contrast.ratio(onSelected, selected), 5, "body on selection, \(name)")
        }
    }

    func testSecondaryPlaceholderHintsAndErrorAtLeast3() {
        for (name, bg) in backgrounds {
            let secondary = DarkPalette.white(DarkPalette.secondaryTextAlpha, over: bg)
            let placeholder = DarkPalette.white(DarkPalette.placeholderAlpha, over: bg)
            XCTAssertGreaterThanOrEqual(Contrast.ratio(secondary, bg), 3, "secondary, \(name)")
            XCTAssertGreaterThanOrEqual(Contrast.ratio(placeholder, bg), 3, "placeholder, \(name)")
            XCTAssertGreaterThanOrEqual(Contrast.ratio(DarkPalette.errorText, bg), 3, "error, \(name)")
            // Key hints sit on the footer bar (white 0.06) inside a keycap
            // (primary 0.13 at the top): check against the lightest of those.
            let bar = DarkPalette.white(0.06, over: bg)
            let keycap = DarkPalette.white(0.13, over: bar)
            let hint = DarkPalette.white(DarkPalette.secondaryTextAlpha, over: keycap)
            XCTAssertGreaterThanOrEqual(Contrast.ratio(hint, keycap), 3, "key hint, \(name)")
            // Secondary text on a selected row.
            let selected = DarkPalette.white(DarkPalette.selectionAlpha, over: bg)
            let onSelected = DarkPalette.white(DarkPalette.secondaryTextAlpha, over: selected)
            XCTAssertGreaterThanOrEqual(Contrast.ratio(onSelected, selected), 3, "secondary on selection, \(name)")
        }
    }

    /// Even in front of black, the selected row and the panel edge stand
    /// out from the background.
    func testSelectionAndEdgeVisibleOverBlack() {
        let bg = DarkPalette.background(over: DarkPalette.glassOverBlack)
        let selected = DarkPalette.white(DarkPalette.selectionAlpha, over: bg)
        let edge = DarkPalette.white(DarkPalette.edgeAlpha, over: bg)
        XCTAssertGreaterThanOrEqual(Contrast.ratio(selected, bg), 1.35)
        XCTAssertGreaterThanOrEqual(Contrast.ratio(edge, bg), 1.4)
        XCTAssertGreaterThanOrEqual(Contrast.ratio(edge, .black), 1.4, "edge against the black window outside")
    }

    /// The background is dark in front of white, but the scrim still lets
    /// the glass show: it is not opaque.
    func testBackgroundDarkButNotOpaque() {
        let overWhite = DarkPalette.background(over: DarkPalette.glassOverWhite)
        XCTAssertLessThan(Contrast.luminance(overWhite), 0.05)
        XCTAssertLessThan(DarkPalette.scrimAlpha, 0.9)
        let overBlack = DarkPalette.background(over: DarkPalette.glassOverBlack)
        XCTAssertNotEqual(overWhite, overBlack)
    }

    /// Provider suggestion card buttons put white text on `brandButtonColor`.
    func testProviderButtonColorsMeetContrastWithWhite() {
        for provider in AIProvider.allCases {
            XCTAssertNotNil(ActionColor.parse(provider.brandColor), provider.rawValue)
            let button = ActionColor.parse(provider.brandButtonColor)!
            XCTAssertGreaterThanOrEqual(Contrast.ratio(.white, button), 4.5, provider.rawValue)
        }
    }
}

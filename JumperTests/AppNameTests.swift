import XCTest

final class AppNameTests: XCTestCase {
    // D9
    func testPathLikeNamesFallBackToFileName() throws {
        XCTAssertNil(AppDiscovery.plausibleName("wdc/tools/Uninstall WD Discovery.app"))
        XCTAssertNil(AppDiscovery.plausibleName("Thing.app"))
        XCTAssertNil(AppDiscovery.plausibleName("  "))
        XCTAssertEqual(AppDiscovery.plausibleName(" Safari "), "Safari")

        let tmp = TempDir()
        let bundle = tmp.url.appendingPathComponent("Uninstall Thing.app")
        let plist: [String: Any] = [
            "CFBundleName": "wdc/tools/Uninstall Thing.app",
            "CFBundleIdentifier": "test.jumper.uninstall",
            "LSApplicationCategoryType": "public.app-category.utilities",
        ]
        try FileManager.default.createDirectory(at: bundle.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        XCTAssertTrue((plist as NSDictionary).write(to: bundle.appendingPathComponent("Contents/Info.plist"), atomically: true))
        let app = try XCTUnwrap(AppDiscovery.query(bundle.path, useSpotlight: false))
        XCTAssertEqual(app.englishName, "Uninstall Thing")
    }

    func testEnglishReturnsTheKeyAndMissingKoreanFallsBack() {
        let before = AppLanguage.current
        defer { AppLanguage.current = before }
        AppLanguage.current = .english
        XCTAssertEqual(L("Settings…"), "Settings…")
        XCTAssertEqual(L("Version %@", "9"), "Version 9")
        AppLanguage.current = .korean
        // The test bundle has no ko.lproj, so a key without a translation comes back as it is.
        XCTAssertEqual(L("No such text in ko.lproj"), "No such text in ko.lproj")
    }

    func testAppNameFollowsLanguageAndSearchUsesBoth() {
        let before = AppLanguage.current
        defer { AppLanguage.current = before }
        let calc = AppEntry(path: "/Applications/Calculator.app", bundleID: "x.calc", englishName: "Calculator", koreanName: "계산기")
        AppLanguage.current = .english
        XCTAssertEqual(calc.displayName, "Calculator")
        AppLanguage.current = .korean
        XCTAssertEqual(calc.displayName, "계산기")
        for lang in AppLanguage.allCases {
            AppLanguage.current = lang
            XCTAssertTrue(calc.searchNames.contains("Calculator") && calc.searchNames.contains("계산기"))
        }
        let noKorean = AppEntry(path: "/Applications/Foo.app", bundleID: nil, englishName: "Foo", koreanName: nil)
        XCTAssertEqual(noKorean.displayName, "Foo")
    }

    func testAppGridSortingFollowsLanguageAndLocalizedStandardOrder() {
        let before = AppLanguage.current
        defer { AppLanguage.current = before }

        let safari = AppEntry(path: "/Applications/Safari.app", bundleID: "com.apple.Safari",
                              englishName: "Safari", koreanName: "사파리")
        let notes = AppEntry(path: "/System/Applications/Notes.app", bundleID: "com.apple.Notes",
                             englishName: "Notes", koreanName: "메모")
        let calc = AppEntry(path: "/System/Applications/Calculator.app", bundleID: "com.apple.calculator",
                            englishName: "Calculator", koreanName: "계산기")
        let app10 = AppEntry(path: "/Applications/App 10.app", bundleID: "x.app10",
                             englishName: "App 10", koreanName: nil)
        let app2 = AppEntry(path: "/Applications/App 2.app", bundleID: "x.app2",
                            englishName: "App 2", koreanName: nil)
        let dupB = AppEntry(path: "/Applications/Z/Tool.app", bundleID: "x.tool.b",
                            englishName: "Tool", koreanName: nil)
        let dupA = AppEntry(path: "/Applications/A/Tool.app", bundleID: "x.tool.a",
                            englishName: "Tool", koreanName: nil)
        let input = [safari, app10, notes, dupB, calc, app2, dupA]

        AppLanguage.current = .english
        let en = AppEntry.sortedForGrid(input)
        XCTAssertEqual(en.map(\.englishName), ["App 2", "App 10", "Calculator", "Notes", "Safari", "Tool", "Tool"])
        XCTAssertEqual(en.suffix(2).map(\.path), ["/Applications/A/Tool.app", "/Applications/Z/Tool.app"])

        AppLanguage.current = .korean
        let ko = AppEntry.sortedForGrid(input)
        let koNames = ko.map(\.displayName)
        XCTAssertLessThan(koNames.firstIndex(of: "App 2")!, koNames.firstIndex(of: "App 10")!)
        XCTAssertLessThan(koNames.firstIndex(of: "계산기")!, koNames.firstIndex(of: "메모")!)
        XCTAssertLessThan(koNames.firstIndex(of: "메모")!, koNames.firstIndex(of: "사파리")!)
        for pair in zip(koNames, koNames.dropFirst()) {
            XCTAssertNotEqual(pair.0.localizedStandardCompare(pair.1), .orderedDescending)
        }
    }
}

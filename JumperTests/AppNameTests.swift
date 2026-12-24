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
}

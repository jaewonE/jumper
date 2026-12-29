import XCTest

final class LocalizationTests: XCTestCase {
    private static var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // JumperTests
            .deletingLastPathComponent() // jumper
    }

    func testAllLocalizedKeysExistInKoreanWithNoUnusedOrDuplicateEntries() throws {
        let sourceRoot = Self.repoRoot.appendingPathComponent("Jumper", isDirectory: true)
        let stringsURL = sourceRoot.appendingPathComponent("Resources/ko.lproj/Localizable.strings")

        let stringsContent = try String(contentsOf: stringsURL, encoding: .utf8)
        let entryRegex = try NSRegularExpression(
            pattern: #"^\s*"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;"#,
            options: [.anchorsMatchLines]
        )

        var koTable: [String: String] = [:]
        var duplicates: [String] = []
        let nsStrings = stringsContent as NSString
        for match in entryRegex.matches(in: stringsContent, range: NSRange(location: 0, length: nsStrings.length)) {
            let key = unescape(nsStrings.substring(with: match.range(at: 1)))
            let value = unescape(nsStrings.substring(with: match.range(at: 2)))
            if koTable[key] != nil {
                duplicates.append(key)
            }
            koTable[key] = value
        }

        XCTAssertTrue(duplicates.isEmpty, "Duplicate keys in ko.lproj/Localizable.strings: \(duplicates)")

        let callRegex = try NSRegularExpression(pattern: #"\bL\(\s*"((?:[^"\\]|\\.)*)""#)
        var usedKeys: Set<String> = [
            // Dynamic constant passed to L(Self.title) in SettingsWindow.swift.
            "Jumper Settings",
        ]

        let enumerator = try XCTUnwrap(FileManager.default.enumerator(
            at: sourceRoot,
            includingPropertiesForKeys: nil
        ))
        while let fileURL = enumerator.nextObject() as? URL {
            guard fileURL.pathExtension == "swift" else { continue }
            let text = try String(contentsOf: fileURL, encoding: .utf8)
            let ns = text as NSString
            for match in callRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                usedKeys.insert(unescape(ns.substring(with: match.range(at: 1))))
            }
        }

        let koKeys = Set(koTable.keys)
        let missing = usedKeys.subtracting(koKeys).sorted()
        let unused = koKeys.subtracting(usedKeys).sorted()

        XCTAssertTrue(missing.isEmpty, "Keys missing from ko.lproj/Localizable.strings:\n\(missing.joined(separator: "\n"))")
        XCTAssertTrue(unused.isEmpty, "Unused keys in ko.lproj/Localizable.strings:\n\(unused.joined(separator: "\n"))")

        // Verify format specifiers match in count between English keys and Korean values.
        let specRegex = try NSRegularExpression(pattern: #"%(?:\d+\$)?(?:@|d|ld|lld|u|f|(?:\.\d+)?f)"#)
        for (key, value) in koTable {
            let keyCount = specRegex.numberOfMatches(in: key, range: NSRange(location: 0, length: (key as NSString).length))
            let valCount = specRegex.numberOfMatches(in: value, range: NSRange(location: 0, length: (value as NSString).length))
            XCTAssertEqual(keyCount, valCount, "Format specifier count mismatch for key: \(key)")
        }
    }

    private func unescape(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: #"\n"#, with: "\n")
            .replacingOccurrences(of: #"\t"#, with: "\t")
            .replacingOccurrences(of: #"\""#, with: "\"")
            .replacingOccurrences(of: #"\\"#, with: "\\")
    }
}

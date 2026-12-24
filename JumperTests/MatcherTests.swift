import XCTest

/// The match kinds of DESIGN 5.1, case by case.
final class MatcherTests: XCTestCase {
    private func kind(_ q: String, _ name: String) -> Matcher.Kind? { Matcher.match(q, name)?.kind }

    func testWholeName() {
        XCTAssertEqual(kind("safari", "Safari"), .whole)
        XCTAssertEqual(Matcher.match("safari", "Safari")?.closeness, 1)
    }

    func testStartOfName() {
        XCTAssertEqual(kind("orb", "OrbStack"), .start)
        XCTAssertEqual(kind("Visual S", "Visual Studio Code"), .start)
    }

    func testInitialsAtCapitals() {
        XCTAssertEqual(kind("os", "OrbStack"), .initials)
        XCTAssertEqual(Matcher.initials(of: "OrbStack"), ["O", "S"])
    }

    func testInitialsOfWords() {
        XCTAssertEqual(kind("vsc", "Visual Studio Code"), .initials)
        XCTAssertEqual(kind("vc", "Visual Studio Code"), .initials)
        XCTAssertEqual(Matcher.initials(of: "my-app_name.tool"), ["m", "a", "n", "t"])
    }

    func testInitialsMixed() {
        XCTAssertEqual(kind("ij", "IntelliJ IDEA"), .initials)
    }

    func testInsideName() {
        XCTAssertEqual(kind("stack", "OrbStack"), .inside)
        XCTAssertEqual(kind("mail", "Xmail"), .inside)
    }

    func testSpreadLetters() {
        XCTAssertEqual(kind("obstack", "OrbStack"), .spread)
        XCTAssertEqual(kind("cat", "ChatGPT"), .spread)
    }

    func testNoMatch() {
        XCTAssertNil(Matcher.match("xyz", "Safari"))
        XCTAssertNil(Matcher.match("", "Safari"))
        XCTAssertNil(Matcher.match("   ", "Safari"))
        XCTAssertNil(Matcher.match("safarix", "Safari"))
    }

    func testBetterKindsWin() {
        let start = Matcher.match("orb", "OrbStack")!
        let spread = Matcher.match("obstack", "OrbStack")!
        XCTAssertTrue(Matcher.Match.isBetter(start, than: spread))
        XCTAssertFalse(Matcher.Match.isBetter(spread, than: start))
        // Within spread letters, closer together is better.
        let tight = Matcher.match("abc", "xabxc")!
        let loose = Matcher.match("abc", "axxxxbxxxxc")!
        XCTAssertGreaterThan(tight.closeness, loose.closeness)
        // Covering more of the name is better.
        XCTAssertGreaterThan(Matcher.match("mailbo", "Mailbox")!.closeness, Matcher.match("ma", "Mailbox")!.closeness)
    }

    // MARK: - Tiers (DESIGN 5.1)

    func testTiers() {
        XCTAssertEqual(Matcher.match("mail", "Mail")?.tier, .exact)
        XCTAssertEqual(Matcher.match("ma", "Mail")?.tier, .meaningful)
        XCTAssertEqual(Matcher.match("vsc", "Visual Studio Code")?.tier, .meaningful)
        XCTAssertEqual(Matcher.match("stack", "OrbStack")?.tier, .meaningful)
        XCTAssertEqual(Matcher.match("cat", "ChatGPT")?.tier, .scattered)
        XCTAssertEqual(Matcher.match("mail", "Microsoft Outlook Mail")?.tier, .meaningful)
        XCTAssertEqual(Matcher.match("mail", "Mastodon Mail")?.tier, .meaningful)
        XCTAssertEqual(Matcher.match("mail", "MacFamilyTree")?.tier, .scattered)
    }
}

final class HangulTests: XCTestCase {
    func testJamoDecomposition() {
        XCTAssertEqual(Hangul.jamo("계산기"), "ㄱㅖㅅㅏㄴㄱㅣ")
        XCTAssertEqual(Hangul.jamo("곗"), "ㄱㅖㅅ")
        // Compound finals and vowels are split.
        XCTAssertEqual(Hangul.jamo("ㄳ"), "ㄱㅅ")
        XCTAssertEqual(Hangul.jamo("ㅘ"), "ㅗㅏ")
        XCTAssertEqual(Hangul.jamo("닭"), "ㄷㅏㄹㄱ")
        XCTAssertEqual(Hangul.jamo("과"), "ㄱㅗㅏ")
        XCTAssertEqual(Hangul.jamo("ABC"), "abc")
    }

    /// Every step of typing 계산기 keeps 계산기 in the results.
    func testCalculatorWhileTyping() {
        for typed in ["ㄱ", "계", "곗", "계사", "계산", "계산ㄱ", "계산기"] {
            XCTAssertNotNil(Matcher.match(typed, "계산기"), typed)
        }
        XCTAssertEqual(Matcher.match("계산기", "계산기")?.tier, .exact)
    }

    /// Compound vowel typed one jamo at a time: 화 is ㅎ ㅗ ㅏ; while typing
    /// it reads 호 first.
    func testCompoundVowelWhileTyping() {
        // 가방 passes through 갑 while being typed.
        XCTAssertNotNil(Matcher.match("갑", "가방"))
        for typed in ["ㅎ", "호", "화", "화ㅅ", "화상"] {
            XCTAssertNotNil(Matcher.match(typed, "화상 회의"), typed)
        }
        // A compound final: 닭 typed as 달 then 닭.
        XCTAssertNotNil(Matcher.match("달", "닭갈비"))
        XCTAssertNotNil(Matcher.match("닭", "닭갈비"))
    }

    /// "Contained" starts at a character: ㄱ is not in 카카오톡 just because
    /// 톡 ends in ㄱ, but 산 is in 계산기 and 오톡 in 카카오톡.
    func testContainsStartsAtACharacter() {
        XCTAssertNil(Matcher.match("ㄱ", "카카오톡"))
        XCTAssertEqual(Matcher.match("산", "계산기")?.tier, .meaningful)
        XCTAssertEqual(Matcher.match("사", "계산기")?.tier, .meaningful)
        XCTAssertEqual(Matcher.match("오톡", "카카오톡")?.tier, .meaningful)
        XCTAssertNil(Matcher.match("ㄱㄱ", "닭갈비"))
    }

    func testDecomposedNamesAreNormalized() {
        let nfd = "계산기".decomposedStringWithCanonicalMapping
        XCTAssertNotEqual(Array(nfd.unicodeScalars).count, 3)
        XCTAssertEqual(Matcher.match("계산", nfd)?.tier, .meaningful)
        XCTAssertEqual(Matcher.match("계산기", nfd)?.tier, .exact)
    }

    /// Scattered matches use whole syllables only.
    func testScatteredHangulIsBySyllable() {
        XCTAssertEqual(Matcher.match("계기", "계산기")?.tier, .scattered)
        XCTAssertNil(Matcher.match("기산", "계산기"))
        // Jamo of 기 (ㄱ ㅣ) are scattered through 계산 일: no match.
        XCTAssertNil(Matcher.match("기", "계산 일"))
    }
}

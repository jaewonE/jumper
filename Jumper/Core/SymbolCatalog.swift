import Foundation

/// The SF Symbols an action icon can be, with their search terms.
///
/// The full list (about 9,000 names) comes from CoreGlyphs' metadata files,
/// read while Jumper runs. They are a private part of macOS, so when they
/// are missing or look different, a built-in list of common symbols is
/// used instead. Names this Mac cannot draw, and symbols Apple allows only
/// for its own products, are left out.
struct SymbolCatalog {
    let names: [String]
    /// Search terms by name, from `symbol_search.plist`.
    let keywords: [String: [String]]
    /// Whether this came from the system files.
    let isFromSystem: Bool

    static let systemDirectory = URL(fileURLWithPath:
        "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources", isDirectory: true)

    /// Fewer names than this means the files are not what they used to be.
    static let minimumSystemCount = 500

    static func load(from directory: URL = systemDirectory, isDrawable: (String) -> Bool) -> SymbolCatalog {
        func plist(_ name: String) -> Any? {
            guard let data = try? Data(contentsOf: directory.appendingPathComponent(name)) else { return nil }
            return try? PropertyListSerialization.propertyList(from: data, format: nil)
        }
        guard let availability = (plist("name_availability.plist") as? [String: Any])?["symbols"] as? [String: Any],
              availability.count >= minimumSystemCount else {
            return fallback(isDrawable: isDrawable)
        }
        let order = plist("symbol_order.plist") as? [String] ?? []
        let search = plist("symbol_search.plist") as? [String: [String]] ?? [:]
        let restricted = Set((plist("symbol_restrictions.strings") as? [String: Any] ?? [:]).keys)

        var seen = Set<String>()
        var names: [String] = []
        func consider(_ name: String) {
            guard availability[name] != nil, !restricted.contains(name), !isVariant(name),
                  seen.insert(name).inserted, isDrawable(name) else { return }
            names.append(name)
        }
        order.forEach(consider)
        availability.keys.sorted().forEach(consider)
        if names.count < minimumSystemCount { return fallback(isDrawable: isDrawable) }
        return SymbolCatalog(names: names, keywords: search, isFromSystem: true)
    }

    static func fallback(isDrawable: (String) -> Bool) -> SymbolCatalog {
        SymbolCatalog(names: builtIn.filter(isDrawable), keywords: [:], isFromSystem: false)
    }

    /// Script- and direction-specific copies (`character.book.closed.he`,
    /// `text.alignleft.rtl`) of a symbol that is listed anyway.
    static func isVariant(_ name: String) -> Bool {
        guard let last = name.split(separator: ".").last else { return false }
        return localeSuffixes.contains(String(last))
    }

    private static let localeSuffixes: Set<String> = [
        "rtl", "ar", "he", "hi", "ja", "ko", "th", "zh", "zh.traditional", "bn", "gu", "kn", "ml", "mr",
        "or", "pa", "ta", "te", "km", "my", "sat", "mni", "el", "ru", "sr", "uk", "cy", "ur", "fa",
    ]

    // MARK: - Search

    /// Names that fit `query`, best first. English matches names and their
    /// terms; Korean is turned into English words with `koreanTerms`. An
    /// empty query lists everything.
    func search(_ query: String) -> [String] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return names }
        var terms = q.split(separator: " ").map(String.init)
        let korean = Hangul.containsHangul(q)
        if korean {
            terms = Self.englishTerms(forKorean: q)
            if terms.isEmpty { return [] }
        }
        var strong: [String] = [], weak: [String] = []
        for name in names {
            switch rank(name, terms: terms, requireAll: !korean) {
            case 2: strong.append(name)
            case 1: weak.append(name)
            default: break
            }
        }
        return strong + weak
    }

    /// 2: a part of the name starts with a term. 1: only a search term
    /// does. 0: no match. With several terms (English words), all must
    /// match; translated Korean terms are alternatives.
    private func rank(_ name: String, terms: [String], requireAll: Bool) -> Int {
        let parts = name.split(separator: ".").map(String.init)
        let extra = keywords[name] ?? []
        func score(_ term: String) -> Int {
            if parts.contains(where: { $0.hasPrefix(term) }) || name.hasPrefix(term) { return 2 }
            if extra.contains(where: { $0.lowercased().hasPrefix(term) }) { return 1 }
            return 0
        }
        let scores = terms.map(score)
        if requireAll { return scores.min() ?? 0 }
        return scores.max() ?? 0
    }

    /// English words for a Korean query: every table word that the query
    /// starts (compared by jamo, so a half-typed syllable still finds
    /// 영상 from 영ㅅ), or that the query contains.
    static func englishTerms(forKorean query: String) -> [String] {
        let q = Hangul.jamo(query.replacingOccurrences(of: " ", with: ""))
        var out: [String] = []
        for (word, english) in koreanTerms {
            let w = Hangul.jamo(word)
            if w.hasPrefix(q) || (q.count >= w.count && q.contains(w)) {
                for e in english where !out.contains(e) { out.append(e) }
            }
        }
        return out
    }

    // MARK: - Built-in lists

    /// Common Korean words to English search terms.
    static let koreanTerms: [(String, [String])] = [
        ("영상", ["video", "play", "film"]), ("동영상", ["video", "play"]), ("비디오", ["video"]),
        ("음악", ["music", "headphones", "speaker"]), ("노래", ["music", "mic"]), ("소리", ["speaker", "waveform"]),
        ("음량", ["speaker"]), ("마이크", ["mic"]), ("녹음", ["record", "mic", "waveform"]),
        ("재생", ["play"]), ("정지", ["stop", "pause"]), ("일시정지", ["pause"]), ("다음", ["forward", "chevron.right"]),
        ("이전", ["backward", "chevron.left"]), ("검색", ["magnifyingglass", "search"]), ("찾기", ["magnifyingglass"]),
        ("폴더", ["folder"]), ("파일", ["doc", "folder"]), ("문서", ["doc", "text"]), ("메모", ["note", "pencil"]),
        ("노트", ["note", "book"]), ("책", ["book"]), ("사전", ["character.book", "book"]), ("번역", ["translate", "character"]),
        ("날씨", ["cloud", "sun", "weather"]), ("해", ["sun"]), ("맑음", ["sun"]), ("구름", ["cloud"]),
        ("비", ["cloud.rain", "umbrella"]), ("눈", ["snowflake", "eye"]), ("바람", ["wind"]), ("달", ["moon"]),
        ("별", ["star"]), ("번개", ["bolt"]), ("불", ["flame"]), ("온도", ["thermometer"]),
        ("시간", ["clock", "timer"]), ("시계", ["clock", "watch"]), ("타이머", ["timer"]), ("알람", ["alarm"]),
        ("달력", ["calendar"]), ("일정", ["calendar"]), ("날짜", ["calendar"]), ("오늘", ["calendar", "sun"]),
        ("사진", ["photo", "camera"]), ("이미지", ["photo"]), ("카메라", ["camera"]), ("그림", ["paintbrush", "photo"]),
        ("색", ["paintpalette", "eyedropper"]), ("색상", ["paintpalette"]), ("편집", ["pencil", "slider"]),
        ("연필", ["pencil"]), ("펜", ["pencil", "pen"]), ("지우개", ["eraser"]), ("가위", ["scissors"]),
        ("복사", ["doc.on.doc"]), ("붙여넣기", ["clipboard"]), ("클립보드", ["clipboard"]), ("삭제", ["trash"]),
        ("휴지통", ["trash"]), ("저장", ["square.and.arrow.down", "tray"]), ("다운로드", ["arrow.down", "square.and.arrow.down"]),
        ("업로드", ["arrow.up", "square.and.arrow.up"]), ("공유", ["square.and.arrow.up", "shareplay"]),
        ("링크", ["link"]), ("웹", ["globe", "safari"]), ("인터넷", ["globe", "network"]), ("지구", ["globe"]),
        ("지도", ["map"]), ("위치", ["location", "mappin"]), ("길", ["map", "signpost"]), ("집", ["house"]),
        ("홈", ["house"]), ("회사", ["building"]), ("건물", ["building"]), ("학교", ["graduationcap"]),
        ("자동차", ["car"]), ("차", ["car"]), ("버스", ["bus"]), ("기차", ["tram", "train"]), ("비행기", ["airplane"]),
        ("자전거", ["bicycle"]), ("걷기", ["figure.walk"]), ("운동", ["figure.run", "dumbbell"]), ("건강", ["heart", "cross"]),
        ("하트", ["heart"]), ("좋아요", ["hand.thumbsup", "heart"]), ("사람", ["person"]), ("사용자", ["person"]),
        ("친구", ["person.2"]), ("그룹", ["person.3"]), ("연락처", ["person.crop.circle", "book"]),
        ("메일", ["envelope"]), ("이메일", ["envelope"]), ("편지", ["envelope"]), ("메시지", ["message", "bubble"]),
        ("채팅", ["bubble", "message"]), ("대화", ["bubble"]), ("전화", ["phone"]), ("알림", ["bell"]),
        ("종", ["bell"]), ("설정", ["gearshape", "slider"]), ("도구", ["wrench", "hammer"]), ("망치", ["hammer"]),
        ("코드", ["chevron.left.forwardslash.chevron.right", "curlybraces", "terminal"]), ("터미널", ["terminal"]),
        ("개발", ["hammer", "terminal"]), ("컴퓨터", ["desktopcomputer", "laptopcomputer"]), ("노트북", ["laptopcomputer"]),
        ("키보드", ["keyboard"]), ("마우스", ["computermouse"]), ("화면", ["display", "rectangle"]), ("모니터", ["display"]),
        ("전원", ["power"]), ("배터리", ["battery"]), ("와이파이", ["wifi"]), ("블루투스", ["antenna", "dot.radiowaves"]),
        ("네트워크", ["network"]), ("서버", ["server"]), ("클라우드", ["cloud", "icloud"]), ("데이터", ["cylinder", "chart"]),
        ("차트", ["chart"]), ("그래프", ["chart"]), ("통계", ["chart"]), ("숫자", ["number"]), ("계산", ["plus.forwardslash.minus", "function"]),
        ("계산기", ["plus.forwardslash.minus"]), ("돈", ["dollarsign", "wonsign", "banknote"]), ("원", ["wonsign", "circle"]),
        ("카드", ["creditcard"]), ("결제", ["creditcard"]), ("쇼핑", ["cart", "bag"]), ("장바구니", ["cart"]),
        ("가방", ["bag"]), ("선물", ["gift"]), ("상자", ["shippingbox"]), ("택배", ["shippingbox"]),
        ("열쇠", ["key"]), ("비밀번호", ["key", "lock"]), ("잠금", ["lock"]), ("보안", ["lock.shield", "shield"]),
        ("방패", ["shield"]), ("눈동자", ["eye"]), ("보기", ["eye"]), ("숨기기", ["eye.slash"]), ("깃발", ["flag"]),
        ("북마크", ["bookmark"]), ("태그", ["tag"]), ("목록", ["list"]), ("체크", ["checkmark"]), ("확인", ["checkmark"]),
        ("완료", ["checkmark"]), ("할일", ["checklist", "checkmark"]), ("경고", ["exclamationmark.triangle"]),
        ("정보", ["info"]), ("질문", ["questionmark"]), ("도움말", ["questionmark"]), ("추가", ["plus"]),
        ("빼기", ["minus"]), ("새로고침", ["arrow.clockwise"]), ("반복", ["repeat", "arrow.2.circlepath"]),
        ("무작위", ["shuffle", "dice"]), ("주사위", ["dice"]), ("게임", ["gamecontroller"]), ("퍼즐", ["puzzlepiece"]),
        ("뉴스", ["newspaper"]), ("신문", ["newspaper"]), ("라디오", ["radio"]), ("팟캐스트", ["mic", "antenna"]),
        ("텔레비전", ["tv"]), ("티비", ["tv"]), ("영화", ["film", "popcorn"]), ("음식", ["fork.knife"]),
        ("식당", ["fork.knife"]), ("커피", ["cup.and.saucer", "mug"]), ("컵", ["cup", "mug"]), ("술", ["wineglass"]),
        ("꽃", ["leaf", "camera.macro"]), ("나무", ["tree", "leaf"]), ("잎", ["leaf"]), ("동물", ["pawprint", "hare"]),
        ("고양이", ["cat"]), ("강아지", ["dog"]), ("새", ["bird"]), ("물고기", ["fish"]), ("번호", ["number"]),
        ("글자", ["textformat", "character"]), ("텍스트", ["text", "textformat"]), ("글", ["text", "doc.text"]),
        ("인쇄", ["printer"]), ("스캔", ["scanner", "doc.viewfinder"]), ("큐알", ["qrcode"]), ("바코드", ["barcode"]),
        ("마법", ["wand", "sparkles"]), ("반짝", ["sparkles"]), ("인공지능", ["sparkles", "brain"]), ("뇌", ["brain"]),
        ("아이디어", ["lightbulb"]), ("전구", ["lightbulb"]), ("로켓", ["paperplane", "airplane"]), ("보내기", ["paperplane"]),
        ("받기", ["tray", "envelope"]), ("시작", ["play", "flag"]), ("끝", ["stop", "flag.checkered"]),
        ("유튜브", ["play.rectangle"]), ("빠르게", ["bolt", "hare"]), ("느리게", ["tortoise"]),
    ]

    /// Used when the system files cannot be read.
    static let builtIn: [String] = [
        "bolt.fill", "bolt", "wand.and.stars", "sparkles", "sparkle", "star", "star.fill", "heart", "heart.fill",
        "play.rectangle", "play.rectangle.fill", "play", "play.fill", "play.circle", "pause", "stop", "forward", "backward",
        "music.note", "music.note.list", "headphones", "speaker.wave.2", "mic", "mic.fill", "waveform", "radio",
        "film", "tv", "video", "video.fill", "camera", "camera.fill", "photo", "photo.on.rectangle",
        "magnifyingglass", "globe", "safari", "link", "network", "wifi", "antenna.radiowaves.left.and.right",
        "folder", "folder.fill", "doc", "doc.text", "doc.on.doc", "doc.on.clipboard", "clipboard", "tray", "tray.full",
        "archivebox", "shippingbox", "trash", "square.and.arrow.up", "square.and.arrow.down", "arrow.down.circle",
        "arrow.up.circle", "arrow.clockwise", "arrow.2.circlepath", "arrow.triangle.2.circlepath", "arrow.right",
        "arrow.left", "arrow.up.forward.square", "repeat", "shuffle", "dice", "number", "number.circle",
        "textformat", "character", "character.book.closed", "book", "book.closed", "books.vertical", "bookmark",
        "newspaper", "note.text", "pencil", "pencil.and.outline", "square.and.pencil", "highlighter", "eraser",
        "scissors", "paintbrush", "paintpalette", "eyedropper", "ruler", "hammer", "wrench", "wrench.and.screwdriver",
        "gearshape", "gearshape.2", "slider.horizontal.3", "terminal", "chevron.left.forwardslash.chevron.right",
        "curlybraces", "function", "plus.forwardslash.minus", "percent", "sum", "chart.bar", "chart.pie",
        "chart.line.uptrend.xyaxis", "cylinder", "server.rack", "externaldrive", "cpu", "memorychip",
        "desktopcomputer", "laptopcomputer", "display", "keyboard", "computermouse", "printer", "scanner",
        "qrcode", "barcode", "power", "battery.100", "lightbulb", "flame", "drop", "leaf", "tree",
        "sun.max", "moon", "moon.stars", "cloud", "cloud.rain", "cloud.sun", "snowflake", "wind", "thermometer",
        "umbrella", "clock", "alarm", "timer", "stopwatch", "hourglass", "calendar", "calendar.badge.plus",
        "bell", "bell.fill", "envelope", "envelope.fill", "paperplane", "paperplane.fill", "message", "bubble.left",
        "bubble.left.and.bubble.right", "phone", "person", "person.fill", "person.2", "person.3", "person.crop.circle",
        "house", "building.2", "map", "mappin", "location", "signpost.right", "car", "bus", "tram", "airplane",
        "bicycle", "figure.walk", "figure.run", "dumbbell", "cross", "pills", "stethoscope", "cart", "bag",
        "creditcard", "banknote", "dollarsign", "wonsign", "gift", "tag", "flag", "flag.checkered", "key", "lock",
        "lock.open", "lock.shield", "shield", "eye", "eye.slash", "hand.thumbsup", "hand.raised", "checkmark",
        "checkmark.circle", "checklist", "list.bullet", "xmark", "xmark.circle", "plus", "plus.circle", "minus",
        "exclamationmark.triangle", "info.circle", "questionmark.circle", "gamecontroller", "puzzlepiece",
        "cup.and.saucer", "mug", "fork.knife", "wineglass", "popcorn", "pawprint", "cat", "dog", "bird", "fish",
        "hare", "tortoise", "brain", "graduationcap", "briefcase", "suitcase", "camera.macro", "globe.asia.australia",
        "translate", "quote.bubble", "text.bubble", "square.grid.2x2", "rectangle.stack", "macwindow", "app",
    ]
}

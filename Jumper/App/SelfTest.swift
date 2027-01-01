import AppKit
import Carbon

/// Debug-only checks of the two risks in DESIGN 10 stage 0, run in a real
/// window: `JUMPER_SELFTEST=ime` types through the Korean input method into
/// Jumper's own panel (events go to the panel directly, never to another
/// app) and `JUMPER_SELFTEST=anim` plays the open and close animations
/// slowly so frames can be captured from outside. Results go to
/// `<config dir>/selftest.txt`.
enum SelfTest {
    @MainActor
    static func startIfRequested(panel: LauncherPanel, controller: LauncherController) {
        #if DEBUG
        guard let mode = ProcessInfo.processInfo.environment["JUMPER_SELFTEST"] else { return }
        let runner = SelfTestRunner(panel: panel, controller: controller)
        SelfTestRunner.current = runner
        Task { @MainActor in
            await runner.run(mode)
            NSApp.terminate(nil)
        }
        #endif
    }
}

#if DEBUG
@MainActor
final class SelfTestRunner {
    static var current: SelfTestRunner?

    let panel: LauncherPanel
    let controller: LauncherController
    private var log: [String] = []
    private let resultURL = Paths.configDirectory.appendingPathComponent("selftest.txt")

    init(panel: LauncherPanel, controller: LauncherController) {
        self.panel = panel
        self.controller = controller
    }

    private func note(_ s: String) {
        log.append(s)
        try? log.joined(separator: "\n").appending("\n").write(to: resultURL, atomically: true, encoding: .utf8)
    }

    private func sleep(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
    }

    func run(_ mode: String) async {
        note("selftest \(mode) start")
        switch mode {
        case "ime": await ime()
        case "anim": await anim()
        case "show": await show()
        default: note("unknown mode")
        }
        note("selftest end")
    }

    // MARK: - Showing the panel for screenshots

    /// Opens the panel and types `JUMPER_SELFTEST_QUERY` (plain text, no IME),
    /// for screenshots of the UI.
    private func show() async {
        // The clipboard is put back as it was at the end.
        let savedClipboard = NSPasteboard.general.string(forType: .string)
        let clipboardCount = NSPasteboard.general.changeCount
        defer {
            if NSPasteboard.general.changeCount != clipboardCount {
                NSPasteboard.general.clearContents()
                if let savedClipboard { NSPasteboard.general.setString(savedClipboard, forType: .string) }
            }
        }
        QueryFieldEditor.trace = { [weak self] s in self?.note("  trace: \(s)") }
        panel.showPanel()
        await sleep(0.6)
        for step in (ProcessInfo.processInfo.environment["JUMPER_SELFTEST_STEPS"] ?? "").components(separatedBy: "|") {
            if step.hasPrefix("paste:") {
                // What a paste does: insert through the field editor.
                let text = String(step.dropFirst(6)).replacingOccurrences(of: "\\n", with: "\n")
                (controller.queryField?.currentEditor() as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
                note("  field shows “\(fieldText)”")
            } else if step.hasPrefix("marked:") {
                // An input method that composes in marked text.
                let editor = controller.queryField?.currentEditor() as? NSTextView
                editor?.setMarkedText(String(step.dropFirst(7)), selectedRange: NSRange(location: 1, length: 0),
                                      replacementRange: NSRange(location: NSNotFound, length: 0))
                note("  marked: field “\(fieldText)” hasMarked \(editor?.hasMarkedText() ?? false) query “\(controller.state.query)”")
            } else if step.hasPrefix("ko:") {
                // Through the real input method (2-Set Korean must be the
                // current input source); keys go to the panel only.
                await type(String(step.dropFirst(3)))
                note("  typed: field “\(fieldText)” query “\(controller.state.query)”")
            } else if step.hasPrefix("shot:") {
                note("SHOT \(step.dropFirst(5))")
                await sleep(1.5)
            } else if step == "unmark" {
                (controller.queryField?.currentEditor() as? NSTextView)?.unmarkText()
            } else if step == "caret" {
                let editor = controller.queryField?.currentEditor() as? NSTextView
                note("  caret \(editor.map { NSStringFromRange($0.selectedRange()) } ?? "-") responder \(panel.firstResponder === editor) placeholder shown \(controller.state.query.isEmpty)")
            } else if step == "bs" {
                press(51, chars: "\u{7f}")
                note("  after Backspace key: query “\(controller.state.query)” field “\(fieldText)”")
            } else if step == "escape" {
                press(53, chars: "\u{1b}")
            } else if step.hasPrefix("click:") {
                let row = Int(step.dropFirst(6)) ?? 0
                clickOutputRow(row)
            } else if step == "clip" {
                note("  clipboard: \((NSPasteboard.general.string(forType: .string) ?? "nil").debugDescription.prefix(200)) selection \(controller.state.outputSelection.map(String.init) ?? "-") copied \(controller.state.copied)")
            } else if step == "copyall" {
                controller.send(.copyAll)
            } else if step == "status" {
                note("  running status shown \(controller.showsRunningStatus) panel height \(panel.frame.height) key \(panel.isKeyWindow) responder \(panel.firstResponder.map { String(describing: Swift.type(of: $0)) } ?? "nil")")
            } else if step.hasPrefix("key:") {
                let key = String(step.dropFirst(4))
                let k: LauncherKey? = ["tab": .tab, "enter": .enter, "cmdenter": .commandEnter, "down": .down, "esc": .escape][key]
                if let k { controller.send(k) }
            } else if step.hasPrefix("text:") {
                controller.queryField?.stringValue = String(step.dropFirst(5))
                controller.textChanged(String(step.dropFirst(5)))
            } else if step == "settings" {
                (NSApp.delegate as? AppCoordinator)?.showSettings(section: nil)
                // A background-launched test process may not be allowed to
                // come forward; lift the window so it can be captured.
                NSApp.windows.first { $0.title == L(SettingsWindow.title) }?.level = NSWindow.Level(NSWindow.Level.floating.rawValue + 1)
            } else if step == "chip" {
                // Clicks the first routine chip; a running one must not react.
                if let item = controller.state.routineActivity.first { controller.clickRoutineChip(item.routine) }
            } else if step == "access" {
                controller.openFullDiskAccessGuide(controller.store.routines.first?.id)
            } else if step.hasPrefix("wait:") {
                await sleep(Double(step.dropFirst(5)) ?? 1)
            }
            await sleep(0.4)
            let names = controller.state.results.prefix(6).map { item -> String in
                switch item {
                case .app(let a): return a.displayName
                case .action(let a): return "[\(a.name)]"
                case .web(let q): return "web(\(q))"
                }
            }
            note("  routines \(controller.state.routineActivity.map { "\($0.routine.name) \($0.status)" })")
            note("step \(step): phase \(controller.state.phase) query “\(controller.state.query)” pinned \(controller.state.pinned?.name ?? "-") results \(names) output \(controller.state.output.map { o in "lines \(o.lines.count), first “\(o.lines.first?.prefix(40) ?? "")”, answer \(o.answer?.prefix(80).description ?? "-"), error \(o.error?.prefix(120).description ?? "-")" } ?? "-")")
        }
        await sleep(Double(ProcessInfo.processInfo.environment["JUMPER_SELFTEST_HOLD"] ?? "") ?? 3)
    }

    // MARK: - Animation

    private func anim() async {
        note("slowmo \(PanelAnimator.slowMotion)")
        let window = panel
        note("screen \(NSStringFromRect(NSScreen.main?.frame ?? .zero))")
        panel.showPanel()
        note("open-start frame \(NSStringFromRect(window.frame)) t=\(CACurrentMediaTime())")
        // Key status arrives at once, before the animation ends.
        await sleep(0.05)
        note("isKey after 50ms: \(window.isKeyWindow) alpha \(window.alphaValue)")
        await sleep(0.12 * PanelAnimator.slowMotion + 1.5)
        note("open-end alpha \(window.alphaValue) t=\(CACurrentMediaTime())")
        panel.hidePanel()
        note("close-start t=\(CACurrentMediaTime())")
        await sleep(0.04 * PanelAnimator.slowMotion)
        note("mid-close alpha \(window.alphaValue) progress \(panel.animator.progress); reopening")
        panel.toggle()
        await sleep(0.12 * PanelAnimator.slowMotion + 1.5)
        note("reopened alpha \(window.alphaValue) visible \(window.isVisible) progress \(panel.animator.progress)")
        panel.hidePanel()
        await sleep(0.08 * PanelAnimator.slowMotion + 1)
        note("closed visible \(window.isVisible)")
    }

    // MARK: - Hangul composition with Enter and Tab

    /// ANSI key codes for the letters used by 2-Set Korean.
    private static let keyCodes: [Character: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32,
        "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
    ]

    /// A mouse click on output row `row`, handed to the panel.
    private func clickOutputRow(_ row: Int) {
        // Query bar, hairline, the list's top inset, then whole rows.
        let fromTop = Metrics.barHeight + 0.5 + Metrics.gutter
            + CGFloat(row) * (Metrics.outputRow + Metrics.rowGap) + Metrics.outputRow / 2
        let point = NSPoint(x: 200, y: panel.frame.height - fromTop)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let e = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                          timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: panel.windowNumber, context: nil,
                                          eventNumber: 0, clickCount: 1, pressure: 1) {
                panel.sendEvent(e)
            }
        }
        note("  clicked output row \(row) at \(NSStringFromPoint(point))")
    }

    private func press(_ keyCode: UInt16, chars: String, shift: Bool = false) {
        // Built from CGEvents, like hardware events, but handed to the panel
        // directly: nothing is posted to the system or other apps.
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            guard let cg = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down) else { continue }
            if shift { cg.flags = .maskShift }
            guard let e = NSEvent(cgEvent: cg) else { continue }
            panel.sendEvent(e)
        }
    }

    private func type(_ latin: String) async {
        for c in latin {
            let lower = Character(c.lowercased())
            press(Self.keyCodes[lower]!, chars: String(lower), shift: c.isUppercase)
            await sleep(0.05)
        }
    }

    private func pressEnter() { press(36, chars: "\r") }
    private func pressTab() { press(48, chars: "\t") }
    private func pressEscape() { press(53, chars: "\u{1b}") }

    private var fieldText: String {
        (controller.queryField?.currentEditor() as? NSTextView)?.string ?? controller.queryField?.stringValue ?? ""
    }

    private func inputSource(id: String) -> TISInputSource? {
        let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] else { return nil }
        return list.first
    }

    private func sourceID(_ s: TISInputSource) -> String {
        guard let p = TISGetInputSourceProperty(s, kTISPropertyInputSourceID) else { return "?" }
        return Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String
    }

    private func ime() async {
        // A scratch action that logs each run.
        let logFile = Paths.configDirectory.appendingPathComponent("runs.log")
        try? FileManager.default.removeItem(at: logFile)
        let echoName = "에코"
        if controller.store.action(named: echoName) == nil {
            _ = try? controller.store.add(
                ActionManifest(name: echoName, input: .optional, runner: .bash, entry: "main.sh"),
                script: "printf '%s\\n' \"$1\" >> '\(logFile.path)'\nprintf '%s\\n' \"$1\"\n"
            )
        }
        controller.store.reload()

        let original = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
        note("original input source \(sourceID(original))")
        guard let korean = inputSource(id: "com.apple.inputmethod.Korean.2SetKorean") else {
            note("FAIL 2-Set Korean input source not available")
            return
        }
        QueryFieldEditor.trace = { [weak self] s in self?.note("  trace: \(s)") }

        panel.showPanel()
        await sleep(0.5)
        note("panel key: \(panel.isKeyWindow), first responder: \(String(describing: Swift.type(of: panel.firstResponder!)))")
        TISSelectInputSource(korean)
        await sleep(0.3)
        defer { TISSelectInputSource(original) }

        // 1. Search while composing 계산기: Calculator must stay first.
        note("== 1. typing 계산기 (rPtksrl)")
        var allVisible = true
        for c in "rPtksrl" {
            await type(String(c))
            await sleep(0.1)
            let names = controller.state.results.map { item -> String in
                if case .app(let a) = item { return a.englishName }
                if case .action(let a) = item { return "action " + a.name }
                return "web"
            }
            let position = names.firstIndex(of: "Calculator")
            let marked = (controller.queryField?.currentEditor() as? NSTextView)?.hasMarkedText() ?? false
            note("  marked \(marked) field “\(fieldText)” query “\(controller.state.query)” calculator at \(position.map(String.init) ?? "-") of \(names.count); first: \(names.first ?? "none")")
            if (position ?? 99) >= Metrics.visibleRows { allVisible = false }
        }
        note(allVisible ? "PASS calculator visible at every step" : "FAIL calculator not visible at some step")
        pressEscape()
        await sleep(0.2)
        pressEscape()
        await sleep(0.2)
        if !panel.isShown { panel.showPanel(); await sleep(0.4) }
        controller.queryField?.stringValue = ""
        controller.textChanged("")

        // 2. Tab while composing the last syllable of 에코 pins the action.
        note("== 2. 에코 (dpzh) + Tab while composing")
        await type("dpzh")
        await sleep(0.1)
        note("  before Tab: field “\(fieldText)” marked \((controller.queryField?.currentEditor() as? NSTextView)?.hasMarkedText() ?? false)")
        pressTab()
        await sleep(0.4)
        let pinnedName = controller.state.pinned?.name ?? "nil"
        note("  after Tab: pinned \(pinnedName) field “\(fieldText)” phase \(controller.state.phase)")
        note(pinnedName == echoName && fieldText.isEmpty ? "PASS Tab pinned 에코 once" : "FAIL Tab")

        // 3. Enter while composing the last syllable of 로파이 runs it once.
        note("== 3. 로파이 (fhvkdl) + Enter while composing")
        await type("fhvkdl")
        await sleep(0.1)
        note("  before Enter: field “\(fieldText)” marked \((controller.queryField?.currentEditor() as? NSTextView)?.hasMarkedText() ?? false)")
        pressEnter()
        await sleep(1.5)
        let runs = (try? String(contentsOf: logFile, encoding: .utf8)) ?? ""
        let runLines = runs.split(separator: "\n").map(String.init)
        note("  runs: \(runLines) output: \(controller.state.output?.lines ?? [])")
        note(runLines == ["로파이"] ? "PASS Enter ran 로파이 exactly once" : "FAIL Enter")

        // 4. Enter right after a committed syllable (not composing).
        note("== 4. Escape output, 가 + space-less Enter after commit")
        pressEscape()
        await sleep(0.2)
        controller.queryField?.stringValue = ""
        controller.textChanged("")
        try? FileManager.default.removeItem(at: logFile)
        await type("rk")
        pressEnter()
        await sleep(1.5)
        let runs2 = ((try? String(contentsOf: logFile, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        note("  runs: \(runs2)")
        note(runs2 == ["가"] ? "PASS 가 Enter once" : "FAIL 가 Enter")

        // 5. Enter on the search list while composing: opens the first item once.
        note("== 5. search 에코 + Enter while composing runs the action from the list")
        pressEscape(); await sleep(0.2)
        pressEscape(); await sleep(0.2)
        if !panel.isShown { panel.showPanel(); await sleep(0.4) }
        try? FileManager.default.removeItem(at: logFile)
        await type("dpzh")
        pressEnter()
        await sleep(1.5)
        let runs3 = (try? String(contentsOf: logFile, encoding: .utf8)) ?? "<none>"
        note("  log: \(runs3.debugDescription) (one empty line is one run without input)")
        note(runs3 == "\n" ? "PASS list Enter ran once" : "FAIL list Enter")

        QueryFieldEditor.trace = nil
        panel.hidePanel()
        await sleep(0.3)
    }
}
#endif

import XCTest

final class FirstScreenNavigationTests: XCTestCase {
    private let actNone = testAction("uuid", input: .none)
    private let actOpt = testAction("youtube", input: .optional)
    private let actReq = testAction("translate", input: .required)

    private func makeApps(_ count: Int) -> [AppEntry] {
        (0..<count).map { i in
            AppEntry(
                path: "/Applications/App\(i).app",
                bundleID: "com.test.app\(i)",
                englishName: "App\(i)",
                koreanName: nil
            )
        }
    }

    private func makeFailureAlert(
        ids: [String] = ["routine/fx"],
        at: Date = Date(timeIntervalSince1970: 1_800_000_000),
        hiddenSuccesses: [RoutineAlert.SuccessSnapshot] = []
    ) -> RoutineAlert {
        RoutineAlert(
            kind: .failure,
            message: "2026-12-29 09:00:04: “fx” routine failed.",
            routineIDs: ids,
            shownFailures: ids.map { RoutineAlert.FailureSnapshot(routineID: $0, at: at) },
            consumedSuccesses: hiddenSuccesses
        )
    }

    private func makeSuccessAlert(
        ids: [String] = ["routine/fx"],
        count: Int = 1,
        lastAt: Date = Date(timeIntervalSince1970: 1_800_000_000)
    ) -> RoutineAlert {
        RoutineAlert(
            kind: .success,
            message: "2026-12-29 09:00:04: “fx” routine succeeded.",
            routineIDs: ids,
            shownFailures: [],
            consumedSuccesses: ids.map { RoutineAlert.SuccessSnapshot(routineID: $0, count: count, lastAt: lastAt) }
        )
    }

    private func makeState(
        alert: RoutineAlert? = nil,
        actions: [Action] = [],
        apps: [AppEntry] = [],
        showsAppGrid: Bool = true
    ) -> LauncherState {
        let allActions = [Action.make] + actions
        var s = LauncherState(
            search: { q in
                let candidates: [SearchCandidate<ResultItem>] =
                    apps.map { SearchCandidate(item: .app($0), names: $0.searchNames, usage: UsageStats()) }
                    + allActions.map { SearchCandidate(item: .action($0), names: [$0.name], usage: UsageStats()) }
                var list = SearchRanker.rank(q, candidates).map(\.item)
                list.append(.web(q))
                return list
            },
            actions: { allActions }
        )
        s.setAlert(alert)
        s.updateFirstScreen(actions: actions, apps: apps, showsAppGrid: showsAppGrid, gridColumns: 6)
        return s
    }

    // MARK: - All 8 combinations of (alert, actions, grid)

    func testArrowTableAcrossAll8SectionCombinations() {
        let alert = makeFailureAlert()
        let actions = [actNone, actOpt, actReq]
        let apps = makeApps(8)

        for hasAlert in [false, true] {
            for hasActions in [false, true] {
                for hasGrid in [false, true] {
                    var s = makeState(
                        alert: hasAlert ? alert : nil,
                        actions: hasActions ? actions : [],
                        apps: hasGrid ? apps : [],
                        showsAppGrid: hasGrid
                    )
                    let tag = "alert=\(hasAlert) actions=\(hasActions) grid=\(hasGrid)"

                    // Build the exact vertical order expected for this combination.
                    var expectedDown: [FirstScreenFocus] = []
                    if hasAlert { expectedDown.append(.alert) }
                    if hasActions { expectedDown.append(.action(0)) }
                    if hasGrid { expectedDown.append(.app(0)) }

                    XCTAssertEqual(s.focus, .input, tag)
                    _ = s.handle(.up)
                    XCTAssertEqual(s.focus, .input, "Up from input stays on input (\(tag))")

                    // Step down through every present section.
                    for expected in expectedDown {
                        _ = s.handle(.down)
                        XCTAssertEqual(s.focus, expected, tag)
                        XCTAssertTrue(s.isCursorHidden, "Cursor hidden while below input (\(tag))")
                        XCTAssertFalse(s.isFieldReadOnly, "Typing still allowed while navigating first screen (\(tag))")
                    }

                    // If grid is present (8 apps = 2 rows), one more Down moves to row 2 (index 6).
                    if hasGrid {
                        _ = s.handle(.down)
                        XCTAssertEqual(s.focus, .app(6), tag)
                        // Already on last row -> Down stays put.
                        _ = s.handle(.down)
                        XCTAssertEqual(s.focus, .app(6), tag)
                        // Step back up to row 0.
                        _ = s.handle(.up)
                        XCTAssertEqual(s.focus, .app(0), tag)
                    } else if let last = expectedDown.last {
                        // No grid -> extra Down stays at the bottom section.
                        _ = s.handle(.down)
                        XCTAssertEqual(s.focus, last, tag)
                    }

                    // Step back up all the way to `.input`.
                    for expected in expectedDown.dropLast().reversed() {
                        _ = s.handle(.up)
                        XCTAssertEqual(s.focus, expected, tag)
                    }
                    if !expectedDown.isEmpty {
                        _ = s.handle(.up)
                    }
                    XCTAssertEqual(s.focus, .input, tag)
                    XCTAssertFalse(s.isCursorHidden, tag)
                }
            }
        }
    }

    // MARK: - Grid edges & remembering last action index

    func testGridArrowsClampShortLastRowStopAtRowEndsAndRememberLastAction() {
        // 14 apps -> row 0: 0..5, row 1: 6..11, row 2: 12..13.
        var s = makeState(alert: makeFailureAlert(), actions: [actNone, actOpt, actReq], apps: makeApps(14))

        // Down to alert -> Down to action(0) -> Right twice to action(2) -> extra Right stops at action(2).
        _ = s.handle(.down)
        XCTAssertEqual(s.focus, .alert)
        _ = s.handle(.down)
        XCTAssertEqual(s.focus, .action(0))
        _ = s.handle(.left)
        XCTAssertEqual(s.focus, .action(0), "Left at first action stops")
        _ = s.handle(.right)
        _ = s.handle(.right)
        XCTAssertEqual(s.focus, .action(2))
        _ = s.handle(.right)
        XCTAssertEqual(s.focus, .action(2), "Right at last action stops")

        // Down from action(2) always lands on grid's first tile app(0).
        _ = s.handle(.down)
        XCTAssertEqual(s.focus, .app(0))
        _ = s.handle(.left)
        XCTAssertEqual(s.focus, .app(0), "Left at row start stops")

        // Move to end of row 0 (index 5) -> extra Right stops at 5 (no wrap to 6).
        for _ in 0..<6 { _ = s.handle(.right) }
        XCTAssertEqual(s.focus, .app(5))

        // Down from col 5 on row 0 -> col 5 on row 1 (index 11).
        _ = s.handle(.down)
        XCTAssertEqual(s.focus, .app(11))

        // Down from col 5 on row 1 -> short last row has no col 5, so clamps to last app (index 13)!
        _ = s.handle(.down)
        XCTAssertEqual(s.focus, .app(13))
        _ = s.handle(.right)
        XCTAssertEqual(s.focus, .app(13), "Right at last app stops")
        _ = s.handle(.down)
        XCTAssertEqual(s.focus, .app(13), "Down on last row stays put")

        // Left to index 12 -> extra Left stops at col 0 of row 2 (no wrap to index 11).
        _ = s.handle(.left)
        XCTAssertEqual(s.focus, .app(12))
        _ = s.handle(.left)
        XCTAssertEqual(s.focus, .app(12))

        // Up twice back to row 0 (index 0), then Up from row 0 restores lastActionIndex == 2!
        _ = s.handle(.up)
        XCTAssertEqual(s.focus, .app(6))
        _ = s.handle(.up)
        XCTAssertEqual(s.focus, .app(0))
        _ = s.handle(.up)
        XCTAssertEqual(s.focus, .action(2), "Up from grid row 0 returns to the last selected action chip")
    }

    // MARK: - Tab, Esc, Backspace, Enter by action input type

    func testTabPinsMakeFromEveryFirstScreenFocusAndEscReturnsToInputFirst() {
        let alert = makeFailureAlert()
        let actions = [actNone, actOpt]
        let apps = makeApps(4)

        for targetStep in 0...3 {
            var s = makeState(alert: alert, actions: actions, apps: apps)
            for _ in 0..<targetStep { _ = s.handle(.down) }
            // Esc returns to input when below input; closes when on input.
            if targetStep == 0 {
                XCTAssertEqual(s.handle(.escape), [.close])
            } else {
                XCTAssertEqual(s.handle(.escape), [])
                XCTAssertEqual(s.focus, .input)
            }
            // Move back down and press Tab -> always pins `make`.
            for _ in 0..<targetStep { _ = s.handle(.down) }
            XCTAssertEqual(s.handle(.tab), [])
            XCTAssertEqual(s.pinned, Action.make)
            XCTAssertEqual(s.phase, .pinned)
            XCTAssertEqual(s.focus, .input)
        }
    }

    func testEnterOnActionStripMatchesActionInputModesAndAppOpens() {
        let apps = makeApps(2)
        // input: .none -> runs immediately
        var s1 = makeState(actions: [actNone, actOpt, actReq], apps: apps)
        _ = s1.handle(.down)
        XCTAssertEqual(s1.handle(.enter), [.run(actNone, input: nil)])
        XCTAssertEqual(s1.focus, .input)

        // input: .optional -> runs immediately with nil input
        var s2 = makeState(actions: [actNone, actOpt, actReq], apps: apps)
        _ = s2.handle(.down)
        _ = s2.handle(.right)
        XCTAssertEqual(s2.handle(.enter), [.run(actOpt, input: nil)])

        // input: .required -> pins without running
        var s3 = makeState(actions: [actNone, actOpt, actReq], apps: apps)
        _ = s3.handle(.down)
        _ = s3.handle(.right)
        _ = s3.handle(.right)
        XCTAssertEqual(s3.handle(.enter), [])
        XCTAssertEqual(s3.pinned, actReq)
        XCTAssertEqual(s3.phase, .pinned)

        // App -> opens and closes
        var s4 = makeState(actions: [actNone], apps: apps)
        _ = s4.handle(.down) // action(0)
        _ = s4.handle(.down) // app(0)
        _ = s4.handle(.right) // app(1)
        XCTAssertEqual(s4.handle(.enter), [.openApp(apps[1]), .close])
    }

    func testShrinkingListOrTypingResetsFocusToInput() {
        var s = makeState(alert: makeFailureAlert(), actions: [actNone, actOpt, actReq], apps: makeApps(6))
        _ = s.handle(.down) // alert
        _ = s.handle(.down) // action(0)
        _ = s.handle(.right)
        _ = s.handle(.right) // action(2)
        XCTAssertEqual(s.focus, .action(2))

        // List shrinks to 2 actions -> focus returns to input.
        s.updateFirstScreen(actions: [actNone, actOpt])
        XCTAssertEqual(s.focus, .input)

        // Focus on app, turn off grid -> focus returns to input.
        _ = s.handle(.down) // alert
        _ = s.handle(.down) // action(0)
        _ = s.handle(.down) // app(0)
        XCTAssertEqual(s.focus, .app(0))
        s.updateFirstScreen(showsAppGrid: false)
        XCTAssertEqual(s.focus, .input)

        // Focus on alert, typing Hangul jamo resets focus to input immediately.
        _ = s.handle(.down)
        XCTAssertEqual(s.focus, .alert)
        s.setQuery("ㅎ")
        XCTAssertEqual(s.focus, .input)
        s.setQuery("하")
        XCTAssertEqual(s.focus, .input)
    }

    // MARK: - Alert visibility, dismissal, restart persistence, and Hangul typing

    func testSuccessAlertDisappearsPermanentlyOnTypingWhileFailurePersistsDuringSearch() {
        // Success alert vanishes permanently once typed (after it was shown), even after deleting the query.
        var s = makeState(alert: makeSuccessAlert(), actions: [actNone], apps: makeApps(2))
        XCTAssertNotNil(s.visibleAlert)
        XCTAssertEqual(s.consumeVisibleAlertIfNeeded().map(\.routineID), ["routine/fx"])
        _ = s.handle(.down)
        XCTAssertEqual(s.focus, .alert)
        s.setQuery("y")
        XCTAssertNil(s.visibleAlert)
        XCTAssertEqual(s.focus, .input)
        s.setQuery("")
        XCTAssertNil(s.visibleAlert, "Cleared success alert must not return when input is emptied")

        // Failure alert stays visible during search, hides while pinned/running/output, returns on Esc.
        let fail = makeFailureAlert()
        var f = makeState(alert: fail, actions: [actOpt], apps: makeApps(2))
        XCTAssertEqual(f.visibleAlert, fail)
        f.setQuery("you")
        XCTAssertEqual(f.visibleAlert, fail, "Failure alert remains visible while typing search query")
        _ = f.handle(.tab) // pins youtube
        XCTAssertEqual(f.pinned, actOpt)
        XCTAssertNil(f.visibleAlert, "Failure alert hides while pinned")
        _ = f.handle(.escape) // unpins back to search
        XCTAssertEqual(f.visibleAlert, fail, "Failure alert reappears when returning to search")

        // Backspace on focused failure alert dismisses it and emits dismissAlert.
        _ = f.handle(.down)
        XCTAssertEqual(f.focus, .alert)
        XCTAssertEqual(f.handle(.backspaceOnEmpty), [.dismissAlert(fail)])
        XCTAssertNil(f.visibleAlert)
        XCTAssertEqual(f.focus, .input)
    }

    func testDismissAlertAcknowledgesOnlyDisplayedRoutinesAndPersistsAcrossRestart() throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let r1 = try store.add(ActionManifest(name: "fx", runner: .bash, entry: "main.sh"), kind: .routine, script: "true")
        let r2 = try store.add(ActionManifest(name: "news", runner: .bash, entry: "main.sh"), kind: .routine, script: "true")
        let stateStore = RoutineStateStore()
        let t1 = Date(timeIntervalSince1970: 1_800_000_000)

        // r1 fails before panel opens.
        stateStore.updateState(for: r1.directory!) {
            $0.recordRun(outcome: ActionOutcome(kind: .failure("err"), output: "", errorOutput: "boom"),
                         startedAt: t1, finishedAt: t1, scheduled: true, scheduledFor: t1)
        }
        let shownAlert = try XCTUnwrap(RoutineAlert.summarize([
            RoutineAlertItem(routineID: r1.id, name: r1.name, state: stateStore.loadState(for: r1.directory!)),
            RoutineAlertItem(routineID: r2.id, name: r2.name, state: stateStore.loadState(for: r2.directory!)),
        ]))
        XCTAssertEqual(shownAlert.routineIDs, [r1.id])

        // While panel is open, r2 ALSO fails.
        stateStore.updateState(for: r2.directory!) {
            $0.recordRun(outcome: ActionOutcome(kind: .failure("err"), output: "", errorOutput: "boom2"),
                         startedAt: t1 + 5, finishedAt: t1 + 5, scheduled: true, scheduledFor: t1 + 5)
        }

        // Clicking X on shownAlert only acknowledges shownAlert.shownFailures (r1 up to t1), NOT r2!
        let ackItems = shownAlert.shownFailures.compactMap { snap -> (directory: URL, upTo: Date)? in
            guard let dir = store.routine(id: snap.routineID)?.directory else { return nil }
            return (dir, snap.at)
        }
        stateStore.acknowledgeFailures(ackItems)

        // Fresh store (simulating restart): r1 stays acknowledged, r2 is still unseen!
        let restarted = RoutineStateStore()
        let nextAlert = try XCTUnwrap(RoutineAlert.summarize([
            RoutineAlertItem(routineID: r1.id, name: r1.name, state: restarted.loadState(for: r1.directory!)),
            RoutineAlertItem(routineID: r2.id, name: r2.name, state: restarted.loadState(for: r2.directory!)),
        ]))
        XCTAssertEqual(nextAlert.routineIDs, [r2.id])
    }

    func testAlertClickAndEnterProduceOpenAlertAndSuccessAlertClearsOnOpen() {
        let succ = makeSuccessAlert()
        var s = makeState(alert: succ)
        _ = s.handle(.down)
        XCTAssertEqual(s.handle(.enter), [.openAlert(succ)])
        XCTAssertNil(s.visibleAlert)

        let fail = makeFailureAlert()
        var f = makeState(alert: fail)
        _ = f.handle(.down)
        XCTAssertEqual(f.handle(.enter), [.openAlert(fail)])
    }

    func testHangulCompositionNeverInterceptsArrowKeysAndHorizontalArrowsStayInInput() {
        var s = makeState(alert: makeFailureAlert(), actions: [actNone, actOpt], apps: makeApps(6))

        // On `.input`, left/right belong to the text field; up/down belong to navigation.
        XCTAssertNil(s.directionalKey(.left, composing: false))
        XCTAssertNil(s.directionalKey(.right, composing: false))
        XCTAssertEqual(s.directionalKey(.down, composing: false), .down)
        XCTAssertEqual(s.directionalKey(.up, composing: false), .up)

        // While composing Hangul, NO arrow key is intercepted anywhere!
        for dir in [LauncherKey.up, .down, .left, .right] {
            XCTAssertNil(s.directionalKey(dir, composing: true))
        }

        // Move to action strip -> now left/right ARE intercepted when not composing,
        // still NOT intercepted when composing.
        _ = s.handle(.down) // alert
        _ = s.handle(.down) // action(0)
        XCTAssertEqual(s.directionalKey(.right, composing: false), .right)
        XCTAssertEqual(s.directionalKey(.left, composing: false), .left)
        XCTAssertNil(s.directionalKey(.right, composing: true))
        XCTAssertNil(s.directionalKey(.left, composing: true))
    }

    // MARK: - Stage 4A: Success alert only disappears/consumes once actually shown

    func testLeftoverQueryPreservesUnseenSuccessAlertUntilClearedToFirstScreen() {
        var s = makeState(actions: [actOpt], apps: makeApps(2))
        // Panel closes with leftover query "calc", then reopens with a new success alert.
        s.setQuery("calc")
        s.didHide()
        s.prepareForShow()
        let succ = makeSuccessAlert()
        s.setAlert(succ)

        // Not visible yet because leftover query is still in the field -> NOT consumed.
        XCTAssertNil(s.visibleAlert)
        XCTAssertEqual(s.consumeVisibleAlertIfNeeded(), [])
        XCTAssertFalse(s.alertConsumed)

        // Deleting the leftover query character by character must NOT discard the never-shown success alert.
        s.setQuery("cal")
        XCTAssertNil(s.visibleAlert)
        XCTAssertEqual(s.consumeVisibleAlertIfNeeded(), [])
        s.setQuery("ca")
        XCTAssertNil(s.visibleAlert)
        s.setQuery("c")
        XCTAssertNil(s.visibleAlert)

        // Clearing to empty reveals the first screen -> success alert appears and is consumed ONCE!
        s.setQuery("")
        XCTAssertEqual(s.visibleAlert, succ, "Success alert must appear when leftover query is cleared to first screen")
        XCTAssertEqual(s.consumeVisibleAlertIfNeeded(), succ.consumedSuccesses)
        XCTAssertTrue(s.alertConsumed)
        XCTAssertEqual(s.consumeVisibleAlertIfNeeded(), [], "Must only consume once per alert snapshot")

        // Now typing makes the already-shown success alert vanish permanently.
        s.setQuery("y")
        XCTAssertNil(s.visibleAlert)
        s.setQuery("")
        XCTAssertNil(s.visibleAlert, "Once seen and typed away, success alert must not return")
    }

    func testAlertsNotConsumedWhenOpenedIntoOutputOrBusyUntilActuallyShown() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let hidden = [RoutineAlert.SuccessSnapshot(routineID: "routine/weather", count: 2, lastAt: t0)]
        let failWithHidden = makeFailureAlert(ids: ["routine/fx"], at: t0, hiddenSuccesses: hidden)
        let succ = makeSuccessAlert(ids: ["routine/weather"], count: 2, lastAt: t0)

        // 1. Opened into unseen output with a success alert -> NOT consumed until returning to first screen.
        var sOut = makeState(actions: [actOpt], apps: makeApps(2))
        sOut.pin(actOpt)
        _ = sOut.runFinished(actOpt, outcome: ActionOutcome(kind: .success, output: "done\n", errorOutput: ""), visible: false)
        sOut.prepareForShow()
        sOut.setAlert(succ)
        XCTAssertEqual(sOut.phase, .output)
        XCTAssertNil(sOut.visibleAlert)
        XCTAssertEqual(sOut.consumeVisibleAlertIfNeeded(), [])
        // Esc clears output -> still pinned -> still not visible.
        _ = sOut.handle(.escape)
        XCTAssertEqual(sOut.phase, .pinned)
        XCTAssertNil(sOut.visibleAlert)
        XCTAssertEqual(sOut.consumeVisibleAlertIfNeeded(), [])
        // Second Esc unpins -> first screen -> NOW visible and consumed!
        _ = sOut.handle(.escape)
        XCTAssertEqual(sOut.visibleAlert, succ)
        XCTAssertEqual(sOut.consumeVisibleAlertIfNeeded(), succ.consumedSuccesses)

        // 2. Opened while `making` with a failure alert hiding successes -> NOT consumed while hidden.
        var sMake = makeState(actions: [actOpt], apps: makeApps(2))
        sMake.pin(Action.make)
        sMake.setQuery("make something")
        _ = sMake.handle(.enter)
        XCTAssertEqual(sMake.phase, .making(.generating))
        sMake.prepareForShow()
        sMake.setAlert(failWithHidden)
        XCTAssertNil(sMake.visibleAlert)
        XCTAssertEqual(sMake.consumeVisibleAlertIfNeeded(), [])

        // 3. Opened with leftover search query and a failure alert hiding successes ->
        //    failure alert IS visible during search, so hidden successes ARE consumed immediately.
        var sSearchFail = makeState(actions: [actOpt], apps: makeApps(2))
        sSearchFail.setQuery("you")
        sSearchFail.didHide()
        sSearchFail.prepareForShow()
        sSearchFail.setAlert(failWithHidden)
        XCTAssertEqual(sSearchFail.visibleAlert, failWithHidden)
        XCTAssertEqual(sSearchFail.consumeVisibleAlertIfNeeded(), hidden)
    }
}

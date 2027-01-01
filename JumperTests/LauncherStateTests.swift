import XCTest

/// The transitions of DESIGN 4 and the walkthrough of 6.6.
final class LauncherStateTests: XCTestCase {
    let youtube = testAction("YouTube")
    let uuid3 = testAction("uuid-v3", input: .none)
    let uuid4 = testAction("uuid-v4", input: .none)
    let translate = testAction("translate", input: .required)
    let calculator = AppEntry(path: "/System/Applications/Calculator.app", bundleID: "com.apple.calculator",
                              englishName: "Calculator", koreanName: "계산기")
    let uuidApp = AppEntry(path: "/Applications/UUID-Generator.app", bundleID: "x.uuid",
                           englishName: "UUID-Generator", koreanName: nil)

    func makeState() -> LauncherState {
        let actions = [Action.make, youtube, uuid3, uuid4, translate]
        let apps = [calculator, uuidApp]
        return LauncherState(
            search: { q in
                var items: [ResultItem] = []
                let candidates: [SearchCandidate<ResultItem>] =
                    apps.map { SearchCandidate(item: .app($0), names: $0.searchNames, usage: UsageStats()) }
                    + actions.map { SearchCandidate(item: .action($0), names: [$0.name], usage: UsageStats()) }
                items = SearchRanker.rank(q, candidates).map(\.item)
                items.append(.web(q))
                return items
            },
            actions: { actions }
        )
    }

    /// The F3 hint shows on the first screen only and goes with the first
    /// character, composing jamo and a space included.
    func testSettingsHintOnlyOnTheEmptyFirstScreen() {
        var s = makeState()
        XCTAssertTrue(s.showsSettingsHint)
        for typed in ["a", "ㄱ", " ", "가"] {
            s.setQuery(typed)
            XCTAssertFalse(s.showsSettingsHint, typed)
            s.setQuery("")
            XCTAssertTrue(s.showsSettingsHint, "back after clearing \(typed)")
        }
        s.setQuery("you")
        _ = s.handle(.tab)
        XCTAssertNotNil(s.pinned)
        XCTAssertFalse(s.showsSettingsHint, "pinned")
        _ = s.handle(.enter)
        _ = s.runFinished(youtube, outcome: ActionOutcome(kind: .success, output: "line", errorOutput: ""))
        XCTAssertEqual(s.phase, .output)
        XCTAssertFalse(s.showsSettingsHint, "output")
        _ = s.handle(.escape)
        _ = s.handle(.escape)
        XCTAssertTrue(s.showsSettingsHint)
    }

    /// The app grid follows the empty first screen: hidden on spaces,
    /// composing jamo, pinned actions, runs, `make` and output.
    func testAppGridVisibilityConditions() {
        var s = makeState()
        XCTAssertTrue(s.showsAppGrid)
        for typed in [" ", "a", "ㄱ", "계"] {
            s.setQuery(typed)
            XCTAssertFalse(s.showsAppGrid, "hidden for \(typed)")
            s.setQuery("")
            XCTAssertTrue(s.showsAppGrid, "returns after clearing \(typed)")
        }
        // Candidates mode
        s.setQuery("uu")
        _ = s.handle(.tab)
        XCTAssertEqual(s.phase, .candidates)
        XCTAssertFalse(s.showsAppGrid, "candidates")
        _ = s.handle(.escape)
        XCTAssertTrue(s.showsAppGrid)
        // Pinned, running, output
        s.setQuery("you")
        _ = s.handle(.tab)
        XCTAssertEqual(s.phase, .pinned)
        XCTAssertFalse(s.showsAppGrid, "pinned")
        _ = s.handle(.enter)
        XCTAssertEqual(s.phase, .running)
        XCTAssertFalse(s.showsAppGrid, "running")
        _ = s.runFinished(youtube, outcome: ActionOutcome(kind: .success, output: "done", errorOutput: ""))
        XCTAssertEqual(s.phase, .output)
        XCTAssertFalse(s.showsAppGrid, "output")
        _ = s.handle(.escape)
        XCTAssertFalse(s.showsAppGrid, "back to pinned")
        _ = s.handle(.escape)
        XCTAssertTrue(s.showsAppGrid, "back to empty search")
        // Making
        s.setQuery("make")
        _ = s.handle(.tab)
        s.setQuery("hello")
        _ = s.handle(.enter)
        XCTAssertEqual(s.phase, .making(.generating))
        XCTAssertFalse(s.showsAppGrid, "making")
    }

    func testEnterOpensFirstAppAndCloses() {
        var s = makeState()
        s.setQuery("계산ㄱ")
        XCTAssertEqual(s.selectedItem, .app(calculator))
        XCTAssertEqual(s.handle(.enter), [.openApp(calculator), .close])
    }

    func testWebSearchOnlyWhenNothingMatches() {
        var s = makeState()
        s.setQuery("python")
        XCTAssertEqual(s.results, [.web("python")])
        XCTAssertEqual(s.handle(.enter), [.webSearch("python"), .close])

        s.setQuery("calc")
        XCTAssertEqual(s.handle(.commandEnter), [.webSearch("calc"), .close])
    }

    func testEscapeClearsThenCloses() {
        var s = makeState()
        s.setQuery("calc")
        XCTAssertEqual(s.handle(.escape), [])
        XCTAssertEqual(s.query, "")
        XCTAssertEqual(s.handle(.escape), [.close])
    }

    // 6.6: you Tab Enter
    func testYouTabEnter() {
        var s = makeState()
        s.setQuery("you")
        XCTAssertEqual(s.handle(.tab), [])
        XCTAssertEqual(s.pinned, youtube)
        XCTAssertEqual(s.phase, .pinned)
        XCTAssertEqual(s.query, "")
        XCTAssertEqual(s.handle(.enter), [.run(youtube, input: nil)])
        XCTAssertEqual(s.phase, .running)
        // Opens the site, prints nothing: the window closes.
        let fx = s.runFinished(youtube, outcome: ActionOutcome(kind: .success, output: "", errorOutput: ""))
        XCTAssertEqual(fx, [.close])
        XCTAssertEqual(s.phase, .search)
    }

    // 6.6: you Tab lofi Enter
    func testYouTabInputEnter() {
        var s = makeState()
        s.setQuery("you")
        _ = s.handle(.tab)
        s.setQuery("lofi")
        XCTAssertEqual(s.handle(.enter), [.run(youtube, input: "lofi")])
    }

    // 6.6: uu Tab → uuid-, both actions and the matching app listed;
    // choose one, Enter → output; Enter copies.
    func testUUTabThenChoose() {
        var s = makeState()
        s.setQuery("uu")
        XCTAssertEqual(s.handle(.tab), [])
        XCTAssertEqual(s.query, "uuid-")
        XCTAssertEqual(s.phase, .candidates)
        XCTAssertTrue(s.results.contains(.action(uuid3)))
        XCTAssertTrue(s.results.contains(.action(uuid4)))
        XCTAssertTrue(s.results.contains(.app(uuidApp)))
        XCTAssertNotNil(s.selectedItem?.action)

        // Move to uuid-v4 and run it straight from the list.
        while s.selectedItem != .action(uuid4) { _ = s.handle(.down) }
        XCTAssertEqual(s.handle(.enter), [.run(uuid4, input: nil)])
        XCTAssertEqual(s.pinned, uuid4)
        let fx = s.runFinished(uuid4, outcome: ActionOutcome(kind: .success, output: "8f14e45f\n", errorOutput: ""))
        XCTAssertEqual(fx, [])
        XCTAssertEqual(s.phase, .output)
        XCTAssertEqual(s.output?.lines, ["8f14e45f"])
        XCTAssertEqual(s.handle(.enter), [.copy("8f14e45f")])
        XCTAssertTrue(s.copied)
        XCTAssertEqual(s.phase, .output, "copying keeps the window")
    }

    func testTabInCandidatesPinsChosen() {
        var s = makeState()
        s.setQuery("uu")
        _ = s.handle(.tab)
        while s.selectedItem != .action(uuid4) { _ = s.handle(.down) }
        _ = s.handle(.tab)
        XCTAssertEqual(s.pinned, uuid4)
    }

    /// uu Tab → uuid-; the next Tab has nothing more to fill and pins the
    /// highlighted action instead of filling uuid-v.
    func testTabTwiceFromUUPinsSelected() {
        var s = makeState()
        s.setQuery("uu")
        _ = s.handle(.tab)
        XCTAssertEqual(s.query, "uuid-")
        _ = s.handle(.tab)
        XCTAssertEqual(s.phase, .pinned)
        XCTAssertEqual(s.pinned, uuid3)
    }

    func testSecondTabWithNothingToFillPinsSelected() {
        var s = makeState()
        s.setQuery("uuid-v")
        _ = s.handle(.tab)
        XCTAssertEqual(s.phase, .pinned)
        XCTAssertNotNil(s.pinned)
    }

    func testRequiredActionFromListPinsInstead() {
        var s = makeState()
        s.setQuery("transl")
        XCTAssertEqual(s.selectedItem, .action(translate))
        XCTAssertEqual(s.handle(.enter), [])
        XCTAssertEqual(s.pinned, translate)
        // Still needs input.
        XCTAssertEqual(s.handle(.enter), [])
        s.setQuery("hello")
        XCTAssertEqual(s.handle(.enter), [.run(translate, input: "hello")])
    }

    func testBackspaceAndEscapeUnpin() {
        var s = makeState()
        s.setQuery("you")
        _ = s.handle(.tab)
        _ = s.handle(.backspaceOnEmpty)
        XCTAssertNil(s.pinned)
        XCTAssertEqual(s.query, "YouTube")
        XCTAssertEqual(s.phase, .search)

        _ = s.handle(.tab)
        XCTAssertEqual(s.pinned, youtube)
        _ = s.handle(.escape)
        XCTAssertNil(s.pinned)
        XCTAssertEqual(s.query, "")
    }

    func testOutputEditingReturnsToPinned() {
        var s = makeState()
        s.setQuery("you")
        _ = s.handle(.tab)
        _ = s.handle(.enter)
        _ = s.runFinished(youtube, outcome: ActionOutcome(kind: .success, output: "a\nb\n", errorOutput: ""))
        XCTAssertEqual(s.handle(.down), [])
        XCTAssertEqual(s.outputSelection, 1)
        XCTAssertEqual(s.handle(.copyAll), [.copy("a\nb")])
        s.setQuery("x")
        XCTAssertEqual(s.phase, .pinned)
        XCTAssertNil(s.output)

        _ = s.handle(.enter)
        _ = s.runFinished(youtube, outcome: ActionOutcome(kind: .success, output: "c", errorOutput: ""))
        _ = s.handle(.escape)
        XCTAssertEqual(s.phase, .pinned)
        XCTAssertEqual(s.pinned, youtube)
    }

    func testErrorShowsStderrAndKeepsWindow() {
        var s = makeState()
        s.setQuery("you")
        _ = s.handle(.tab)
        _ = s.handle(.enter)
        let fx = s.runFinished(youtube, outcome: ActionOutcome(kind: .failure("Exited with code 1."), output: "", errorOutput: "boom\n"))
        XCTAssertEqual(fx, [])
        XCTAssertEqual(s.phase, .output)
        XCTAssertEqual(s.output?.error, "boom\nExited with code 1.")
        // No line to copy: Enter runs again.
        XCTAssertEqual(s.handle(.enter), [.run(youtube, input: nil)])
    }

    func testEscapeWhileRunningCancels() {
        var s = makeState()
        s.setQuery("you")
        _ = s.handle(.tab)
        _ = s.handle(.enter)
        XCTAssertEqual(s.handle(.escape), [.cancel])
        XCTAssertEqual(s.handle(.enter), [])
        _ = s.runFinished(youtube, outcome: ActionOutcome(kind: .cancelled, output: "", errorOutput: ""))
        XCTAssertEqual(s.phase, .pinned)
    }

    // 6.6: make Tab "uuid v4 생성" Enter
    func testMakeFlowAutoRuns() {
        var s = makeState()
        s.setQuery("make")
        _ = s.handle(.tab)
        XCTAssertEqual(s.pinned, Action.make)
        XCTAssertEqual(s.handle(.enter), [], "an empty prompt does nothing")
        s.setQuery("uuid v4 생성")
        XCTAssertEqual(s.handle(.enter), [.make(prompt: "uuid v4 생성")])
        XCTAssertEqual(s.phase, .making(.generating))
        XCTAssertTrue(s.keepsWindowOpen)
        s.makeProgress(.checking)
        XCTAssertEqual(s.phase, .making(.checking))

        let fx = s.makeFinished(uuid4, answer: "만들었습니다.", autoRun: true)
        XCTAssertEqual(fx, [.run(uuid4, input: nil)])
        XCTAssertEqual(s.pinned, uuid4)
        XCTAssertTrue(s.keepsWindowOpen)
        let done = s.runFinished(uuid4, outcome: ActionOutcome(kind: .success, output: "8f14\n", errorOutput: ""))
        XCTAssertEqual(done, [])
        XCTAssertEqual(s.output, OutputContent(answer: "만들었습니다.", lines: ["8f14"], error: nil))
        XCTAssertTrue(s.keepsWindowOpen)
    }

    func testMakeWithSilentActionStillShowsAnswer() {
        var s = makeState()
        s.setQuery("make")
        _ = s.handle(.tab)
        s.setQuery("open youtube")
        _ = s.handle(.enter)
        _ = s.makeFinished(youtube, answer: "YouTube 액션", autoRun: true)
        let fx = s.runFinished(youtube, outcome: ActionOutcome(kind: .success, output: "", errorOutput: ""))
        XCTAssertEqual(fx, [], "make's run never closes the window")
        XCTAssertEqual(s.output?.answer, "YouTube 액션")
    }

    func testMakeRequiredInputDoesNotRun() {
        var s = makeState()
        s.setQuery("make")
        _ = s.handle(.tab)
        s.setQuery("translate")
        _ = s.handle(.enter)
        XCTAssertEqual(s.makeFinished(translate, answer: "a", autoRun: true), [])
        XCTAssertEqual(s.phase, .output)
        XCTAssertEqual(s.pinned, translate)
        s.setQuery("hi")
        XCTAssertEqual(s.handle(.enter), [.run(translate, input: "hi")])
    }

    func testMakeAutoRunOff() {
        var s = makeState()
        s.setQuery("make")
        _ = s.handle(.tab)
        s.setQuery("uuid")
        _ = s.handle(.enter)
        XCTAssertEqual(s.makeFinished(uuid4, answer: "a", autoRun: false), [])
        XCTAssertEqual(s.output?.answer, "a")
    }

    func testMakeFailureKeepsPromptForRetry() {
        var s = makeState()
        s.setQuery("make")
        _ = s.handle(.tab)
        s.setQuery("uuid")
        _ = s.handle(.enter)
        s.makeFailed("Not logged in")
        XCTAssertEqual(s.phase, .output)
        XCTAssertEqual(s.query, "uuid")
        XCTAssertEqual(s.pinned, Action.make)
        XCTAssertEqual(s.handle(.enter), [.make(prompt: "uuid")])
    }

    func testMakeAutoRunFailureShowsAnswerAndError() {
        var s = makeState()
        s.setQuery("make")
        _ = s.handle(.tab)
        s.setQuery("x")
        _ = s.handle(.enter)
        _ = s.makeFinished(uuid4, answer: "ans", autoRun: true)
        _ = s.runFinished(uuid4, outcome: ActionOutcome(kind: .failure("Exited with code 2."), output: "", errorOutput: ""))
        XCTAssertEqual(s.output?.answer, "ans")
        XCTAssertEqual(s.output?.error, "Exited with code 2.")
        XCTAssertEqual(s.pinned, uuid4, "the action stays")
    }

    func testOutputWhileHiddenIsShownOnce() {
        var s = makeState()
        s.setQuery("you")
        _ = s.handle(.tab)
        _ = s.handle(.enter)
        s.prepareForShow()
        XCTAssertEqual(s.phase, .running, "work in progress survives reopening")
        _ = s.runFinished(youtube, outcome: ActionOutcome(kind: .success, output: "late", errorOutput: ""), visible: false)
        s.prepareForShow()
        XCTAssertEqual(s.output?.lines, ["late"])
        s.didHide()
        s.prepareForShow()
        XCTAssertNil(s.output)
        XCTAssertEqual(s.phase, .search)
    }

    func testReopenKeepsSearchText() {
        var s = makeState()
        s.setQuery("calc")
        s.prepareForShow()
        XCTAssertEqual(s.query, "calc")
        XCTAssertEqual(s.selectedItem, .app(calculator))
    }

    // MARK: - Routine search, result view, keys, and retry progress

    private func makeRoutineState() -> (LauncherState, Action) {
        let routine = Action(
            id: "routine/fx",
            kind: .routine,
            manifest: ActionManifest(
                name: "fx",
                description: "Exchange rate",
                input: .none,
                runner: .bash,
                entry: "main.sh",
                schedule: .daily(time: ClockTime(hour: 9, minute: 0)!)
            ),
            directory: URL(fileURLWithPath: "/tmp/jumper-test-routines/fx")
        )
        let actions = [Action.make, youtube, routine]
        let state = LauncherState(
            search: { q in
                let candidates: [SearchCandidate<ResultItem>] = actions.map {
                    SearchCandidate(item: .action($0), names: [$0.name], usage: UsageStats())
                }
                var items = SearchRanker.rank(q, candidates).map(\.item)
                items.append(.web(q))
                return items
            },
            actions: { actions }
        )
        return (state, routine)
    }

    func testRoutineEnterAndTabOpenLastResultAndKeysWork() {
        var (s, routine) = makeRoutineState()

        // Enter on routine in search results opens last result instead of running.
        s.setQuery("fx")
        XCTAssertEqual(s.selectedItem, .action(routine))
        XCTAssertEqual(s.handle(.commandEnter), [.webSearch("fx"), .close], "⌘ Enter in search is still web search")
        XCTAssertEqual(s.handle(.enter), [.openRoutine(routine)])
        XCTAssertEqual(s.pinned, routine)
        XCTAssertTrue(s.isFieldReadOnly)

        // Never run yet -> grey placeholder, Enter does nothing.
        s.showRoutineOutput(routine, saved: nil)
        XCTAssertEqual(s.phase, .output)
        XCTAssertEqual(s.output?.emptyMessage, L("Not run yet."))
        XCTAssertEqual(s.handle(.enter), [], "Enter on routine with no lines does nothing")

        // Backspace returns to search with routine name; Tab opens routine result too.
        XCTAssertEqual(s.handle(.backspaceOnEmpty), [])
        XCTAssertNil(s.pinned)
        XCTAssertEqual(s.query, "fx")
        XCTAssertEqual(s.handle(.tab), [.openRoutine(routine)])

        // Saved output with lines: Enter copies selected line; ⌘ Enter reruns.
        let now = Date()
        let saved = RoutineOutput(stdout: "1 USD = 1,382.50 KRW\nEUR\n", stderr: "", error: nil,
                                  startedAt: now, finishedAt: now, succeeded: true)
        s.showRoutineOutput(routine, saved: saved)
        XCTAssertEqual(s.output?.lines, ["1 USD = 1,382.50 KRW", "EUR"])
        XCTAssertEqual(s.handle(.enter), [.copy("1 USD = 1,382.50 KRW")])
        XCTAssertEqual(s.handle(.commandEnter), [.run(routine, input: nil)])
        XCTAssertNil(s.pinned, "A rerun goes back to the first screen")
        XCTAssertTrue(s.showsFirstScreen)
        XCTAssertFalse(s.isFieldReadOnly)

        // Esc on routine result returns to empty search.
        s.showRoutineOutput(routine, saved: saved)
        XCTAssertEqual(s.handle(.escape), [])
        XCTAssertNil(s.pinned)
        XCTAssertEqual(s.query, "")
        XCTAssertEqual(s.phase, .search)
    }

    func testLauncherWorksWhileRoutineRunsAndThatRoutineCannotBeOpenedTwice() {
        var (s, routine) = makeRoutineState()
        let running = RoutineActivity(routine: routine, startedAt: Date())
        s.showRoutineOutput(routine, saved: nil)
        s.setRunningRoutines([running])
        XCTAssertEqual(s.handle(.commandEnter), [], "A routine started while its result is open cannot run again")
        _ = s.handle(.escape)

        // Search still works; the running routine does not react to Enter, Tab or a chip click.
        s.setQuery("fx")
        XCTAssertEqual(s.selectedItem, .action(routine))
        XCTAssertEqual(s.handle(.enter), [])
        XCTAssertEqual(s.handle(.tab), [])
        XCTAssertEqual(s.openRoutine(routine), [])
        XCTAssertNil(s.pinned)
        XCTAssertEqual(s.query, "fx")

        // Other actions run as usual.
        s.setQuery("youtube")
        XCTAssertEqual(s.handle(.enter), [.run(youtube, input: nil)])
        XCTAssertTrue(s.isRoutineRunning(routine.id))

        // When it ends, its chip waits until the running action is over.
        s.setRunningRoutines([])
        s.routineFinished(routine, startedAt: running.startedAt,
                          outcome: ActionOutcome(kind: .success, output: "ok", errorOutput: ""))
        XCTAssertEqual(s.routineActivity.map(\.status), [.succeeded])
        XCTAssertEqual(s.openRoutine(routine), [], "A chip does not take over a running action")
        XCTAssertEqual(s.runFinished(youtube, outcome: ActionOutcome(kind: .cancelled, output: "", errorOutput: "")), [])
        XCTAssertEqual(s.openRoutine(routine), [.openRoutine(routine)])
        s.showRoutineOutput(routine, saved: nil)
        XCTAssertTrue(s.routineActivity.isEmpty, "Opening the result clears its chip")
    }

    func testRoutineChipsAfterCancelFailureRestartAndHide() {
        var (s, routine) = makeRoutineState()
        let start = Date()
        s.routineFinished(routine, startedAt: start, outcome: ActionOutcome(kind: .cancelled, output: "", errorOutput: ""))
        XCTAssertTrue(s.routineActivity.isEmpty, "A cancelled run leaves no chip")

        s.routineFinished(routine, startedAt: start, outcome: ActionOutcome(kind: .failure("x"), output: "", errorOutput: ""))
        XCTAssertEqual(s.routineActivity.map(\.status), [.failed])
        s.setRunningRoutines([])
        XCTAssertEqual(s.routineActivity.map(\.status), [.failed], "Another routine's change keeps it")
        s.setRunningRoutines([RoutineActivity(routine: routine, startedAt: start)])
        XCTAssertEqual(s.routineActivity.map(\.status), [.running], "Starting again replaces it")
        s.didHide()
        s.prepareForShow()
        XCTAssertTrue(s.isRoutineRunning(routine.id), "A running chip survives closing and reopening")

        s.setRunningRoutines([])
        s.routineFinished(routine, startedAt: start, outcome: ActionOutcome(kind: .failure("x"), output: "", errorOutput: ""))
        s.prepareForShow()
        XCTAssertEqual(s.routineActivity.map(\.status), [.failed], "One that ended while hidden is shown on reopen")
        s.didHide()
        XCTAssertTrue(s.routineActivity.isEmpty)
    }

    func testMakeRetryStageKeepsWindowOpenAndSurvivesReopen() {
        var s = makeState()
        s.setQuery("make")
        _ = s.handle(.tab)
        s.setQuery("daily fx")
        _ = s.handle(.enter)
        s.makeProgress(.fixingRuntime(errorLine: "KeyError: 'rates'"))
        XCTAssertEqual(s.phase, .making(.fixingRuntime(errorLine: "KeyError: 'rates'")))
        XCTAssertTrue(s.keepsWindowOpen)
        XCTAssertTrue(s.isFieldReadOnly)

        // Hide and reopen keeps the retry progress intact.
        s.didHide()
        s.prepareForShow()
        XCTAssertEqual(s.phase, .making(.fixingRuntime(errorLine: "KeyError: 'rates'")))
        XCTAssertEqual(s.handle(.escape), [.cancel])
    }
}

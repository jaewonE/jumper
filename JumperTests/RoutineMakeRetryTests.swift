import XCTest

final class RoutineMakeRetryTests: XCTestCase {
    var tmp: TempDir!
    var store: ActionStore!

    override func setUp() {
        tmp = TempDir()
        store = ActionStore(configDirectory: tmp.url)
    }

    private var claudeConfig: JumperConfig {
        var c = JumperConfig()
        c.aiProvider = .claude
        c.setSettings(ProviderSettings(family: "sonnet", effort: "medium", modelID: "sonnet"), for: .claude)
        return c
    }

    private func envelope(_ draft: [String: Any]) -> String {
        let obj: [String: Any] = [
            "type": "result", "subtype": "success", "is_error": false,
            "result": String(data: try! JSONSerialization.data(withJSONObject: draft), encoding: .utf8)!,
            "structured_output": draft,
        ]
        return String(data: try! JSONSerialization.data(withJSONObject: obj), encoding: .utf8)!
    }

    private func scheduleDict(
        mode: String = "none",
        unit: String = "none",
        every: Int = 0,
        weekday: Int = 0,
        month: Int = 0,
        day: Int = 0,
        time: String = "",
        minutes: Int = 0
    ) -> [String: Any] {
        [
            "mode": mode, "unit": unit, "every": every, "weekday": weekday,
            "month": month, "day": day, "time": time, "minutes": minutes,
        ]
    }

    private func draftDict(
        name: String = "fx",
        kind: String = "routine",
        schedule: [String: Any]? = nil,
        input: String = "none",
        language: String = "bash",
        script: String = "echo 1380",
        icon: String = "wonsign",
        color: String = "#007AFF",
        answer: String = "Created."
    ) -> [String: Any] {
        [
            "name": name,
            "description": "Exchange rate",
            "icon": icon,
            "color": color,
            "input": input,
            "kind": kind,
            "schedule": schedule ?? scheduleDict(mode: "calendar", unit: "day", every: 1, time: "09:00"),
            "language": language,
            "script": script,
            "final_answer": answer,
        ]
    }

    private func fakeClaude(_ responses: [String], exitCodes: [Int]? = nil, sleepBeforeResponse: [Double]? = nil) -> String {
        for (i, r) in responses.enumerated() {
            tmp.write("resp\(i).json", r)
            let code = (exitCodes != nil && i < exitCodes!.count) ? exitCodes![i] : 0
            let delay = (sleepBeforeResponse != nil && i < sleepBeforeResponse!.count) ? sleepBeforeResponse![i] : 0
            tmp.write("exit\(i).txt", "\(code)")
            tmp.write("sleep\(i).txt", "\(delay)")
        }
        let script = """
        #!/bin/bash
        dir='\(tmp.url.path)'
        n=$(cat "$dir/count" 2>/dev/null || echo 0)
        echo $((n + 1)) > "$dir/count"
        printf '%s\\n' "$@" > "$dir/args$n.txt"
        s=$(cat "$dir/sleep$n.txt" 2>/dev/null || echo 0)
        if [ "$s" != "0" ]; then sleep "$s"; fi
        cat "$dir/resp$n.json"
        exit $(cat "$dir/exit$n.txt" 2>/dev/null || echo 0)
        """
        return tmp.write("claude", script, executable: true).path
    }

    private func callCount() -> Int {
        let text = (try? String(contentsOf: tmp.url.appendingPathComponent("count"), encoding: .utf8)) ?? "0"
        return Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    private func makeCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return cal
    }

    private func fixedNow() -> Date {
        makeCalendar().date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 8, minute: 0))!
    }

    private func maker(_ claude: String, hasFullDiskAccess: Bool = true) -> ActionMaker {
        ActionMaker(
            store: store,
            config: claudeConfig,
            executable: claude,
            now: { self.fixedNow() },
            calendar: { self.makeCalendar() },
            hasFullDiskAccess: { hasFullDiskAccess }
        )
    }

    // MARK: - Strict schema, kind distinction & forcing, schedule conversion

    func testSchemaSatisfiesStrictModeRules() throws {
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(ActionMaker.schema.utf8)) as? [String: Any])
        XCTAssertEqual(obj["additionalProperties"] as? Bool, false)
        let props = try XCTUnwrap(obj["properties"] as? [String: Any])
        let required = Set(try XCTUnwrap(obj["required"] as? [String]))
        XCTAssertEqual(required, Set(props.keys))

        let sched = try XCTUnwrap(props["schedule"] as? [String: Any])
        XCTAssertEqual(sched["additionalProperties"] as? Bool, false)
        let schedProps = try XCTUnwrap(sched["properties"] as? [String: Any])
        let schedReq = Set(try XCTUnwrap(sched["required"] as? [String]))
        XCTAssertEqual(schedReq, Set(schedProps.keys))
    }

    func testKindDistinctionForcingAndInvalidScheduleFallsBackToNil() async throws {
        let claude1 = fakeClaude([envelope(draftDict(
            name: "every3",
            kind: "routine",
            schedule: scheduleDict(mode: "calendar", unit: "day", every: 3, time: "09:00")
        ))])
        let res1 = try await maker(claude1).make(prompt: "every 3 days", mode: .auto)
        XCTAssertEqual(res1.action.kind, .routine)
        XCTAssertFalse(res1.action.isEnabled, "New routines start paused until a run succeeds")
        XCTAssertEqual(res1.action.timeout, 60)
        XCTAssertEqual(res1.action.manifest.input, .none)
        XCTAssertEqual(
            res1.action.manifest.schedule,
            .everyDays(3, anchor: CalendarDay(year: 2026, month: 12, day: 29)!, time: ClockTime(hour: 9, minute: 0)!)
        )

        tmp = TempDir(); store = ActionStore(configDirectory: tmp.url)
        let claude2 = fakeClaude([envelope(draftDict(name: "act", kind: "routine", input: "optional"))])
        let res2 = try await maker(claude2).make(prompt: "do thing", mode: .actionOnly)
        XCTAssertEqual(res2.action.kind, .action)
        XCTAssertTrue(res2.action.isEnabled)
        XCTAssertNil(res2.action.manifest.schedule)

        tmp = TempDir(); store = ActionStore(configDirectory: tmp.url)
        let claude3 = fakeClaude([envelope(draftDict(
            name: "badsched",
            kind: "action",
            schedule: scheduleDict(mode: "calendar", unit: "day", every: 1, time: "25:99")
        ))])
        let res3 = try await maker(claude3).make(prompt: "check", mode: .routineOnly)
        XCTAssertEqual(res3.action.kind, .routine)
        XCTAssertNil(res3.action.manifest.schedule)
        XCTAssertFalse(res3.action.isEnabled)
    }

    func testNameCollisionWarningReturnedWhenRoutineCollidesWithAction() async throws {
        try store.add(ActionManifest(name: "youtube", runner: .bash, entry: "main.sh"), kind: .action, script: "true")
        let claude = fakeClaude([envelope(draftDict(name: "youtube", kind: "routine"))])
        let result = try await maker(claude).makeAndRun(prompt: "daily youtube", mode: .auto, autoRun: false)
        XCTAssertEqual(result.action.name, "youtube-routine")
        XCTAssertNotNil(result.nameWarning)
        XCTAssertTrue(result.nameWarning!.contains("youtube-routine"))
    }

    // MARK: - Runtime-error retry (all cases from DESIGN 8)

    func testRetryErrorThenSuccessReplacesAtomicallyPreservesMetadataAndEnablesRoutine() async throws {
        let before = AppLanguage.current
        defer { AppLanguage.current = before }
        AppLanguage.current = .english

        let claude = fakeClaude([
            envelope(draftDict(
                name: "rates",
                kind: "routine",
                schedule: scheduleDict(mode: "calendar", unit: "day", every: 1, time: "09:00"),
                input: "none",
                language: "bash",
                script: "echo 'KeyError: rates' >&2\nexit 1",
                icon: "wonsign",
                color: "#007AFF",
                answer: "Checks rates."
            )),
            envelope(draftDict(
                name: "different-name",
                kind: "action",
                schedule: scheduleDict(mode: "none"),
                input: "required",
                language: "python",
                script: "print('1380 KRW')\n",
                icon: "star",
                color: "#FF0000",
                answer: "Different answer."
            )),
        ])

        var stages: [ActionMaker.Stage] = []
        let stateStore = RoutineStateStore()
        let result = try await maker(claude).makeAndRun(
            prompt: "every morning 9am exchange rate",
            mode: .auto,
            autoRun: true,
            stateStore: stateStore,
            stage: { stages.append($0) }
        )

        XCTAssertEqual(callCount(), 2)
        XCTAssertEqual(stages, [
            .generating, .checking, .registering, .running,
            .fixingRuntime(errorLine: "KeyError: rates"), .checking, .runningRetry,
        ])
        XCTAssertEqual(result.outcome?.kind, .success)
        XCTAssertEqual(result.outcome?.lines, ["1380 KRW"])
        XCTAssertEqual(result.retryNote, "Fixed after one retry.")
        XCTAssertEqual(result.action.name, "rates")
        XCTAssertEqual(result.action.manifest.icon, "wonsign")
        XCTAssertEqual(result.action.manifest.color, "#007AFF")
        XCTAssertEqual(result.action.manifest.input, .none)
        XCTAssertEqual(result.action.manifest.runner, .python)
        XCTAssertEqual(result.action.manifest.entry, "main.py")
        XCTAssertEqual(result.action.manifest.prompt, "every morning 9am exchange rate")
        XCTAssertTrue(result.action.isScheduled, "Routine must be enabled after retry succeeds")
        let dir = try XCTUnwrap(result.action.directory)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("main.py").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("main.sh").path))
        XCTAssertEqual(stateStore.loadOutput(for: dir)?.stdout.trimmingCharacters(in: .whitespacesAndNewlines), "1380 KRW")

        let retryArgs = try String(contentsOf: tmp.url.appendingPathComponent("args1.txt"), encoding: .utf8)
        XCTAssertTrue(retryArgs.contains("every morning 9am exchange rate"))
        XCTAssertTrue(retryArgs.contains("KeyError: rates"))
        XCTAssertTrue(retryArgs.contains("Exited with code 1"))
    }

    func testRetryFailsTwiceLeavesRoutineDisabledAndNotesFailure() async throws {
        let before = AppLanguage.current
        defer { AppLanguage.current = before }
        AppLanguage.current = .english

        let claude = fakeClaude([
            envelope(draftDict(name: "broken", kind: "routine", script: "echo err1 >&2; exit 1")),
            envelope(draftDict(name: "broken", kind: "routine", script: "echo err2 >&2; exit 2")),
        ])

        let result = try await maker(claude).makeAndRun(prompt: "daily check", mode: .auto, autoRun: true)
        XCTAssertEqual(callCount(), 2)
        if case .failure = result.outcome?.kind {} else { return XCTFail("Expected failure") }
        XCTAssertEqual(result.outcome?.errorOutput.trimmingCharacters(in: .whitespacesAndNewlines), "err2")
        XCTAssertEqual(result.retryNote, "Retried once, but it still failed.")
        XCTAssertFalse(result.action.isEnabled, "Routine must remain disabled after retry failure")
    }

    func testMissingFullDiskAccessIsNotSentToTheAI() async throws {
        let blocked = envelope(draftDict(name: "chat", kind: "routine", script: "echo 'Operation not permitted' >&2; exit 1"))
        let result = try await maker(fakeClaude([blocked, blocked]), hasFullDiskAccess: false)
            .makeAndRun(prompt: "daily chat", mode: .auto, autoRun: true)
        XCTAssertEqual(callCount(), 1)
        XCTAssertFalse(result.action.isEnabled)
    }

    func testSameErrorWithFullDiskAccessIsStillRetried() async throws {
        let result = try await maker(fakeClaude([
            envelope(draftDict(name: "chat", kind: "routine", script: "echo 'Operation not permitted' >&2; exit 1")),
            envelope(draftDict(name: "chat", kind: "routine", script: "echo ok")),
        ])).makeAndRun(prompt: "daily chat", mode: .auto, autoRun: true)
        XCTAssertEqual(callCount(), 2)
        XCTAssertEqual(result.outcome?.kind, .success)
    }

    func testRetrySyntaxErrorKeepsOriginalScriptAndErrorWithoutThirdCall() async throws {
        let claude = fakeClaude([
            envelope(draftDict(name: "syn", kind: "routine", script: "echo bad-run >&2; exit 1")),
            envelope(draftDict(name: "syn", kind: "routine", script: "if then fi (")),
        ])

        let result = try await maker(claude).makeAndRun(prompt: "daily syn", mode: .auto, autoRun: true)
        XCTAssertEqual(callCount(), 2, "Must not make another AI call when retry code fails syntax check")
        XCTAssertEqual(result.outcome?.errorOutput.trimmingCharacters(in: .whitespacesAndNewlines), "bad-run")
        XCTAssertFalse(result.action.isEnabled)
        let savedScript = try String(contentsOf: result.action.entryURL!, encoding: .utf8)
        XCTAssertEqual(savedScript, "echo bad-run >&2; exit 1", "Original script must remain untouched")
    }

    func testRetryCancelledKeepsOriginalScriptAndError() async throws {
        let claude = fakeClaude(
            [
                envelope(draftDict(name: "slowfix", kind: "routine", script: "echo orig-err >&2; exit 1")),
                envelope(draftDict(name: "slowfix", kind: "routine", script: "echo fixed")),
            ],
            sleepBeforeResponse: [0, 10]
        )

        let m = maker(claude)
        let cancelMaker: @Sendable () -> Void = { [weak m] in m?.cancel() }
        let task = Task {
            try await m.makeAndRun(
                prompt: "daily slowfix",
                mode: .auto,
                autoRun: true,
                stage: { stage in
                    if case .fixingRuntime = stage {
                        DispatchQueue.global().asyncAfter(deadline: .now() + 0.15) { cancelMaker() }
                    }
                }
            )
        }
        let result = try await task.value
        XCTAssertTrue(result.retryCancelled)
        XCTAssertEqual(result.outcome?.errorOutput.trimmingCharacters(in: .whitespacesAndNewlines), "orig-err")
        XCTAssertFalse(result.action.isEnabled)
        let savedScript = try String(contentsOf: result.action.entryURL!, encoding: .utf8)
        XCTAssertEqual(savedScript, "echo orig-err >&2; exit 1")
    }

    func testNonRetryableErrorsDoNotCallAIForRetry() async throws {
        let claude = fakeClaude([
            envelope(draftDict(name: "norun", kind: "routine", script: "echo hi")),
            envelope(draftDict(name: "norun", kind: "routine", script: "echo should-not-run")),
        ])

        let r1 = try await maker(claude).makeAndRun(
            prompt: "p",
            mode: .auto,
            autoRun: true,
            scriptRunner: { _, _ in
                ActionOutcome(kind: .failure("python3 was not found."), output: "", errorOutput: "", ending: nil)
            }
        )
        XCTAssertEqual(callCount(), 1)
        XCTAssertFalse(r1.action.isEnabled)

        tmp = TempDir(); store = ActionStore(configDirectory: tmp.url)
        let claude2 = fakeClaude([envelope(draftDict(name: "launch", kind: "routine", script: "echo hi"))])
        let r2 = try await maker(claude2).makeAndRun(
            prompt: "p",
            mode: .auto,
            autoRun: true,
            scriptRunner: { _, _ in
                ActionOutcome(kind: .failure("Could not start"), output: "", errorOutput: "", ending: .launchFailed("ENOENT"))
            }
        )
        XCTAssertEqual(callCount(), 1)
        XCTAssertFalse(r2.action.isEnabled)

        tmp = TempDir(); store = ActionStore(configDirectory: tmp.url)
        let claude3 = fakeClaude([envelope(draftDict(name: "canc", kind: "routine", script: "echo hi"))])
        let r3 = try await maker(claude3).makeAndRun(
            prompt: "p",
            mode: .auto,
            autoRun: true,
            scriptRunner: { _, _ in
                ActionOutcome(kind: .cancelled, output: "", errorOutput: "", ending: .cancelled)
            }
        )
        XCTAssertEqual(callCount(), 1)
        XCTAssertFalse(r3.action.isEnabled)
    }

    func testRetryableProcessEndingsAreEvaluatedByEndingValue() {
        XCTAssertFalse(ProcessResult.Ending.exited(0).isRetryableRuntimeError)
        XCTAssertTrue(ProcessResult.Ending.exited(1).isRetryableRuntimeError)
        XCTAssertTrue(ProcessResult.Ending.signaled(9).isRetryableRuntimeError)
        XCTAssertTrue(ProcessResult.Ending.timedOut.isRetryableRuntimeError)
        XCTAssertTrue(ProcessResult.Ending.outputLimit.isRetryableRuntimeError)
        XCTAssertFalse(ProcessResult.Ending.cancelled.isRetryableRuntimeError)
        XCTAssertFalse(ProcessResult.Ending.launchFailed("nope").isRetryableRuntimeError)
    }

    func testRetryAICallFailureReportsBothOriginalErrorAndRetryReason() async throws {
        let before = AppLanguage.current
        defer { AppLanguage.current = before }
        AppLanguage.current = .english

        let claude = fakeClaude(
            [
                envelope(draftDict(name: "neterr", kind: "routine", script: "echo first-boom >&2; exit 1")),
                #"{"type":"result","subtype":"success","is_error":true,"result":"Claude AI usage limit reached"}"#,
            ],
            exitCodes: [0, 1]
        )

        let result = try await maker(claude).makeAndRun(prompt: "daily neterr", mode: .auto, autoRun: true)
        XCTAssertEqual(result.outcome?.errorOutput.trimmingCharacters(in: .whitespacesAndNewlines), "first-boom")
        XCTAssertNotNil(result.retryNote)
        XCTAssertTrue(result.retryNote!.contains("usage limit"), result.retryNote!)
        XCTAssertTrue(result.retrySuggestsSettings)
        XCTAssertFalse(result.action.isEnabled)
    }

    func testRoutineEnableConditionsAndFormattedScheduleLine() async throws {
        let before = AppLanguage.current
        defer { AppLanguage.current = before }
        AppLanguage.current = .korean

        let claude1 = fakeClaude([envelope(draftDict(name: "off", kind: "routine", script: "echo ok"))])
        let resOff = try await maker(claude1).makeAndRun(prompt: "daily", mode: .auto, autoRun: false)
        XCTAssertNil(resOff.outcome)
        XCTAssertFalse(resOff.action.isEnabled)

        tmp = TempDir(); store = ActionStore(configDirectory: tmp.url)
        let claude2 = fakeClaude([envelope(draftDict(
            name: "nosched", kind: "routine", schedule: scheduleDict(mode: "none"), script: "echo ok"
        ))])
        let resNoSched = try await maker(claude2).makeAndRun(prompt: "routine", mode: .routineOnly, autoRun: true)
        XCTAssertEqual(resNoSched.outcome?.kind, .success)
        XCTAssertFalse(resNoSched.action.isEnabled)
        let summaryNoSched = ActionMaker.formattedAnswer(for: resNoSched, nextRun: nil, calendar: makeCalendar())
        XCTAssertTrue(summaryNoSched.contains("주기 없음"), summaryNoSched)

        tmp = TempDir(); store = ActionStore(configDirectory: tmp.url)
        let claude3 = fakeClaude([envelope(draftDict(
            name: "oksched", kind: "routine",
            schedule: scheduleDict(mode: "calendar", unit: "day", every: 1, time: "09:00"),
            script: "echo ok", answer: "환율 루틴입니다."
        ))])
        let resOK = try await maker(claude3).makeAndRun(prompt: "매일 9시 환율", mode: .auto, autoRun: true)
        XCTAssertTrue(resOK.action.isScheduled)
        let next = makeCalendar().date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 9, minute: 0))!
        let summaryOK = ActionMaker.formattedAnswer(for: resOK, nextRun: next, calendar: makeCalendar())
        XCTAssertTrue(summaryOK.contains("매일 09:00에 실행 · 다음 2026-12-30 09:00"), summaryOK)
    }

    // MARK: - Review item D regression tests

    func testDReplaceScriptFailureDoesNotRerunOldCodeAndReportsFailure() async throws {
        let claude = fakeClaude([
            envelope(draftDict(name: "locked", kind: "routine", language: "bash", script: "echo orig-fail >&2; exit 1")),
            envelope(draftDict(name: "locked", kind: "routine", language: "bash", script: "echo new-script")),
        ])

        var runCount = 0
        var lockedFolder: URL?
        defer {
            if let dir = lockedFolder {
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
            }
        }

        let result = try await maker(claude).makeAndRun(
            prompt: "daily locked",
            mode: .auto,
            autoRun: true,
            scriptRunner: { action, _ in
                runCount += 1
                if runCount == 1, let dir = action.directory {
                    lockedFolder = dir
                    try? FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
                }
                return ActionOutcome(
                    kind: .failure("Exited with code 1."),
                    output: "",
                    errorOutput: "orig-fail\n",
                    ending: .exited(1)
                )
            }
        )

        XCTAssertEqual(runCount, 1, "Must NOT re-run old script when replaceScript fails")
        XCTAssertNotNil(result.retryNote, "Must report why script replacement failed")
        XCTAssertFalse(result.action.isEnabled)
    }

    func testDReplaceScriptRollsBackScriptWhenManifestWriteFails() throws {
        let r = try store.add(
            ActionManifest(name: "tx", runner: .bash, entry: "main.sh"),
            kind: .routine,
            script: "echo original"
        )
        let dir = try XCTUnwrap(r.directory)
        let manifestURL = dir.appendingPathComponent("routine.json")
        try FileManager.default.removeItem(at: manifestURL)
        try FileManager.default.createDirectory(at: manifestURL, withIntermediateDirectories: true)

        XCTAssertThrowsError(try store.replaceScript(of: r, runner: .bash, entry: "main.sh", script: "echo partial"))
        let scriptOnDisk = try String(contentsOf: dir.appendingPathComponent("main.sh"), encoding: .utf8)
        XCTAssertEqual(scriptOnDisk, "echo original", "Script must roll back if manifest write fails")
    }
}

import XCTest

final class RoutineStateTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int, _ s: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min, second: s))!
    }

    // MARK: - ActionStore dual folders & Name collision table (all 5 rows)

    func testNameCollisionTableAllCases() throws {
        let before = AppLanguage.current
        defer { AppLanguage.current = before }

        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        try store.add(ActionManifest(name: "youtube", runner: .bash, entry: "main.sh"), kind: .action, script: "true")

        // Row 1: New routine colliding with existing action -> youtube-routine + warning, then youtube-routine-2.
        let r1 = try store.addUniqueWithResolution(
            ActionManifest(name: "youtube", runner: .bash, entry: "main.sh"),
            kind: .routine,
            script: "true"
        )
        XCTAssertEqual(r1.action.name, "youtube-routine")
        XCTAssertTrue(r1.resolvedName.collidedWithAction)
        AppLanguage.current = .korean
        XCTAssertEqual(
            r1.resolvedName.conflictWarning,
            "“youtube”는 이미 있는 이름이어서 “youtube-routine”으로 만들었습니다."
        )
        AppLanguage.current = .english
        XCTAssertEqual(
            r1.resolvedName.conflictWarning,
            "“youtube” is already in use, so it was created as “youtube-routine”."
        )

        let r2 = try store.addUniqueWithResolution(
            ActionManifest(name: "youtube", runner: .bash, entry: "main.sh"),
            kind: .routine,
            script: "true"
        )
        XCTAssertEqual(r2.action.name, "youtube-routine-2")
        XCTAssertTrue(r2.resolvedName.collidedWithAction)

        // Long name colliding with action stays within 24 chars by trimming the base.
        let longName = String(repeating: "x", count: 24)
        try store.add(ActionManifest(name: longName, runner: .bash, entry: "main.sh"), kind: .action, script: "true")
        let rLong = try store.addUniqueWithResolution(
            ActionManifest(name: longName, runner: .bash, entry: "main.sh"),
            kind: .routine,
            script: "true"
        )
        XCTAssertEqual(rLong.action.name.count, 24)
        XCTAssertTrue(rLong.action.name.hasSuffix("-routine"))
        XCTAssertTrue(rLong.resolvedName.collidedWithAction)

        // Row 2: New routine colliding with another routine -> -2, -3 (no action conflict).
        try store.add(ActionManifest(name: "fx", runner: .bash, entry: "main.sh"), kind: .routine, script: "true")
        let fx2 = try store.addUniqueWithResolution(
            ActionManifest(name: "fx", runner: .bash, entry: "main.sh"),
            kind: .routine,
            script: "true"
        )
        XCTAssertEqual(fx2.action.name, "fx-2")
        XCTAssertFalse(fx2.resolvedName.collidedWithAction)
        XCTAssertNil(fx2.resolvedName.conflictWarning)

        // Row 3: New action colliding with existing routine -> -2.
        try store.add(ActionManifest(name: "solo", runner: .bash, entry: "main.sh"), kind: .routine, script: "true")
        let actSolo = try store.addUnique(
            ActionManifest(name: "solo", runner: .bash, entry: "main.sh"),
            kind: .action,
            script: "true"
        )
        XCTAssertEqual(actSolo.name, "solo-2")

        // Row 4: Renaming in Settings to an existing action or routine name is rejected.
        var badRenameRoutine = r1.action.manifest
        badRenameRoutine.name = "youtube"
        XCTAssertThrowsError(try store.update(r1.action, with: badRenameRoutine))
        var badRenameAction = actSolo.manifest
        badRenameAction.name = "solo"
        XCTAssertThrowsError(try store.update(actSolo, with: badRenameAction))
    }

    func testDiskNameCollisionActionWinsAndRoutineIsReportedAsProblem() {
        let tmp = TempDir()
        tmp.write("actions/dup/action.json", #"{"name":"Dup","runner":"bash","entry":"main.sh"}"#)
        tmp.write("routines/dup/routine.json", #"{"name":"dup","runner":"bash","entry":"main.sh","schedule":{"type":"interval","minutes":30}}"#)
        tmp.write("routines/ok/routine.json", #"{"name":"ok","runner":"bash","entry":"main.sh","enabled":false}"#)

        let store = ActionStore(configDirectory: tmp.url)
        XCTAssertEqual(store.actions.map(\.name), ["Dup"])
        XCTAssertEqual(store.routines.map(\.name), ["ok"])
        XCTAssertEqual(store.routines.map(\.id), ["routine/ok"])
        XCTAssertEqual(store.problems(for: .action), [])
        XCTAssertEqual(store.problems(for: .routine).count, 1)
        XCTAssertEqual(store.problems(for: .routine).first?.folder.lastPathComponent, "dup")
        // Disabled routine still appears in launcherActions, while disabled actions do not.
        XCTAssertEqual(store.launcherActions.map(\.name), ["make", "Dup", "ok"])
        // Default timeouts: 30s for action, 60s for routine.
        XCTAssertEqual(store.actions[0].timeout, 30)
        XCTAssertEqual(store.routines[0].timeout, 60)
    }

    func testActionEqualityIncludesKindAndRoutinesWorkWithoutActionsFolder() {
        let a = Action(id: "x", kind: .action, manifest: ActionManifest(name: "x", runner: .bash, entry: "main.sh"), directory: nil)
        let r = Action(id: "x", kind: .routine, manifest: ActionManifest(name: "x", runner: .bash, entry: "main.sh"), directory: nil)
        XCTAssertNotEqual(a, r)

        let tmp = TempDir()
        tmp.write("routines/solo/routine.json", #"{"name":"solo","runner":"bash","entry":"main.sh"}"#)
        let store = ActionStore(configDirectory: tmp.url)
        XCTAssertEqual(store.actions, [])
        XCTAssertEqual(store.routines.map(\.id), ["routine/solo"])
        XCTAssertFalse(store.routines[0].isScheduled, "No schedule means not scheduled even when enabled is omitted")
    }

    // MARK: - RoutineState persistence & BrokenFile recovery

    func testStateAndOutputPersistenceAndBrokenFileRecovery() throws {
        let tmp = TempDir()
        let dir = tmp.url.appendingPathComponent("routines/fx", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stateStore = RoutineStateStore()

        var state = RoutineState(enabledAt: date(2026, 12, 29, 8, 0, 0))
        let outcome = ActionOutcome(kind: .failure("Exited with code 1."), output: "partial\n", errorOutput: "line1\nboom\n")
        state.recordRun(
            outcome: outcome,
            startedAt: date(2026, 12, 29, 9, 0, 0),
            finishedAt: date(2026, 12, 29, 9, 0, 4),
            scheduled: true,
            scheduledFor: date(2026, 12, 29, 9, 0, 0)
        )
        stateStore.saveState(state, for: dir)
        let output = try XCTUnwrap(RoutineOutput(
            outcome: outcome,
            startedAt: date(2026, 12, 29, 9, 0, 0),
            finishedAt: date(2026, 12, 29, 9, 0, 4)
        ))
        stateStore.saveOutput(output, for: dir)

        let loadedState = stateStore.loadState(for: dir)
        XCTAssertEqual(loadedState, state)
        XCTAssertEqual(loadedState.unseenFailure?.message, "boom")
        XCTAssertEqual(stateStore.loadOutput(for: dir), output)

        // Corrupt state.json is preserved as .broken-* on fresh load and returns a fresh state.
        let stateURL = RoutineStateStore.stateURL(in: dir)
        try "{corrupt".write(to: stateURL, atomically: true, encoding: .utf8)
        let freshStore = RoutineStateStore()
        let recovered = freshStore.loadState(for: dir, now: date(2026, 12, 29, 10, 0, 0))
        XCTAssertEqual(recovered, RoutineState())
        let jumperDir = dir.appendingPathComponent(".jumper", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(atPath: jumperDir.path)
        XCTAssertTrue(files.contains { $0.hasPrefix("state.json.broken-") })
    }

    func testRecordRunRulesForScheduledDirectAndCancelled() {
        var state = RoutineState()
        let t1 = date(2026, 12, 29, 9, 0, 0)
        let t2 = date(2026, 12, 29, 9, 0, 4)
        let t3 = date(2026, 12, 29, 10, 0, 0)

        // Direct run updates last result only, leaves no alerts.
        state.recordRun(outcome: ActionOutcome(kind: .failure("err"), output: "", errorOutput: "bad"),
                        startedAt: t1, finishedAt: t2, scheduled: false)
        XCTAssertEqual(state.lastStatus, .failure)
        XCTAssertNil(state.unseenFailure)
        XCTAssertNil(state.unseenSuccess)

        // Scheduled failure sets unseenFailure.
        state.recordRun(outcome: ActionOutcome(kind: .failure("err"), output: "", errorOutput: "net down"),
                        startedAt: t1, finishedAt: t2, scheduled: true, scheduledFor: t1)
        XCTAssertEqual(state.unseenFailure, RoutineState.UnseenFailure(at: t2, message: "net down"))

        // Later scheduled success does NOT clear unseenFailure, and increments unseenSuccess.
        state.recordRun(outcome: ActionOutcome(kind: .success, output: "ok", errorOutput: ""),
                        startedAt: t3, finishedAt: t3, scheduled: true, scheduledFor: t3)
        XCTAssertEqual(state.lastStatus, .success)
        XCTAssertEqual(state.unseenFailure?.message, "net down")
        XCTAssertEqual(state.unseenSuccess, RoutineState.UnseenSuccess(count: 1, lastAt: t3))

        // Cancelled run changes nothing at all.
        let snapshot = state
        state.recordRun(outcome: ActionOutcome(kind: .cancelled, output: "x", errorOutput: "y"),
                        startedAt: t3, finishedAt: t3, scheduled: true, scheduledFor: t3)
        XCTAssertEqual(state, snapshot)
    }

    // MARK: - Alert summary combinations, acknowledgement, recurrence, restart

    func testAlertSummaryAllCombinationsKoreanAndEnglish() {
        let before = AppLanguage.current
        defer { AppLanguage.current = before }

        let t1 = date(2026, 12, 29, 9, 0, 4)
        let tOlder = date(2026, 12, 28, 8, 0, 0)

        // None.
        XCTAssertNil(RoutineAlert.summarize([], calendar: cal))

        let oneFail = [RoutineAlertItem(
            routineID: "routine/fx", name: "환율",
            state: RoutineState(unseenFailure: .init(at: t1, message: "err"))
        )]
        let twoFails = oneFail + [RoutineAlertItem(
            routineID: "routine/weather", name: "날씨",
            state: RoutineState(unseenFailure: .init(at: tOlder, message: "err"))
        )]
        let threeFails = twoFails + [RoutineAlertItem(
            routineID: "routine/news", name: "뉴스",
            state: RoutineState(unseenFailure: .init(at: tOlder, message: "err"))
        )]

        let oneSucc = [RoutineAlertItem(
            routineID: "routine/fx", name: "환율",
            state: RoutineState(unseenSuccess: .init(count: 1, lastAt: t1))
        )]
        let oneSuccMany = [RoutineAlertItem(
            routineID: "routine/fx", name: "환율",
            state: RoutineState(unseenSuccess: .init(count: 3, lastAt: t1))
        )]
        let twoSucc = [
            RoutineAlertItem(routineID: "routine/fx", name: "환율",
                             state: RoutineState(unseenSuccess: .init(count: 2, lastAt: t1))),
            RoutineAlertItem(routineID: "routine/weather", name: "날씨",
                             state: RoutineState(unseenSuccess: .init(count: 1, lastAt: tOlder))),
        ]
        let threeSucc = twoSucc + [
            RoutineAlertItem(routineID: "routine/news", name: "뉴스",
                             state: RoutineState(unseenSuccess: .init(count: 2, lastAt: tOlder))),
        ]

        // Korean exact strings from DESIGN 4.
        AppLanguage.current = .korean
        XCTAssertEqual(RoutineAlert.summarize(oneFail, calendar: cal)?.message,
                       "2026-12-29 09:00:04에 환율 루틴에서 에러가 발생했습니다.")
        XCTAssertEqual(RoutineAlert.summarize(twoFails, calendar: cal)?.message,
                       "2026-12-29에 환율 외 1개의 루틴에서 에러가 발생했습니다.")
        XCTAssertEqual(RoutineAlert.summarize(threeFails, calendar: cal)?.message,
                       "2026-12-29에 환율 외 2개의 루틴에서 에러가 발생했습니다.")
        XCTAssertEqual(RoutineAlert.summarize(oneSucc, calendar: cal)?.message,
                       "2026-12-29 09:00:04에 환율 루틴 실행이 성공하였습니다.")
        XCTAssertEqual(RoutineAlert.summarize(oneSuccMany, calendar: cal)?.message,
                       "2026-12-29 환율 루틴을 총 3번 수행했습니다.")
        XCTAssertEqual(RoutineAlert.summarize(twoSucc, calendar: cal)?.message,
                       "2026-12-29 환율 외 1개의 루틴을 총 3번 수행했습니다.")
        XCTAssertEqual(RoutineAlert.summarize(threeSucc, calendar: cal)?.message,
                       "2026-12-29 환율 외 2개의 루틴을 총 5번 수행했습니다.")

        // English singular/plural distinction.
        AppLanguage.current = .english
        XCTAssertEqual(RoutineAlert.summarize(oneFail, calendar: cal)?.message,
                       "2026-12-29 09:00:04: “환율” routine failed.")
        XCTAssertEqual(RoutineAlert.summarize(twoFails, calendar: cal)?.message,
                       "2026-12-29: “환율” and 1 other routine failed.")
        XCTAssertEqual(RoutineAlert.summarize(threeFails, calendar: cal)?.message,
                       "2026-12-29: “환율” and 2 other routines failed.")
        XCTAssertEqual(RoutineAlert.summarize(oneSucc, calendar: cal)?.message,
                       "2026-12-29 09:00:04: “환율” routine succeeded.")
        XCTAssertEqual(RoutineAlert.summarize(oneSuccMany, calendar: cal)?.message,
                       "2026-12-29: “환율” routine ran 3 times.")
        XCTAssertEqual(RoutineAlert.summarize(twoSucc, calendar: cal)?.message,
                       "2026-12-29: “환율” and 1 other routine ran 3 times.")
        XCTAssertEqual(RoutineAlert.summarize(threeSucc, calendar: cal)?.message,
                       "2026-12-29: “환율” and 2 other routines ran 5 times.")
    }

    func testFailureHidesAndConsumesSuccessAndAckPersistsAcrossRestart() throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let r1 = try store.add(ActionManifest(name: "fx", runner: .bash, entry: "main.sh"), kind: .routine, script: "true")
        let r2 = try store.add(ActionManifest(name: "weather", runner: .bash, entry: "main.sh"), kind: .routine, script: "true")
        let stateStore = RoutineStateStore()
        let t1 = date(2026, 12, 29, 9, 0, 4)

        var s1 = RoutineState()
        s1.recordRun(outcome: ActionOutcome(kind: .failure("err"), output: "", errorOutput: "boom"),
                     startedAt: t1, finishedAt: t1, scheduled: true, scheduledFor: t1)
        stateStore.saveState(s1, for: r1.directory!)

        var s2 = RoutineState()
        s2.recordRun(outcome: ActionOutcome(kind: .success, output: "sunny", errorOutput: ""),
                     startedAt: t1, finishedAt: t1, scheduled: true, scheduledFor: t1)
        stateStore.saveState(s2, for: r2.directory!)

        func currentItems() -> [RoutineAlertItem] {
            let fresh = RoutineStateStore()
            return [r1, r2].map {
                RoutineAlertItem(routineID: $0.id, name: $0.name, state: fresh.loadState(for: $0.directory!))
            }
        }

        // Failure wins over success, AND marks the hidden success as consumed.
        let alert = try XCTUnwrap(RoutineAlert.summarize(currentItems(), calendar: cal))
        XCTAssertEqual(alert.kind, .failure)
        XCTAssertEqual(alert.singleRoutineID, r1.id)
        XCTAssertEqual(alert.consumedSuccessRoutineIDs, [r2.id])

        // Presenting clears consumed successes.
        stateStore.clearUnseenSuccesses(in: [r2.directory!])

        // Still fails on reopen until acknowledged (even with a fresh store / restart).
        XCTAssertEqual(RoutineAlert.summarize(currentItems(), calendar: cal)?.kind, .failure)

        // Acknowledge single failure -> now no alert at all (hidden success was NOT carried over!).
        stateStore.acknowledgeFailure(for: r1.directory!)
        XCTAssertNil(RoutineAlert.summarize(currentItems(), calendar: cal))

        // Recurrence: failing again shows the alert again.
        var s1Again = stateStore.loadState(for: r1.directory!)
        let t2 = date(2026, 12, 29, 10, 0, 0)
        s1Again.recordRun(outcome: ActionOutcome(kind: .failure("err"), output: "", errorOutput: "boom2"),
                          startedAt: t2, finishedAt: t2, scheduled: true, scheduledFor: t2)
        stateStore.saveState(s1Again, for: r1.directory!)
        XCTAssertEqual(RoutineAlert.summarize(currentItems(), calendar: cal)?.kind, .failure)

        // Acknowledge all clears it too.
        stateStore.acknowledgeAllFailures(in: [r1.directory!, r2.directory!])
        XCTAssertNil(RoutineAlert.summarize(currentItems(), calendar: cal))
    }

    func testAlertSummaryUsesGregorianDatesEvenWithBuddhistCalendar() {
        let before = AppLanguage.current
        defer { AppLanguage.current = before }
        AppLanguage.current = .english

        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let t = date(2026, 12, 29, 9, 0, 4)
        let items = [RoutineAlertItem(
            routineID: "routine/fx", name: "fx",
            state: RoutineState(unseenFailure: .init(at: t, message: "err"))
        )]
        XCTAssertEqual(
            RoutineAlert.summarize(items, calendar: buddhist)?.message,
            "2026-12-29 09:00:04: “fx” routine failed."
        )
    }

    func testConcurrentAcknowledgeAndClearSuccessDoNotLoseUpdates() throws {
        let tmp = TempDir()
        let dir = tmp.url.appendingPathComponent("routines/race", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stateStore = RoutineStateStore()
        let t = date(2026, 12, 29, 9, 0, 0)

        for round in 0..<200 {
            stateStore.saveState(
                RoutineState(
                    unseenFailure: .init(at: t, message: "err"),
                    unseenSuccess: .init(count: 1, lastAt: t)
                ),
                for: dir
            )
            let group = DispatchGroup()
            DispatchQueue.global(qos: .userInteractive).async(group: group) {
                stateStore.acknowledgeFailure(for: dir)
            }
            DispatchQueue.global(qos: .userInteractive).async(group: group) {
                stateStore.clearUnseenSuccess(for: dir)
            }
            group.wait()

            let finalState = stateStore.loadState(for: dir)
            XCTAssertNil(finalState.unseenFailure, "Lost acknowledgeFailure on round \(round)")
            XCTAssertNil(finalState.unseenSuccess, "Lost clearUnseenSuccess on round \(round)")
        }
    }

    // MARK: - UsageStore counts, 1.2.0 compatibility, and sortedActions

    func testUsageStoreCountsLegacyCompatibilityPruningAndActionSort() throws {
        let tmp = TempDir()
        // 1.2.0 format (no `counts` field).
        tmp.write("usage.json", """
        {
          "action:legacy": {
            "days": ["2026-12-28", "2026-12-29"],
            "last": "2026-12-29T08:00:00Z"
          }
        }
        """)
        let now = date(2026, 12, 29, 12, 0, 0)
        let usage = UsageStore(directory: tmp.url)

        // Legacy entry counts 1 per day.
        XCTAssertEqual(usage.stats(for: "action:legacy").recentCount(now: now, calendar: cal), 2)

        // Recording more runs today increments counts, prunes > 90 days, keeps `days` for 1.2.0.
        let oldDay = cal.date(byAdding: .day, value: -100, to: now)!
        usage.record("action:burst", at: oldDay, calendar: cal)
        usage.record("action:burst", at: now, calendar: cal)
        usage.record("action:burst", at: now.addingTimeInterval(60), calendar: cal)
        usage.record("action:burst", at: now.addingTimeInterval(120), calendar: cal)
        usage.record("action:legacy", at: now.addingTimeInterval(30), calendar: cal)

        let reloaded = UsageStore(directory: tmp.url)
        let burstStats = reloaded.stats(for: "action:burst")
        XCTAssertEqual(burstStats.days.count, 1)
        XCTAssertEqual(burstStats.recentDays(now: now, calendar: cal), 1)
        XCTAssertEqual(burstStats.recentCount(now: now, calendar: cal), 3)
        // Legacy had 2 days (1 each) + 1 new run today = 3 total!
        XCTAssertEqual(reloaded.stats(for: "action:legacy").recentCount(now: now, calendar: cal), 3)

        // Verify JSON keeps 1.2.0-readable keys (`days`, `last`) alongside `counts`.
        let raw = try Data(contentsOf: tmp.url.appendingPathComponent("usage.json"))
        let obj = try JSONSerialization.jsonObject(with: raw) as! [String: [String: Any]]
        XCTAssertEqual(obj["action:burst"]?["days"] as? [String], ["2026-12-29"])
        XCTAssertEqual((obj["action:burst"]?["counts"] as? [String: Int])?["2026-12-29"], 3)

        // sortedActions: 90-day count desc -> last used desc -> name asc.
        let aBurst = testAction("burst")      // count 3, last = now + 120s
        let aLegacy = testAction("legacy")    // count 3, last = now + 30s
        let aBeta = testAction("beta")        // count 0
        let aAlpha = testAction("alpha")      // count 0
        let sorted = reloaded.sortedActions([aBeta, aLegacy, aAlpha, aBurst], now: now, calendar: cal)
        XCTAssertEqual(sorted.map(\.name), ["burst", "legacy", "alpha", "beta"])
    }

    // MARK: - Config missedRoutines

    func testConfigMissedRoutinesDefaultRoundTripAndBrokenPreservation() {
        XCTAssertEqual(JumperConfig().missedRoutines, .runOnce)
        let tmp = TempDir()
        tmp.write("config.json", #"{"missedRoutines":"bogus","searchURL":"https://x.test/?q={query}"}"#)
        let loaded = JumperConfig.load(from: tmp.url)
        XCTAssertEqual(loaded.missedRoutines, .runOnce)
        XCTAssertEqual(loaded.searchURL, "https://x.test/?q={query}")
        XCTAssertFalse(JumperConfig.isFullyReadable(Data(#"{"missedRoutines":"bogus"}"#.utf8)))
        XCTAssertTrue(JumperConfig.isFullyReadable(Data(#"{"missedRoutines":"skip"}"#.utf8)))

        var cfg = loaded
        cfg.missedRoutines = .skip
        cfg.save(to: tmp.url)
        XCTAssertEqual(JumperConfig.load(from: tmp.url).missedRoutines, .skip)
        let copies = ((try? FileManager.default.contentsOfDirectory(at: tmp.url, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("config.json.broken-") }
        XCTAssertEqual(copies.count, 1)
    }

    func testEApplyScheduleEnablesUnscheduledRoutineAndKeepsPausedRoutinePaused() {
        // File-added routine starts unscheduled and disabled.
        var m = ActionManifest(name: "file-r", runner: .bash, entry: "main.sh", enabled: false, schedule: nil)
        m.applySchedule(.daily(time: ClockTime(hour: 9, minute: 0)!))
        XCTAssertEqual(m.schedule, .daily(time: ClockTime(hour: 9, minute: 0)!))
        XCTAssertNil(m.enabled, "Picking a schedule from None must enable scheduling")

        // User pauses it, then edits the schedule -> must stay paused.
        m.enabled = false
        m.applySchedule(.daily(time: ClockTime(hour: 10, minute: 0)!))
        XCTAssertEqual(m.schedule, .daily(time: ClockTime(hour: 10, minute: 0)!))
        XCTAssertEqual(m.enabled, false, "Changing schedule on a paused routine must keep it paused")

        // Clearing schedule pauses it.
        m.enabled = nil
        m.applySchedule(nil)
        XCTAssertNil(m.schedule)
        XCTAssertEqual(m.enabled, false)
    }

    // MARK: - Stage 4B: Consuming alerts only up to shown snapshot

    func testAlertConsumptionAndAcknowledgePreserveRunsAfterSnapshot() throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let rFail = try store.add(ActionManifest(name: "fx", runner: .bash, entry: "main.sh"), kind: .routine, script: "true")
        let rSucc = try store.add(ActionManifest(name: "weather", runner: .bash, entry: "main.sh"), kind: .routine, script: "true")
        let stateStore = RoutineStateStore()
        let t0 = date(2026, 12, 29, 9, 0, 0)
        let t1 = date(2026, 12, 29, 9, 5, 0)
        let t2 = date(2026, 12, 29, 9, 10, 0)

        // Before panel opens: rSucc succeeded twice at t0, rFail failed at t0.
        stateStore.updateState(for: rSucc.directory!) {
            $0.recordRun(outcome: ActionOutcome(kind: .success, output: "ok1", errorOutput: ""),
                         startedAt: t0, finishedAt: t0, scheduled: true, scheduledFor: t0)
            $0.recordRun(outcome: ActionOutcome(kind: .success, output: "ok2", errorOutput: ""),
                         startedAt: t0, finishedAt: t0, scheduled: true, scheduledFor: t0)
        }
        stateStore.updateState(for: rFail.directory!) {
            $0.recordRun(outcome: ActionOutcome(kind: .failure("err1"), output: "", errorOutput: "boom1"),
                         startedAt: t0, finishedAt: t0, scheduled: true, scheduledFor: t0)
        }

        let alert = try XCTUnwrap(RoutineAlert.summarize([
            RoutineAlertItem(routineID: rFail.id, name: rFail.name, state: stateStore.loadState(for: rFail.directory!)),
            RoutineAlertItem(routineID: rSucc.id, name: rSucc.name, state: stateStore.loadState(for: rSucc.directory!)),
        ], calendar: cal))

        // After snapshot: rSucc succeeds again at t1 and t2; rFail fails AGAIN at t1.
        stateStore.updateState(for: rSucc.directory!) {
            $0.recordRun(outcome: ActionOutcome(kind: .success, output: "ok3", errorOutput: ""),
                         startedAt: t1, finishedAt: t1, scheduled: true, scheduledFor: t1)
            $0.recordRun(outcome: ActionOutcome(kind: .success, output: "ok4", errorOutput: ""),
                         startedAt: t2, finishedAt: t2, scheduled: true, scheduledFor: t2)
        }
        stateStore.updateState(for: rFail.directory!) {
            $0.recordRun(outcome: ActionOutcome(kind: .failure("err2"), output: "", errorOutput: "boom2"),
                         startedAt: t1, finishedAt: t1, scheduled: true, scheduledFor: t1)
        }

        // Consume only what was shown in the snapshot (count/timestamp bounded).
        let successItems = alert.consumedSuccesses.compactMap { snap -> (directory: URL, count: Int, lastAt: Date)? in
            guard let dir = store.routine(id: snap.routineID)?.directory else { return nil }
            return (dir, snap.count, snap.lastAt)
        }
        let failureItems = alert.shownFailures.compactMap { snap -> (directory: URL, upTo: Date)? in
            guard let dir = store.routine(id: snap.routineID)?.directory else { return nil }
            return (dir, snap.at)
        }
        stateStore.consumeUnseenSuccesses(successItems)
        stateStore.acknowledgeFailures(failureItems)

        let reloaded = RoutineStateStore()
        let succAfter = reloaded.loadState(for: rSucc.directory!)
        let failAfter = reloaded.loadState(for: rFail.directory!)
        XCTAssertEqual(succAfter.unseenSuccess, RoutineState.UnseenSuccess(count: 2, lastAt: t2),
                       "Only the 2 shown successes should be subtracted, leaving the 2 post-snapshot successes")
        XCTAssertEqual(failAfter.unseenFailure, RoutineState.UnseenFailure(at: t1, message: "boom2"),
                       "Failure that occurred after the shown alert snapshot must NOT be acknowledged")

        // Next open snapshots the remaining 2 successes and the t1 failure -> consuming/acknowledging clears both.
        let nextAlert = try XCTUnwrap(RoutineAlert.summarize([
            RoutineAlertItem(routineID: rFail.id, name: rFail.name, state: reloaded.loadState(for: rFail.directory!)),
            RoutineAlertItem(routineID: rSucc.id, name: rSucc.name, state: reloaded.loadState(for: rSucc.directory!)),
        ], calendar: cal))
        reloaded.consumeUnseenSuccesses(nextAlert.consumedSuccesses.compactMap { snap in
            guard let dir = store.routine(id: snap.routineID)?.directory else { return nil }
            return (dir, snap.count, snap.lastAt)
        })
        reloaded.acknowledgeFailures(nextAlert.shownFailures.compactMap { snap in
            guard let dir = store.routine(id: snap.routineID)?.directory else { return nil }
            return (dir, snap.at)
        })

        let finalStore = RoutineStateStore()
        XCTAssertNil(finalStore.loadState(for: rSucc.directory!).unseenSuccess)
        XCTAssertNil(finalStore.loadState(for: rFail.directory!).unseenFailure)
    }

    func testActionStoreReloadCacheReflectsDirectManifestEditsImmediately() throws {
        let tmp = TempDir()
        tmp.write("actions/a/action.json", #"{"name":"alpha","runner":"bash","entry":"main.sh"}"#)
        tmp.write("routines/r/routine.json", #"{"name":"beta","runner":"bash","entry":"main.sh","timeout":60}"#)

        let store = ActionStore(configDirectory: tmp.url)
        XCTAssertEqual(store.actions.map(\.name), ["alpha"])
        XCTAssertEqual(store.routines.map(\.name), ["beta"])
        XCTAssertFalse(store.reload(), "Unchanged manifests should report no change")

        // Direct edit on disk (same size or different size) must be picked up on next reload.
        tmp.write("actions/a/action.json", #"{"name":"gamma","runner":"bash","entry":"main.sh"}"#)
        tmp.write("routines/r/routine.json", #"{"name":"delta","runner":"bash","entry":"main.sh","timeout":90}"#)
        XCTAssertTrue(store.reload(), "Direct edits on disk must invalidate the manifest cache")
        XCTAssertEqual(store.actions.map(\.name), ["gamma"])
        XCTAssertEqual(store.routines.map(\.name), ["delta"])
        XCTAssertEqual(store.routines.first?.manifest.timeout, 90)
        XCTAssertFalse(store.reload(), "Subsequent reload with no edits reports unchanged")
    }
}

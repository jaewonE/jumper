import XCTest

final class RoutineSchedulerTests: XCTestCase {
    private final class FakeTimerToken: RoutineTimerToken {
        let fireAt: Date
        let leeway: TimeInterval
        let handler: () -> Void
        var cancelled = false

        init(fireAt: Date, leeway: TimeInterval, handler: @escaping () -> Void) {
            self.fireAt = fireAt
            self.leeway = leeway
            self.handler = handler
        }

        func cancel() { cancelled = true }
    }

    private final class FakeTimerDriver {
        private let lock = NSLock()
        private var current: FakeTimerToken?
        private var _createdCount = 0

        var activeTimer: FakeTimerToken? {
            lock.withLock { current?.cancelled == false ? current : nil }
        }

        var createdCount: Int {
            lock.withLock { _createdCount }
        }

        func makeToken(fireAt: Date, leeway: TimeInterval, handler: @escaping () -> Void) -> RoutineTimerToken {
            lock.withLock {
                let token = FakeTimerToken(fireAt: fireAt, leeway: leeway, handler: handler)
                current = token
                _createdCount += 1
                return token
            }
        }

        func fire() {
            let token: FakeTimerToken? = lock.withLock {
                let t = current
                if t?.cancelled == false { t?.cancelled = true }
                return t
            }
            token?.handler()
        }
    }

    private final class FakeClock {
        private let lock = NSLock()
        private var _now: Date
        private var _calendar: Calendar

        init(now: Date, timeZone: String = "Asia/Seoul") {
            _now = now
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(identifier: timeZone)!
            _calendar = cal
        }

        var now: Date {
            get { lock.withLock { _now } }
            set { lock.withLock { _now = newValue } }
        }

        var calendar: Calendar {
            get { lock.withLock { _calendar } }
            set { lock.withLock { _calendar = newValue } }
        }

        func advance(by seconds: TimeInterval) {
            lock.withLock { _now = _now.addingTimeInterval(seconds) }
        }
    }

    private func makeDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int, _ s: Int = 0, tz: String = "Asia/Seoul") -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: tz)!
        return cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min, second: s))!
    }

    private func waitUntil(timeout: TimeInterval = 3.0, _ condition: @escaping () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    @discardableResult
    private func addRoutine(
        _ store: ActionStore,
        name: String,
        schedule: RoutineSchedule?,
        enabled: Bool? = nil
    ) throws -> Action {
        try store.add(
            ActionManifest(name: name, runner: .bash, entry: "main.sh", enabled: enabled, schedule: schedule),
            kind: .routine,
            script: "echo ok"
        )
    }

    // MARK: - Zero routines / single timer

    func testNoScheduledRoutinesCreatesZeroTimers() throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let clock = FakeClock(now: makeDate(2026, 12, 29, 8, 0))
        let timers = FakeTimerDriver()

        let scheduler = RoutineScheduler(
            store: store,
            missedPolicy: .runOnce,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { timers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { _, _, _ in ActionOutcome(kind: .success, output: "", errorOutput: "") }
        )
        scheduler.start()
        XCTAssertNil(timers.activeTimer)
        XCTAssertNil(scheduler.nextScheduledFireDate)
        XCTAssertEqual(timers.createdCount, 0)

        // Disabled or unscheduled routines also create zero timers.
        try addRoutine(store, name: "paused", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!), enabled: false)
        try addRoutine(store, name: "nosched", schedule: nil)
        scheduler.recalculate()
        XCTAssertNil(timers.activeTimer)
        XCTAssertEqual(timers.createdCount, 0)
    }

    // MARK: - Missed runs: runOnce (once even after many missed, 15s delay on start/wake) and skip

    func testMissedRunOnceDelays15SecondsAfterStartAndRunsOnlyOnceAfterMultipleMisses() async throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let r = try addRoutine(store, name: "daily", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let stateStore = RoutineStateStore()
        // Last processed was 5 days ago -> 5 occurrences missed (Dec 25, 26, 27, 28, 29 09:00).
        stateStore.saveState(
            RoutineState(
                enabledAt: makeDate(2026, 12, 20, 8, 0),
                lastProcessedScheduledAt: makeDate(2026, 12, 24, 9, 0)
            ),
            for: r.directory!
        )

        let startTime = makeDate(2026, 12, 29, 10, 0, 0)
        let clock = FakeClock(now: startTime)
        let timers = FakeTimerDriver()
        let lock = NSLock()
        var ranNames: [String] = []

        let scheduler = RoutineScheduler(
            store: store,
            stateStore: stateStore,
            missedPolicy: .runOnce,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { timers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { routine, background, _ in
                XCTAssertTrue(background)
                lock.withLock { ranNames.append(routine.name) }
                return ActionOutcome(kind: .success, output: "ok", errorOutput: "")
            }
        )

        scheduler.start()
        // Must wait 15s after start before running the missed routine.
        XCTAssertEqual(timers.activeTimer?.fireAt, startTime.addingTimeInterval(15))
        XCTAssertEqual(timers.activeTimer?.leeway, 5)
        XCTAssertEqual(lock.withLock { ranNames }, [])

        // Fire at +15s -> executes ONCE only, then arms timer for tomorrow 09:00.
        clock.advance(by: 15)
        timers.fire()
        await waitUntil {
            lock.withLock { ranNames.count == 1 } && !scheduler.isRunning(r.id) && timers.activeTimer != nil
        }

        XCTAssertEqual(lock.withLock { ranNames }, ["daily"])
        XCTAssertEqual(timers.activeTimer?.fireAt, makeDate(2026, 12, 30, 9, 0))
    }

    func testMissedRunSkipAdvancesCalendarAndIntervalWithoutRunning() throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let rCal = try addRoutine(store, name: "cal", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let rInt = try addRoutine(store, name: "int", schedule: .interval(minutes: 60))
        let stateStore = RoutineStateStore()
        stateStore.saveState(
            RoutineState(
                enabledAt: makeDate(2026, 12, 28, 8, 0),
                lastProcessedScheduledAt: makeDate(2026, 12, 28, 9, 0)
            ),
            for: rCal.directory!
        )
        stateStore.saveState(
            RoutineState(
                enabledAt: makeDate(2026, 12, 29, 7, 0),
                lastFinishedAt: makeDate(2026, 12, 29, 8, 0)
            ),
            for: rInt.directory!
        )

        // Now is 09:30 (30 min past both 09:00 due times -> missed).
        let now = makeDate(2026, 12, 29, 9, 30)
        let clock = FakeClock(now: now)
        let timers = FakeTimerDriver()
        var ran = 0

        let scheduler = RoutineScheduler(
            store: store,
            stateStore: stateStore,
            missedPolicy: .skip,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { timers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { _, _, _ in ran += 1; return ActionOutcome(kind: .success, output: "", errorOutput: "") }
        )

        scheduler.start()
        XCTAssertEqual(ran, 0)
        // Interval skipped from 09:30 -> next is 10:30 (earlier than calendar's tomorrow 09:00).
        XCTAssertEqual(timers.activeTimer?.fireAt, makeDate(2026, 12, 29, 10, 30))
        XCTAssertEqual(stateStore.loadState(for: rCal.directory!).lastProcessedScheduledAt, makeDate(2026, 12, 29, 9, 0))
        XCTAssertEqual(stateStore.loadState(for: rInt.directory!).lastProcessedScheduledAt, now)
    }

    // MARK: - Queued wait is not missed & 10 simultaneous routines serialize

    func testQueuedWaitTimeIsNotTreatedAsMissed() async throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let rA = try addRoutine(store, name: "a-slow", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let rB = try addRoutine(store, name: "b-wait", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let stateStore = RoutineStateStore()
        for r in [rA, rB] {
            stateStore.saveState(RoutineState(enabledAt: makeDate(2026, 12, 29, 8, 0)), for: r.directory!)
        }

        let clock = FakeClock(now: makeDate(2026, 12, 29, 8, 59))
        let timers = FakeTimerDriver()
        let lock = NSLock()
        var started: [String] = []
        var releaseA: CheckedContinuation<ActionOutcome, Never>?

        let scheduler = RoutineScheduler(
            store: store,
            stateStore: stateStore,
            missedPolicy: .skip,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { timers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { routine, _, _ in
                lock.withLock { started.append(routine.name) }
                if routine.name == "a-slow" {
                    return await withCheckedContinuation { cont in
                        lock.withLock { releaseA = cont }
                    }
                }
                return ActionOutcome(kind: .success, output: "ok", errorOutput: "")
            }
        )

        scheduler.start()
        XCTAssertEqual(timers.activeTimer?.fireAt, makeDate(2026, 12, 29, 9, 0))

        // Both due at 09:00; a-slow starts, b-wait sits in queue.
        clock.now = makeDate(2026, 12, 29, 9, 0)
        timers.fire()
        await waitUntil { lock.withLock { releaseA != nil } }

        // a-slow takes 10 minutes (> 5 min missed threshold), even with policy == .skip!
        clock.advance(by: 10 * 60)
        let cont: CheckedContinuation<ActionOutcome, Never>? = lock.withLock {
            let c = releaseA; releaseA = nil; return c
        }
        cont?.resume(returning: ActionOutcome(kind: .success, output: "done", errorOutput: ""))

        await waitUntil {
            lock.withLock { started.count == 2 } && !scheduler.isRunning(rB.id)
        }
        XCTAssertEqual(lock.withLock { started }, ["a-slow", "b-wait"])
    }

    func testTenSimultaneousRoutinesRunSeriallyWithoutOverlap() async throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let stateStore = RoutineStateStore()
        for i in 0..<10 {
            let name = String(format: "r%02d", i)
            let r = try addRoutine(store, name: name, schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
            stateStore.saveState(RoutineState(enabledAt: makeDate(2026, 12, 29, 8, 0)), for: r.directory!)
        }

        let clock = FakeClock(now: makeDate(2026, 12, 29, 8, 59))
        let timers = FakeTimerDriver()
        let lock = NSLock()
        var currentActive = 0
        var maxActive = 0
        var executed: [String] = []

        let scheduler = RoutineScheduler(
            store: store,
            stateStore: stateStore,
            missedPolicy: .runOnce,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { timers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { routine, background, _ in
                XCTAssertTrue(background)
                lock.withLock {
                    currentActive += 1
                    maxActive = max(maxActive, currentActive)
                }

                await Task.yield()

                lock.withLock {
                    executed.append(routine.name)
                    currentActive -= 1
                }
                return ActionOutcome(kind: .success, output: routine.name, errorOutput: "")
            }
        )

        scheduler.start()
        clock.now = makeDate(2026, 12, 29, 9, 0)
        timers.fire()

        await waitUntil {
            lock.withLock { executed.count == 10 && currentActive == 0 }
        }

        let snapshot = lock.withLock { (maxActive, executed) }
        XCTAssertEqual(snapshot.0, 1, "Scheduled routines must never overlap")
        XCTAssertEqual(snapshot.1, (0..<10).map { String(format: "r%02d", $0) })
    }

    // MARK: - Reload manifest before run & direct runNow coalescing / cancellation

    func testManifestReloadedBeforeRunSkipsDeletedOrDisabledRoutine() async throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let rA = try addRoutine(store, name: "a-first", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let rB = try addRoutine(store, name: "b-disabled", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let rC = try addRoutine(store, name: "c-deleted", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let stateStore = RoutineStateStore()
        for r in [rA, rB, rC] {
            stateStore.saveState(RoutineState(enabledAt: makeDate(2026, 12, 29, 8, 0)), for: r.directory!)
        }

        let clock = FakeClock(now: makeDate(2026, 12, 29, 8, 59))
        let timers = FakeTimerDriver()
        let lock = NSLock()
        var ran: [String] = []
        var releaseA: CheckedContinuation<ActionOutcome, Never>?

        let scheduler = RoutineScheduler(
            store: store,
            stateStore: stateStore,
            missedPolicy: .runOnce,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { timers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { routine, _, _ in
                lock.withLock { ran.append(routine.name) }
                if routine.name == "a-first" {
                    return await withCheckedContinuation { cont in
                        lock.withLock { releaseA = cont }
                    }
                }
                return ActionOutcome(kind: .success, output: "", errorOutput: "")
            }
        )

        scheduler.start()
        clock.now = makeDate(2026, 12, 29, 9, 0)
        timers.fire()
        await waitUntil { lock.withLock { releaseA != nil } }

        // While a-first runs: disable b-disabled on disk and delete c-deleted from disk.
        let bJSON = rB.directory!.appendingPathComponent("routine.json")
        try #"{"name":"b-disabled","runner":"bash","entry":"main.sh","enabled":false,"schedule":{"type":"calendar","unit":"day","every":1,"time":"09:00"}}"#
            .write(to: bJSON, atomically: true, encoding: .utf8)
        try FileManager.default.removeItem(at: rC.directory!)

        let cont: CheckedContinuation<ActionOutcome, Never>? = lock.withLock {
            let c = releaseA; releaseA = nil; return c
        }
        cont?.resume(returning: ActionOutcome(kind: .success, output: "", errorOutput: ""))

        await waitUntil { !scheduler.isRunning(rA.id) && timers.activeTimer != nil }
        XCTAssertEqual(lock.withLock { ran }, ["a-first"])
    }

    func testRunNowBypassesQueueCoalescesAndSupportsCancelWithoutMutatingState() async throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let rSlow = try addRoutine(store, name: "slow", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let rDirect = try addRoutine(store, name: "direct", schedule: .interval(minutes: 60))
        let stateStore = RoutineStateStore()
        stateStore.saveState(RoutineState(enabledAt: makeDate(2026, 12, 29, 8, 0)), for: rSlow.directory!)
        // rDirect is not due until 09:30, so only rSlow is due at 09:00.
        stateStore.saveState(RoutineState(enabledAt: makeDate(2026, 12, 29, 8, 30)), for: rDirect.directory!)

        let clock = FakeClock(now: makeDate(2026, 12, 29, 9, 0))
        let timers = FakeTimerDriver()
        let lock = NSLock()
        var directLaunchCount = 0
        var slowLaunchCount = 0
        var releaseSlow: CheckedContinuation<ActionOutcome, Never>?
        var releaseDirect: CheckedContinuation<ActionOutcome, Never>?
        var cancelDirectCalled = false

        let scheduler = RoutineScheduler(
            store: store,
            stateStore: stateStore,
            missedPolicy: .runOnce,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { timers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { routine, background, registerCancel in
                if routine.id == rSlow.id {
                    XCTAssertTrue(background)
                    lock.withLock { slowLaunchCount += 1 }
                    return await withCheckedContinuation { cont in
                        lock.withLock { releaseSlow = cont }
                    }
                }
                XCTAssertFalse(background, "Direct runNow must run in foreground mode")
                lock.withLock { directLaunchCount += 1 }
                return await withCheckedContinuation { cont in
                    lock.withLock { releaseDirect = cont }
                    registerCancel {
                        let pending: CheckedContinuation<ActionOutcome, Never>? = lock.withLock {
                            cancelDirectCalled = true
                            let p = releaseDirect; releaseDirect = nil; return p
                        }
                        pending?.resume(returning: ActionOutcome(kind: .cancelled, output: "", errorOutput: ""))
                    }
                }
            }
        )

        scheduler.start()
        // rSlow is due immediately at 09:00 and blocks the scheduled queue.
        await waitUntil { lock.withLock { releaseSlow != nil } }

        // runNow on rSlow while it is already running scheduled joins the in-flight run without launching again.
        let joinSlow = Task { await scheduler.runNow(rSlow) }
        await Task.yield()
        XCTAssertEqual(lock.withLock { slowLaunchCount }, 1)

        // Two concurrent runNow calls for rDirect bypass the queue AND coalesce into one execution!
        let t1 = Task { await scheduler.runNow(rDirect) }
        await waitUntil { lock.withLock { releaseDirect != nil } }
        let t2 = Task { await scheduler.runNow(rDirect) }
        await Task.yield()
        XCTAssertEqual(lock.withLock { directLaunchCount }, 1)

        // Cancel leaves state and output completely unchanged.
        scheduler.cancelRun(routineID: rDirect.id)
        let out1 = await t1.value
        let out2 = await t2.value
        XCTAssertEqual(out1.kind, .cancelled)
        XCTAssertEqual(out2.kind, .cancelled)
        XCTAssertTrue(lock.withLock { cancelDirectCalled })
        XCTAssertNil(stateStore.loadState(for: rDirect.directory!).lastFinishedAt)
        XCTAssertNil(stateStore.loadOutput(for: rDirect.directory!))

        // Direct run that succeeds updates last result but leaves no alert.
        let t3 = Task { await scheduler.runNow(rDirect) }
        await waitUntil { lock.withLock { releaseDirect != nil } }
        let directCont: CheckedContinuation<ActionOutcome, Never>? = lock.withLock {
            let c = releaseDirect; releaseDirect = nil; return c
        }
        directCont?.resume(returning: ActionOutcome(kind: .success, output: "fresh", errorOutput: ""))
        let out3 = await t3.value
        XCTAssertEqual(out3.kind, .success)

        let directState = stateStore.loadState(for: rDirect.directory!)
        XCTAssertEqual(directState.lastStatus, .success)
        XCTAssertNil(directState.unseenSuccess)
        XCTAssertEqual(stateStore.loadOutput(for: rDirect.directory!)?.stdout, "fresh")

        // Release slow routine cleanly and verify joined caller receives its outcome.
        let slowCont: CheckedContinuation<ActionOutcome, Never>? = lock.withLock {
            let c = releaseSlow; releaseSlow = nil; return c
        }
        slowCont?.resume(returning: ActionOutcome(kind: .success, output: "slow-ok", errorOutput: ""))
        let joinedOut = await joinSlow.value
        XCTAssertEqual(joinedOut.output, "slow-ok")
        await waitUntil { !scheduler.isRunning(rSlow.id) }
    }

    func testWakeDelaysMissedRunBy15Seconds() throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let r = try addRoutine(store, name: "morning", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let stateStore = RoutineStateStore()
        stateStore.saveState(RoutineState(enabledAt: makeDate(2026, 12, 29, 8, 0)), for: r.directory!)

        let clock = FakeClock(now: makeDate(2026, 12, 29, 8, 0))
        let timers = FakeTimerDriver()
        var ran = 0
        let scheduler = RoutineScheduler(
            store: store,
            stateStore: stateStore,
            missedPolicy: .runOnce,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { timers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { _, _, _ in ran += 1; return ActionOutcome(kind: .success, output: "", errorOutput: "") }
        )

        scheduler.start()
        XCTAssertEqual(timers.activeTimer?.fireAt, makeDate(2026, 12, 29, 9, 0))

        // Mac sleeps from 08:00 to 11:00 and wakes up.
        clock.now = makeDate(2026, 12, 29, 11, 0)
        scheduler.handleSystemWake()
        XCTAssertEqual(ran, 0)
        XCTAssertEqual(timers.activeTimer?.fireAt, makeDate(2026, 12, 29, 11, 0, 15))
    }

    func testTimeZoneChangeRecalculatesNextTimer() throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let r = try addRoutine(store, name: "tz", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let stateStore = RoutineStateStore()
        // 2026-12-29 08:00 KST (= 2026-12-28 18:00 EST).
        let now = makeDate(2026, 12, 29, 8, 0, tz: "Asia/Seoul")
        stateStore.saveState(RoutineState(enabledAt: now), for: r.directory!)

        let clock = FakeClock(now: now, timeZone: "Asia/Seoul")
        let timers = FakeTimerDriver()
        let scheduler = RoutineScheduler(
            store: store,
            stateStore: stateStore,
            missedPolicy: .runOnce,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { timers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { _, _, _ in ActionOutcome(kind: .success, output: "", errorOutput: "") }
        )

        scheduler.start()
        XCTAssertEqual(timers.activeTimer?.fireAt, makeDate(2026, 12, 29, 9, 0, tz: "Asia/Seoul"))

        var ny = Calendar(identifier: .gregorian)
        ny.timeZone = TimeZone(identifier: "America/New_York")!
        clock.calendar = ny
        scheduler.recalculate()
        XCTAssertEqual(timers.activeTimer?.fireAt, makeDate(2026, 12, 29, 9, 0, tz: "America/New_York"))
    }

    // MARK: - Regression tests for review items A, B, C, D, F

    func testACancelledScheduledRunMarksOccurrenceProcessedAndDoesNotRestart() async throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let r = try addRoutine(store, name: "daily", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let stateStore = RoutineStateStore()
        stateStore.saveState(RoutineState(enabledAt: makeDate(2026, 12, 29, 8, 0)), for: r.directory!)

        let clock = FakeClock(now: makeDate(2026, 12, 29, 9, 0))
        let timers = FakeTimerDriver()
        let lock = NSLock()
        var launchCount = 0
        var release: CheckedContinuation<ActionOutcome, Never>?

        let scheduler = RoutineScheduler(
            store: store,
            stateStore: stateStore,
            missedPolicy: .runOnce,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { timers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { _, _, registerCancel in
                lock.withLock { launchCount += 1 }
                return await withCheckedContinuation { cont in
                    lock.withLock { release = cont }
                    registerCancel {
                        let p: CheckedContinuation<ActionOutcome, Never>? = lock.withLock {
                            let c = release; release = nil; return c
                        }
                        p?.resume(returning: ActionOutcome(kind: .cancelled, output: "", errorOutput: ""))
                    }
                }
            }
        )

        scheduler.start()
        await waitUntil { lock.withLock { release != nil } }

        // User cancels the scheduled run -> must NOT restart immediately; result/alerts remain untouched.
        clock.advance(by: 10)
        scheduler.cancelRun(routineID: r.id)
        await waitUntil { !scheduler.isRunning(r.id) }
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(lock.withLock { launchCount }, 1, "Cancelled scheduled run must not immediately restart")
        let st = stateStore.loadState(for: r.directory!)
        XCTAssertEqual(st.lastProcessedScheduledAt, makeDate(2026, 12, 29, 9, 0))
        XCTAssertNil(st.lastStatus)
        XCTAssertNil(st.unseenFailure)
        XCTAssertNil(st.unseenSuccess)
        XCTAssertNil(stateStore.loadOutput(for: r.directory!))
        XCTAssertEqual(timers.activeTimer?.fireAt, makeDate(2026, 12, 30, 9, 0))
        scheduler.stop()
    }

    func testACancelledIntervalRestartsFromCancelTimeAndStopDoesNotMarkProcessed() async throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let rInt = try addRoutine(store, name: "every30", schedule: .interval(minutes: 30))
        let stateStore = RoutineStateStore()
        stateStore.saveState(RoutineState(enabledAt: makeDate(2026, 12, 29, 8, 30)), for: rInt.directory!)

        let clock = FakeClock(now: makeDate(2026, 12, 29, 9, 0))
        let timers = FakeTimerDriver()
        let lock = NSLock()
        var release: CheckedContinuation<ActionOutcome, Never>?

        let scheduler = RoutineScheduler(
            store: store,
            stateStore: stateStore,
            missedPolicy: .runOnce,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { timers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { _, _, registerCancel in
                await withCheckedContinuation { cont in
                    lock.withLock { release = cont }
                    registerCancel {
                        let p: CheckedContinuation<ActionOutcome, Never>? = lock.withLock {
                            let c = release; release = nil; return c
                        }
                        p?.resume(returning: ActionOutcome(kind: .cancelled, output: "", errorOutput: ""))
                    }
                }
            }
        )

        scheduler.start()
        await waitUntil { lock.withLock { release != nil } }

        // User cancels at 09:02 -> next interval run must be 09:32 (30 min after cancel time).
        clock.now = makeDate(2026, 12, 29, 9, 2)
        scheduler.cancelRun(routineID: rInt.id)
        // The next timer is set just after the run stops being listed.
        await waitUntil { !scheduler.isRunning(rInt.id) && timers.activeTimer != nil }
        XCTAssertEqual(timers.activeTimer?.fireAt, makeDate(2026, 12, 29, 9, 32))
        XCTAssertEqual(stateStore.loadState(for: rInt.directory!).lastProcessedScheduledAt, makeDate(2026, 12, 29, 9, 2))

        // At 09:32 it starts again, then app shuts down via stop() -> must NOT mark 09:32 processed.
        clock.now = makeDate(2026, 12, 29, 9, 32)
        timers.fire()
        await waitUntil { lock.withLock { release != nil } }
        clock.now = makeDate(2026, 12, 29, 9, 33)
        scheduler.stop()
        XCTAssertEqual(stateStore.loadState(for: rInt.directory!).lastProcessedScheduledAt, makeDate(2026, 12, 29, 9, 2))
    }

    func testBScheduleChangeStartsFromChangeTimeWithoutFalseMissedRun() async throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let r = try addRoutine(store, name: "morning", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let stateStore = RoutineStateStore()
        stateStore.saveState(RoutineState(enabledAt: makeDate(2026, 12, 29, 8, 0)), for: r.directory!)

        let clock = FakeClock(now: makeDate(2026, 12, 29, 9, 0))
        let timers = FakeTimerDriver()
        let lock = NSLock()
        var runCount = 0

        let scheduler = RoutineScheduler(
            store: store,
            stateStore: stateStore,
            missedPolicy: .runOnce,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { timers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { _, _, _ in
                lock.withLock { runCount += 1 }
                return ActionOutcome(kind: .success, output: "ok", errorOutput: "")
            }
        )

        // Runs at 09:00.
        scheduler.start()
        await waitUntil { lock.withLock { runCount == 1 } && !scheduler.isRunning(r.id) }

        // At 15:00, schedule changes from daily 09:00 to daily 10:00.
        clock.now = makeDate(2026, 12, 29, 15, 0)
        var updated = r.manifest
        updated.schedule = .daily(time: ClockTime(hour: 10, minute: 0)!)
        try store.update(r, with: updated)
        scheduler.recalculate()
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(lock.withLock { runCount }, 1, "Changing schedule to 10:00 at 15:00 must not run today's 10:00 as missed")
        XCTAssertEqual(timers.activeTimer?.fireAt, makeDate(2026, 12, 30, 10, 0))
        scheduler.stop()

        // Also works when the file was edited while Jumper was closed (fresh store + fresh scheduler).
        var offline = r.manifest
        offline.schedule = .daily(time: ClockTime(hour: 11, minute: 0)!)
        try store.update(r, with: offline)
        clock.now = makeDate(2026, 12, 29, 16, 0)
        let freshStore = RoutineStateStore()
        let freshTimers = FakeTimerDriver()
        let freshScheduler = RoutineScheduler(
            store: store,
            stateStore: freshStore,
            missedPolicy: .runOnce,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { freshTimers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { _, _, _ in
                lock.withLock { runCount += 1 }
                return ActionOutcome(kind: .success, output: "", errorOutput: "")
            }
        )
        freshScheduler.start()
        XCTAssertEqual(lock.withLock { runCount }, 1)
        XCTAssertEqual(freshTimers.activeTimer?.fireAt, makeDate(2026, 12, 30, 11, 0))
        freshScheduler.stop()
    }

    func testCLateFiringTimerApplies15SecondWakeDelay() throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let r = try addRoutine(store, name: "wake-race", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let stateStore = RoutineStateStore()
        stateStore.saveState(RoutineState(enabledAt: makeDate(2026, 12, 29, 8, 0)), for: r.directory!)

        let clock = FakeClock(now: makeDate(2026, 12, 29, 8, 0))
        let timers = FakeTimerDriver()
        let lock = NSLock()
        var ran = 0

        let scheduler = RoutineScheduler(
            store: store,
            stateStore: stateStore,
            missedPolicy: .runOnce,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { timers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { _, _, _ in
                lock.withLock { ran += 1 }
                return ActionOutcome(kind: .success, output: "", errorOutput: "")
            }
        )

        scheduler.start()
        XCTAssertEqual(timers.activeTimer?.fireAt, makeDate(2026, 12, 29, 9, 0))

        // Timer fires 2 hours late (before didWakeNotification arrived!).
        clock.now = makeDate(2026, 12, 29, 11, 0)
        timers.fire()

        XCTAssertEqual(lock.withLock { ran }, 0, "Timer firing > 1 min late must defer 15s like wake")
        XCTAssertEqual(timers.activeTimer?.fireAt, makeDate(2026, 12, 29, 11, 0, 15))
        scheduler.stop()
    }

    func testDDeletedRoutineFolderDuringRunIsNotRecreated() async throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let r = try addRoutine(store, name: "vanish", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let dir = r.directory!
        let stateStore = RoutineStateStore()
        stateStore.saveState(RoutineState(enabledAt: makeDate(2026, 12, 29, 8, 0)), for: dir)

        let clock = FakeClock(now: makeDate(2026, 12, 29, 9, 0))
        let timers = FakeTimerDriver()
        let lock = NSLock()
        var release: CheckedContinuation<ActionOutcome, Never>?

        let scheduler = RoutineScheduler(
            store: store,
            stateStore: stateStore,
            missedPolicy: .runOnce,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { timers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { _, _, _ in
                await withCheckedContinuation { cont in
                    lock.withLock { release = cont }
                }
            }
        )

        scheduler.start()
        await waitUntil { lock.withLock { release != nil } }

        // Delete the routine folder while it is running.
        try FileManager.default.removeItem(at: dir)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path))

        let cont: CheckedContinuation<ActionOutcome, Never>? = lock.withLock {
            let c = release; release = nil; return c
        }
        cont?.resume(returning: ActionOutcome(kind: .success, output: "ghost", errorOutput: ""))
        await waitUntil { !scheduler.isRunning(r.id) }

        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path), "Deleted routine folder must not be recreated")
        scheduler.stop()
    }

    func testFRecalculateWith20UnchangedRoutinesDoesNotReadStateFiles() throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let stateStore = RoutineStateStore()
        let now = makeDate(2026, 12, 29, 8, 0)
        var dirs: [URL] = []
        for i in 0..<20 {
            let r = try addRoutine(store, name: String(format: "r%02d", i),
                                   schedule: .daily(time: ClockTime(hour: 9, minute: i)!))
            stateStore.saveState(RoutineState(enabledAt: now), for: r.directory!)
            dirs.append(r.directory!)
        }

        let clock = FakeClock(now: now)
        let timers = FakeTimerDriver()
        let scheduler = RoutineScheduler(
            store: store,
            stateStore: stateStore,
            missedPolicy: .runOnce,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { timers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { _, _, _ in ActionOutcome(kind: .success, output: "", errorOutput: "") }
        )

        scheduler.start()
        let readsAfterStart = stateStore.diskReadCount

        // Recalculating with 20 unchanged routines performs 0 additional disk reads.
        let probeURL = RoutineStateStore.stateURL(in: dirs[0])
        try "{not-json".write(to: probeURL, atomically: true, encoding: .utf8)
        scheduler.recalculate()
        XCTAssertEqual(stateStore.diskReadCount, readsAfterStart, "recalculate() must not re-read unchanged state files")

        let jumperDir = dirs[0].appendingPathComponent(".jumper", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(atPath: jumperDir.path)
        XCTAssertFalse(
            files.contains { $0.hasPrefix("state.json.broken-") },
            "recalculate() must use cached state instead of re-reading state.json from disk"
        )
        scheduler.stop()
    }

    // MARK: - Review items G, I, J, K

    func testGUpdateConfigSwitchesMissedPolicyAndRecalculates() throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let r = try addRoutine(store, name: "daily", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let stateStore = RoutineStateStore()
        stateStore.saveState(
            RoutineState(
                enabledAt: makeDate(2026, 12, 28, 8, 0),
                lastProcessedScheduledAt: makeDate(2026, 12, 28, 9, 0)
            ),
            for: r.directory!
        )

        let clock = FakeClock(now: makeDate(2026, 12, 29, 10, 0))
        let timers = FakeTimerDriver()
        let scheduler = RoutineScheduler(
            store: store,
            stateStore: stateStore,
            missedPolicy: .runOnce,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { timers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { _, _, _ in ActionOutcome(kind: .success, output: "", errorOutput: "") }
        )

        scheduler.start()
        // Under .runOnce, waiting 15s for missed run.
        XCTAssertEqual(timers.activeTimer?.fireAt, makeDate(2026, 12, 29, 10, 0, 15))

        // Switching config to .skip immediately recalculates to tomorrow 09:00.
        scheduler.updateConfig(missedPolicy: .skip, pythonPath: "")
        XCTAssertEqual(timers.activeTimer?.fireAt, makeDate(2026, 12, 30, 9, 0))
        scheduler.stop()
    }

    func testIFutureTimestampsClampAndActuallyExecuteAtScheduledTime() async throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let rCal = try addRoutine(store, name: "cal", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let rInt = try addRoutine(store, name: "int", schedule: .interval(minutes: 60))
        let stateStore = RoutineStateStore()
        // Stored timestamps are 4 days in the future (system clock moved back to Dec 25 08:00).
        let futureOutput = RoutineOutput(
            stdout: "old", stderr: "", error: nil,
            startedAt: makeDate(2026, 12, 29, 8, 59), finishedAt: makeDate(2026, 12, 29, 9, 0), succeeded: true
        )
        stateStore.saveOutput(futureOutput, for: rCal.directory!)
        stateStore.saveState(
            RoutineState(
                enabledAt: makeDate(2026, 12, 29, 8, 0),
                lastSchedule: rCal.manifest.schedule,
                lastProcessedScheduledAt: makeDate(2026, 12, 29, 9, 0)
            ),
            for: rCal.directory!
        )
        stateStore.saveState(
            RoutineState(
                enabledAt: makeDate(2026, 12, 29, 8, 0),
                lastSchedule: rInt.manifest.schedule,
                lastFinishedAt: makeDate(2026, 12, 29, 9, 0)
            ),
            for: rInt.directory!
        )

        let clock = FakeClock(now: makeDate(2026, 12, 25, 8, 0))
        let timers = FakeTimerDriver()
        let lock = NSLock()
        var ran: [String] = []
        let scheduler = RoutineScheduler(
            store: store,
            stateStore: stateStore,
            missedPolicy: .runOnce,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { timers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { routine, _, _ in
                lock.withLock { ran.append(routine.name) }
                return ActionOutcome(kind: .success, output: "ran", errorOutput: "")
            }
        )

        scheduler.start()
        XCTAssertEqual(scheduler.nextRun(for: rCal), makeDate(2026, 12, 25, 9, 0))
        XCTAssertEqual(scheduler.nextRun(for: rInt), makeDate(2026, 12, 25, 9, 0))
        XCTAssertEqual(timers.activeTimer?.fireAt, makeDate(2026, 12, 25, 9, 0))
        // output.json's display timestamps are preserved untouched before the next run.
        XCTAssertEqual(stateStore.loadOutput(for: rCal.directory!)?.finishedAt, makeDate(2026, 12, 29, 9, 0))

        // Advance to Dec 25 09:00 and fire timer: BOTH daily and interval routines must actually run!
        clock.now = makeDate(2026, 12, 25, 9, 0)
        timers.fire()
        await waitUntil {
            lock.withLock { ran.count == 2 } && !scheduler.isRunning(rCal.id) && !scheduler.isRunning(rInt.id)
        }
        XCTAssertEqual(Set(lock.withLock { ran }), ["cal", "int"])
        scheduler.stop()
    }

    func testQueuedRoutineIsRemovedWhenScheduleChanges() async throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let rA = try addRoutine(store, name: "a-first", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let rB = try addRoutine(store, name: "b-changed", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let stateStore = RoutineStateStore()
        for r in [rA, rB] {
            stateStore.saveState(RoutineState(enabledAt: makeDate(2026, 12, 29, 8, 0), lastSchedule: r.manifest.schedule), for: r.directory!)
        }

        let clock = FakeClock(now: makeDate(2026, 12, 29, 9, 0))
        let timers = FakeTimerDriver()
        let lock = NSLock()
        var ran: [String] = []
        var releaseA: CheckedContinuation<ActionOutcome, Never>?

        let scheduler = RoutineScheduler(
            store: store,
            stateStore: stateStore,
            missedPolicy: .runOnce,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { timers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { routine, _, _ in
                lock.withLock { ran.append(routine.name) }
                if routine.id == rA.id {
                    return await withCheckedContinuation { cont in lock.withLock { releaseA = cont } }
                }
                return ActionOutcome(kind: .success, output: "", errorOutput: "")
            }
        )

        scheduler.start()
        await waitUntil { lock.withLock { releaseA != nil } }

        // While a-first runs and b-changed waits in the queue, change b-changed's schedule to 10:00.
        var m = rB.manifest
        m.schedule = .daily(time: ClockTime(hour: 10, minute: 0)!)
        try store.update(rB, with: m)
        scheduler.recalculate()

        let cont: CheckedContinuation<ActionOutcome, Never>? = lock.withLock {
            let c = releaseA; releaseA = nil; return c
        }
        cont?.resume(returning: ActionOutcome(kind: .success, output: "", errorOutput: ""))
        await waitUntil { !scheduler.isRunning(rA.id) && timers.activeTimer != nil }

        XCTAssertEqual(lock.withLock { ran }, ["a-first"], "Queued routine whose schedule changed must be removed from the queue")
        XCTAssertEqual(timers.activeTimer?.fireAt, makeDate(2026, 12, 29, 10, 0))
        scheduler.stop()
    }

    func testJStopWaitsForRunningProcessGroupToExitAndReturnsImmediatelyWhenIdle() async throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let pidFile = tmp.url.appendingPathComponent("child.pid").path
        let r = try store.add(
            ActionManifest(
                name: "sleeper",
                runner: .bash,
                entry: "main.sh",
                schedule: .daily(time: ClockTime(hour: 9, minute: 0)!)
            ),
            kind: .routine,
            script: "sleep 30 & echo $! > '\(pidFile)'; wait"
        )
        let stateStore = RoutineStateStore()
        stateStore.saveState(RoutineState(enabledAt: makeDate(2026, 12, 29, 8, 0)), for: r.directory!)

        // Idle stop returns immediately without waiting.
        let idleScheduler = RoutineScheduler(store: store, stateStore: stateStore)
        let idleStart = Date()
        idleScheduler.stop()
        XCTAssertLessThan(Date().timeIntervalSince(idleStart), 0.1)

        // Running stop waits for the child process group to exit.
        let scheduler = RoutineScheduler(store: store, stateStore: stateStore)
        let runTask = Task { await scheduler.runNow(r) }
        await waitUntil { FileManager.default.fileExists(atPath: pidFile) }
        let pidText = try String(contentsOfFile: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        let pid = try XCTUnwrap(Int32(pidText))

        scheduler.stop(waitUpTo: 2.0)
        _ = await runTask.value
        XCTAssertEqual(kill(pid, 0), -1, "Child process group should already be gone when stop() returns")
    }

    func testKNextRunMatchesSchedulerCalculationForCalendarIntervalAndPaused() throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let rCal = try addRoutine(store, name: "cal", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let rInt = try addRoutine(store, name: "int", schedule: .interval(minutes: 90))
        let rPaused = try addRoutine(store, name: "paused", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!), enabled: false)
        let rNone = try addRoutine(store, name: "none", schedule: nil)

        let stateStore = RoutineStateStore()
        let now = makeDate(2026, 12, 29, 8, 0)
        stateStore.saveState(RoutineState(enabledAt: now), for: rCal.directory!)
        stateStore.saveState(RoutineState(enabledAt: now), for: rInt.directory!)

        let clock = FakeClock(now: now)
        let scheduler = RoutineScheduler(
            store: store,
            stateStore: stateStore,
            missedPolicy: .runOnce,
            now: { clock.now },
            calendar: { clock.calendar }
        )

        XCTAssertEqual(scheduler.nextRun(for: rCal), makeDate(2026, 12, 29, 9, 0))
        XCTAssertEqual(scheduler.nextRun(for: rInt), makeDate(2026, 12, 29, 9, 30))
        XCTAssertNil(scheduler.nextRun(for: rPaused))
        XCTAssertNil(scheduler.nextRun(for: rNone))

        // After interval finishes at 08:20, nextRun shifts to 09:50.
        clock.now = makeDate(2026, 12, 29, 8, 20)
        stateStore.updateState(for: rInt.directory!) { $0.lastFinishedAt = makeDate(2026, 12, 29, 8, 20) }
        XCTAssertEqual(scheduler.nextRun(for: rInt), makeDate(2026, 12, 29, 9, 50))
    }

    func testCJoinIfRunningReturnsNilWhenIdleAndPreservesActualStartTimeWhenRunning() async throws {
        let tmp = TempDir()
        let store = ActionStore(configDirectory: tmp.url)
        let r = try addRoutine(store, name: "long", schedule: .daily(time: ClockTime(hour: 9, minute: 0)!))
        let stateStore = RoutineStateStore()
        stateStore.saveState(RoutineState(enabledAt: makeDate(2026, 12, 29, 8, 0)), for: r.directory!)

        let clock = FakeClock(now: makeDate(2026, 12, 29, 8, 0))
        let timers = FakeTimerDriver()
        let lock = NSLock()
        var launchCount = 0
        var release: CheckedContinuation<ActionOutcome, Never>?

        let scheduler = RoutineScheduler(
            store: store,
            stateStore: stateStore,
            missedPolicy: .runOnce,
            now: { clock.now },
            calendar: { clock.calendar },
            timerFactory: { timers.makeToken(fireAt: $0, leeway: $1, handler: $2) },
            executor: { _, _, _ in
                lock.withLock { launchCount += 1 }
                return await withCheckedContinuation { cont in lock.withLock { release = cont } }
            }
        )

        scheduler.start()
        // When idle, nothing is listed and asking never launches a run.
        XCTAssertTrue(scheduler.runningRoutines.isEmpty)
        XCTAssertEqual(lock.withLock { launchCount }, 0)

        // Start running at 09:00:00.
        let startedAt = makeDate(2026, 12, 29, 9, 0, 0)
        clock.now = startedAt
        timers.fire()
        await waitUntil { lock.withLock { release != nil } }

        // 42 seconds later the list still reports the real 09:00:00 start time.
        clock.advance(by: 42)
        XCTAssertEqual(scheduler.runningRoutines.map(\.id), [r.id])
        XCTAssertEqual(scheduler.runningRoutines.first?.startedAt, startedAt)

        // A direct run of the same routine joins it instead of starting a second one.
        let direct = Task { await scheduler.runNow(r) }
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(lock.withLock { launchCount }, 1)

        let cont: CheckedContinuation<ActionOutcome, Never>? = lock.withLock {
            let c = release; release = nil; return c
        }
        cont?.resume(returning: ActionOutcome(kind: .success, output: "done", errorOutput: ""))
        await waitUntil { !scheduler.isRunning(r.id) }

        let outcome = await direct.value
        XCTAssertEqual(outcome.output, "done")
        XCTAssertEqual(lock.withLock { launchCount }, 1)
        XCTAssertTrue(scheduler.runningRoutines.isEmpty)
        scheduler.stop()
    }

    // MARK: - ProcessRunner background mode & sleep-excluding uptime clock

    func testProcessRunnerUsesInjectedUptimeClockForTimeout() {
        let lock = NSLock()
        var fakeUptime: TimeInterval = 100.0
        var reads = 0
        let runner = ProcessRunner(uptime: {
            lock.withLock {
                reads += 1
                // Jump fake uptime past the 1s timeout after a couple polls without sleeping!
                if reads >= 3 { fakeUptime = 200.0 }
                return fakeUptime
            }
        })
        let result = runner.runSync(ProcessRunner.Request(
            executable: "/bin/bash",
            arguments: ["-c", "sleep 30"],
            timeout: 1,
            background: true
        ))
        XCTAssertEqual(result.ending, .timedOut)
    }

    func testProcessRunnerBackgroundModeRunsAndReturnsOutput() async {
        let runner = ProcessRunner()
        let result = await runner.run(ProcessRunner.Request(
            executable: "/bin/bash",
            arguments: ["-c", "echo bg-ok"],
            timeout: 5,
            background: true
        ))
        XCTAssertEqual(result.ending, .exited(0))
        XCTAssertEqual(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines), "bg-ok")
    }
}

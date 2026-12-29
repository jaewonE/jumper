import Foundation

/// Handle for a scheduled one-shot wall-clock timer.
protocol RoutineTimerToken: AnyObject {
    func cancel()
}

/// Schedules a one-shot timer for the wall-clock instant `fireAt` with `leeway` seconds.
typealias RoutineTimerFactory = (_ fireAt: Date, _ leeway: TimeInterval, _ handler: @escaping () -> Void) -> RoutineTimerToken

/// Executes one routine script. `registerCancel` receives a closure that cancels the in-flight process.
typealias RoutineExecutor = (
    _ routine: Action,
    _ background: Bool,
    _ registerCancel: @escaping (@escaping () -> Void) -> Void
) async -> ActionOutcome

/// Wall-clock one-shot timer backed by a `DispatchSourceTimer`.
private final class WallClockTimerToken: RoutineTimerToken {
    private let lock = NSLock()
    private var source: DispatchSourceTimer?

    init(fireAt: Date, leeway: TimeInterval, queue: DispatchQueue, handler: @escaping () -> Void) {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        let interval = fireAt.timeIntervalSince1970
        let whole = floor(interval)
        let secs = Int(whole)
        let nsecs = max(0, min(999_999_999, Int((interval - whole) * 1_000_000_000)))
        let wall = DispatchWallTime(timespec: timespec(tv_sec: secs, tv_nsec: nsecs))
        timer.schedule(wallDeadline: wall, repeating: .never, leeway: .milliseconds(Int(leeway * 1000)))
        timer.setEventHandler { [weak self] in
            self?.cancel()
            handler()
        }
        source = timer
        timer.resume()
    }

    func cancel() {
        lock.lock()
        let s = source
        source = nil
        lock.unlock()
        s?.cancel()
    }

    deinit { cancel() }
}

/// Schedules and runs routines in the background with a single wall-clock timer
/// for the earliest next due routine, serializing scheduled executions one at a time.
final class RoutineScheduler {
    static let missedThreshold: TimeInterval = 5 * 60
    static let startupWakeDelay: TimeInterval = 15
    static let lateTimerWakeThreshold: TimeInterval = 60
    static let timerLeeway: TimeInterval = 5

    private struct QueuedRun: Equatable {
        let routineID: String
        let scheduledFor: Date
    }

    private final class ActiveRun {
        let routineID: String
        let isScheduled: Bool
        let schedule: RoutineSchedule?
        let startedAt: Date
        var cancelAction: (() -> Void)?
        var cancelRequested = false
        var stoppedByShutdown = false
        var finishedOutcome: ActionOutcome?
        var waiters: [CheckedContinuation<ActionOutcome, Never>] = []

        init(routineID: String, isScheduled: Bool, schedule: RoutineSchedule?, startedAt: Date) {
            self.routineID = routineID
            self.isScheduled = isScheduled
            self.schedule = schedule
            self.startedAt = startedAt
        }
    }

    /// Handle for joining an already-running routine without ever starting a new one.
    struct ActiveRunJoin {
        let startedAt: Date
        let wait: () async -> ActionOutcome
    }

    private enum ScheduleDecision {
        case future(Date)
        case dueNow(scheduledFor: Date)
        case missedRunOnce(scheduledFor: Date)
        case missedSkip(processedAt: Date, nextFire: Date?)
    }

    private let store: ActionStore
    let stateStore: RoutineStateStore
    /// Invoked whenever a routine run starts or finishes, so UI can refresh.
    var onRunStateChange: (() -> Void)?
    private let now: () -> Date
    private let calendar: () -> Calendar
    private let timerFactory: RoutineTimerFactory
    private let customExecutor: RoutineExecutor?

    private let lock = NSRecursiveLock()
    private let activeGroup = DispatchGroup()
    private var _missedPolicy: MissedRoutinePolicy
    private var _pythonPath: String
    private var isStarted = false
    private var missedGraceUntil: Date?
    private var timerToken: RoutineTimerToken?
    private var _nextScheduledFireDate: Date?
    private var queue: [QueuedRun] = []
    private var activeScheduledID: String?
    private var activeRuns: [String: ActiveRun] = [:]

    private static let timerQueue = DispatchQueue(label: "jumper.routine.timer", qos: .utility)

    var nextScheduledFireDate: Date? {
        lock.lock(); defer { lock.unlock() }
        return _nextScheduledFireDate
    }

    func isRunning(_ routineID: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return activeRuns[routineID] != nil
    }

    init(
        store: ActionStore,
        stateStore: RoutineStateStore = RoutineStateStore(),
        missedPolicy: MissedRoutinePolicy = .runOnce,
        pythonPath: String = "",
        now: @escaping () -> Date = { Date() },
        calendar: @escaping () -> Calendar = { RoutineSchedule.gregorianCalendar() },
        timerFactory: RoutineTimerFactory? = nil,
        executor: RoutineExecutor? = nil
    ) {
        self.store = store
        self.stateStore = stateStore
        self._missedPolicy = missedPolicy
        self._pythonPath = pythonPath
        self.now = now
        self.calendar = calendar
        self.timerFactory = timerFactory ?? { fireAt, leeway, handler in
            WallClockTimerToken(fireAt: fireAt, leeway: leeway, queue: Self.timerQueue, handler: handler)
        }
        self.customExecutor = executor
    }

    deinit {
        timerToken?.cancel()
    }

    /// Updates config values owned by the scheduler from the main actor without
    /// reading main-actor state on background queues.
    func updateConfig(missedPolicy: MissedRoutinePolicy, pythonPath: String) {
        lock.lock()
        let policyChanged = _missedPolicy != missedPolicy
        _missedPolicy = missedPolicy
        _pythonPath = pythonPath
        let started = isStarted
        lock.unlock()
        if policyChanged && started {
            recalculate()
        }
    }

    /// Starts scheduling. Any missed runs under `.runOnce` wait 15 seconds after start.
    func start() {
        lock.lock()
        isStarted = true
        missedGraceUntil = now().addingTimeInterval(Self.startupWakeDelay)
        lock.unlock()
        recalculate()
    }

    /// Stops scheduling, cancels the pending timer and any in-flight runs.
    /// Waits up to `timeout` seconds for running process groups to exit; returns
    /// immediately when nothing is running.
    func stop(waitUpTo timeout: TimeInterval = 2.0) {
        lock.lock()
        isStarted = false
        timerToken?.cancel()
        timerToken = nil
        _nextScheduledFireDate = nil
        queue.removeAll()
        let hadActive = !activeRuns.isEmpty
        let toCancel = activeRuns.values.compactMap { run -> (() -> Void)? in
            run.stoppedByShutdown = true
            run.cancelRequested = true
            return run.cancelAction
        }
        lock.unlock()
        for cancel in toCancel { cancel() }
        if hadActive, timeout > 0 {
            _ = activeGroup.wait(timeout: .now() + timeout)
        }
    }

    /// Called when macOS wakes from sleep: missed runs under `.runOnce` wait 15 seconds.
    func handleSystemWake() {
        lock.lock()
        guard isStarted else { lock.unlock(); return }
        missedGraceUntil = now().addingTimeInterval(Self.startupWakeDelay)
        lock.unlock()
        recalculate()
    }

    /// Read-only next scheduled run time for `routine`, using the exact same
    /// calculation as the scheduler. Returns nil if paused or unscheduled.
    func nextRun(for routine: Action) -> Date? {
        lock.lock()
        let currentTime = now()
        let cal = RoutineSchedule.gregorianCalendar(from: calendar())
        let policy = _missedPolicy
        let grace = missedGraceUntil
        lock.unlock()

        guard routine.isScheduled, let schedule = routine.manifest.schedule else { return nil }
        let state = routine.directory.map { stateStore.loadState(for: $0, now: currentTime) } ?? RoutineState()
        guard let decision = evaluate(
            schedule: schedule,
            state: state,
            currentTime: currentTime,
            calendar: cal,
            policy: policy
        ) else { return nil }

        switch decision {
        case .future(let date):
            return date
        case .dueNow(let scheduledFor):
            return scheduledFor
        case .missedRunOnce(let scheduledFor):
            if let grace, currentTime < grace { return grace }
            return scheduledFor
        case .missedSkip(_, let nextFire):
            return nextFire
        }
    }

    /// Re-evaluates all scheduled routines, enqueues due ones, and arms at most one timer.
    func recalculate() {
        lock.lock()
        guard isStarted else { lock.unlock(); return }

        let currentTime = now()
        let cal = RoutineSchedule.gregorianCalendar(from: calendar())
        let policy = _missedPolicy

        if let grace = missedGraceUntil, currentTime >= grace {
            missedGraceUntil = nil
        }

        let routines = store.routines
        let activeIDs = Set(routines.map(\.id))
        queue.removeAll { !activeIDs.contains($0.routineID) }
        stateStore.pruneCache(keeping: routines.compactMap(\.directory))

        var earliestNext: Date?
        func considerTimer(_ date: Date) {
            if let existing = earliestNext {
                if date < existing { earliestNext = date }
            } else {
                earliestNext = date
            }
        }

        for routine in routines {
            guard let dir = routine.directory else { continue }

            guard routine.isScheduled, let schedule = routine.manifest.schedule else {
                queue.removeAll { $0.routineID == routine.id }
                // Clear enabledAt when paused so re-enabling later does not treat the pause as missed.
                stateStore.updateState(for: dir, now: currentTime) { state in
                    if state.enabledAt != nil { state.enabledAt = nil }
                }
                continue
            }

            var scheduleChanged = false
            let state = stateStore.updateState(for: dir, now: currentTime) { state in
                if state.lastSchedule != nil && state.lastSchedule != schedule {
                    // Schedule changed (Settings, manual edit, or while app was closed): restart from now.
                    scheduleChanged = true
                    state.enabledAt = currentTime
                    state.lastProcessedScheduledAt = currentTime
                    state.lastSchedule = schedule
                } else {
                    if state.enabledAt == nil { state.enabledAt = currentTime }
                    if state.lastSchedule == nil { state.lastSchedule = schedule }
                }
                // Persist clamped future baseline timestamps once so the timer actually fires when due.
                if let t = state.enabledAt, t > currentTime { state.enabledAt = currentTime }
                if let t = state.lastProcessedScheduledAt, t > currentTime { state.lastProcessedScheduledAt = currentTime }
                if let t = state.lastFinishedAt, t > currentTime { state.lastFinishedAt = currentTime }
            }

            if scheduleChanged {
                queue.removeAll { $0.routineID == routine.id }
            }

            // Already running or already queued: never enqueue the same routine twice.
            if activeRuns[routine.id] != nil || queue.contains(where: { $0.routineID == routine.id }) {
                continue
            }

            guard let decision = evaluate(
                schedule: schedule,
                state: state,
                currentTime: currentTime,
                calendar: cal,
                policy: policy
            ) else { continue }

            switch decision {
            case .future(let date):
                considerTimer(date)
            case .dueNow(let scheduledFor):
                queue.append(QueuedRun(routineID: routine.id, scheduledFor: scheduledFor))
            case .missedRunOnce(let scheduledFor):
                if let grace = missedGraceUntil, currentTime < grace {
                    considerTimer(grace)
                } else {
                    queue.append(QueuedRun(routineID: routine.id, scheduledFor: scheduledFor))
                }
            case .missedSkip(let processedAt, let nextFire):
                stateStore.updateState(for: dir, now: currentTime) { s in
                    s.lastProcessedScheduledAt = processedAt
                }
                if let nextFire { considerTimer(nextFire) }
            }
        }

        queue.sort { a, b in
            if a.scheduledFor != b.scheduledFor { return a.scheduledFor < b.scheduledFor }
            return a.routineID < b.routineID
        }

        timerToken?.cancel()
        timerToken = nil
        _nextScheduledFireDate = earliestNext
        if let fireAt = earliestNext {
            timerToken = timerFactory(fireAt, Self.timerLeeway) { [weak self] in
                self?.handleTimerFired(expectedFireAt: fireAt)
            }
        }

        let nextLaunch = dequeueNextLocked()
        lock.unlock()

        if let nextLaunch {
            launch(routine: nextLaunch.routine, activeRun: nextLaunch.activeRun, scheduledFor: nextLaunch.scheduledFor)
        }
    }

    /// Atomically checks whether `routineID` is currently running. If so, returns
    /// its actual start time and a waiter for its outcome; otherwise returns nil
    /// without launching a new execution.
    func joinIfRunning(_ routineID: String) -> ActiveRunJoin? {
        lock.lock()
        guard let existing = activeRuns[routineID] else {
            lock.unlock()
            return nil
        }
        let started = existing.startedAt
        lock.unlock()
        return ActiveRunJoin(startedAt: started) { [weak self] in
            await withCheckedContinuation { cont in
                guard let self else {
                    cont.resume(returning: existing.finishedOutcome ?? ActionOutcome(kind: .cancelled, output: "", errorOutput: ""))
                    return
                }
                self.lock.lock()
                if let done = existing.finishedOutcome {
                    self.lock.unlock()
                    cont.resume(returning: done)
                    return
                }
                existing.waiters.append(cont)
                self.lock.unlock()
            }
        }
    }

    /// Runs a routine immediately, bypassing the scheduled queue.
    /// If the same routine is already running, joins and awaits that run's outcome.
    func runNow(_ routine: Action) async -> ActionOutcome {
        await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<ActionOutcome, Never>) in
                if Task.isCancelled {
                    cont.resume(returning: ActionOutcome(kind: .cancelled, output: "", errorOutput: ""))
                    return
                }
                lock.lock()
                if let existing = activeRuns[routine.id] {
                    if let done = existing.finishedOutcome {
                        lock.unlock()
                        cont.resume(returning: done)
                        return
                    }
                    existing.waiters.append(cont)
                    lock.unlock()
                    return
                }
                let run = ActiveRun(routineID: routine.id, isScheduled: false, schedule: routine.manifest.schedule, startedAt: now())
                run.waiters.append(cont)
                activeRuns[routine.id] = run
                activeGroup.enter()
                lock.unlock()

                launch(routine: routine, activeRun: run, scheduledFor: nil)
            }
        } onCancel: {
            self.cancelRun(routineID: routine.id)
        }
    }

    /// Cancels an active run for `routineID`, if any.
    func cancelRun(routineID: String) {
        lock.lock()
        let action: (() -> Void)?
        if let run = activeRuns[routineID] {
            run.cancelRequested = true
            action = run.cancelAction
        } else {
            action = nil
        }
        lock.unlock()
        action?()
    }

    // MARK: - Schedule evaluation

    private func evaluate(
        schedule: RoutineSchedule,
        state: RoutineState,
        currentTime: Date,
        calendar: Calendar,
        policy: MissedRoutinePolicy
    ) -> ScheduleDecision? {
        if state.lastSchedule != nil && state.lastSchedule != schedule {
            guard let next = schedule.next(after: currentTime, calendar: calendar) else { return nil }
            return .future(next)
        }

        switch schedule {
        case .interval:
            let rawBase = [state.lastFinishedAt, state.enabledAt, state.lastProcessedScheduledAt]
                .compactMap { $0 }.max() ?? currentTime
            let base = min(rawBase, currentTime)
            guard let due = schedule.next(after: base, calendar: calendar) else { return nil }
            if due > currentTime {
                return .future(due)
            }
            if currentTime.timeIntervalSince(due) <= Self.missedThreshold {
                return .dueNow(scheduledFor: due)
            }
            switch policy {
            case .skip:
                return .missedSkip(
                    processedAt: currentTime,
                    nextFire: schedule.next(after: currentTime, calendar: calendar)
                )
            case .runOnce:
                return .missedRunOnce(scheduledFor: due)
            }

        default:
            let rawBase = [state.enabledAt, state.lastProcessedScheduledAt]
                .compactMap { $0 }.max() ?? currentTime
            let base = min(rawBase, currentTime)
            guard let firstDue = schedule.next(after: base, calendar: calendar) else { return nil }
            if firstDue > currentTime {
                return .future(firstDue)
            }
            let latest = schedule.previousOrEqual(to: currentTime, calendar: calendar) ?? firstDue
            let effectiveDue = max(firstDue, latest)
            if currentTime.timeIntervalSince(effectiveDue) <= Self.missedThreshold {
                return .dueNow(scheduledFor: effectiveDue)
            }
            switch policy {
            case .skip:
                return .missedSkip(
                    processedAt: effectiveDue,
                    nextFire: schedule.next(after: effectiveDue, calendar: calendar)
                )
            case .runOnce:
                return .missedRunOnce(scheduledFor: effectiveDue)
            }
        }
    }

    // MARK: - Timer & execution

    private func handleTimerFired(expectedFireAt: Date) {
        // If the timer fired more than 1 minute past its wall-clock target, macOS
        // likely just woke before didWakeNotification arrived: apply wake grace delay.
        if now().timeIntervalSince(expectedFireAt) > Self.lateTimerWakeThreshold {
            handleSystemWake()
        } else {
            recalculate()
        }
    }

    private func dequeueNextLocked() -> (routine: Action, activeRun: ActiveRun, scheduledFor: Date)? {
        guard isStarted, activeScheduledID == nil else { return nil }
        while !queue.isEmpty {
            let item = queue.removeFirst()
            // Reload manifest right before running; skip if deleted, disabled, or unscheduled.
            store.reload()
            guard let routine = store.routine(id: item.routineID), routine.isScheduled else { continue }
            guard activeRuns[routine.id] == nil else { continue }

            let run = ActiveRun(routineID: routine.id, isScheduled: true, schedule: routine.manifest.schedule, startedAt: now())
            activeScheduledID = routine.id
            activeRuns[routine.id] = run
            activeGroup.enter()
            return (routine, run, item.scheduledFor)
        }
        return nil
    }

    private func registerCancel(_ cancel: @escaping () -> Void, for run: ActiveRun) {
        lock.lock()
        run.cancelAction = cancel
        let alreadyCancelled = run.cancelRequested
        lock.unlock()
        if alreadyCancelled { cancel() }
    }

    private func runExecutor(
        routine: Action,
        background: Bool,
        registerCancel: @escaping (@escaping () -> Void) -> Void
    ) async -> ActionOutcome {
        if let customExecutor {
            return await customExecutor(routine, background, registerCancel)
        }
        let pythonPath: String = lock.withLock { _pythonPath }
        let runner = ActionRunner(pythonPath: pythonPath)
        let process = ProcessRunner()
        registerCancel { process.cancel() }
        return await runner.run(routine, input: nil, background: background, runner: process)
    }

    private func launch(routine: Action, activeRun: ActiveRun, scheduledFor: Date?) {
        onRunStateChange?()
        let isScheduled = activeRun.isScheduled
        let group = activeGroup
        Task.detached(priority: isScheduled ? .utility : .userInitiated) { [weak self] in
            defer { group.leave() }
            guard let self else {
                let cancelled = ActionOutcome(kind: .cancelled, output: "", errorOutput: "")
                activeRun.finishedOutcome = cancelled
                for cont in activeRun.waiters {
                    cont.resume(returning: cancelled)
                }
                activeRun.waiters.removeAll()
                return
            }
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep],
                reason: "Running routine \(routine.name)"
            )
            defer { ProcessInfo.processInfo.endActivity(activity) }

            let startedAt = activeRun.startedAt
            let outcome = await self.runExecutor(routine: routine, background: isScheduled) { [weak self] cancelFn in
                self?.registerCancel(cancelFn, for: activeRun)
            }
            let finishedAt = self.now()
            self.finishRun(
                routine: routine,
                activeRun: activeRun,
                outcome: outcome,
                startedAt: startedAt,
                finishedAt: finishedAt,
                scheduledFor: scheduledFor
            )
        }
    }

    private func finishRun(
        routine: Action,
        activeRun: ActiveRun,
        outcome: ActionOutcome,
        startedAt: Date,
        finishedAt: Date,
        scheduledFor: Date?
    ) {
        lock.lock()
        if let dir = routine.directory {
            if outcome.kind == .cancelled {
                // User-cancelled scheduled run marks this occurrence processed (result & alerts stay untouched).
                // Shutdown cancellations from stop() do not mark it processed.
                if activeRun.isScheduled, !activeRun.stoppedByShutdown,
                   let schedule = activeRun.schedule, let scheduledFor {
                    stateStore.updateState(for: dir, now: finishedAt) { state in
                        state.recordScheduledCancellation(
                            schedule: schedule, scheduledFor: scheduledFor, cancelledAt: finishedAt
                        )
                    }
                }
            } else {
                stateStore.updateState(for: dir, now: finishedAt) { state in
                    state.recordRun(
                        outcome: outcome,
                        startedAt: startedAt,
                        finishedAt: finishedAt,
                        scheduled: activeRun.isScheduled,
                        scheduledFor: scheduledFor
                    )
                }
                if let output = RoutineOutput(outcome: outcome, startedAt: startedAt, finishedAt: finishedAt) {
                    stateStore.saveOutput(output, for: dir, now: finishedAt)
                }
            }
        }
        if activeRuns[routine.id] === activeRun {
            activeRuns.removeValue(forKey: routine.id)
        }
        if activeRun.isScheduled && activeScheduledID == routine.id {
            activeScheduledID = nil
        }
        activeRun.finishedOutcome = outcome
        let waiters = activeRun.waiters
        activeRun.waiters.removeAll()
        lock.unlock()

        for cont in waiters {
            cont.resume(returning: outcome)
        }

        onRunStateChange?()
        recalculate()
    }
}

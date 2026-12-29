import Foundation

/// Persisted execution state for one routine (`<routine>/.jumper/state.json`).
struct RoutineState: Codable, Equatable {
    enum LastStatus: String, Codable, Equatable {
        case success
        case failure
    }

    struct UnseenFailure: Codable, Equatable {
        var at: Date
        /// Last non-empty error line (stderr preferred, falling back to the failure reason).
        var message: String
    }

    struct UnseenSuccess: Codable, Equatable {
        var count: Int
        var lastAt: Date
    }

    /// When scheduling was enabled (or first observed enabled).
    var enabledAt: Date?
    /// Last schedule seen by the scheduler, used to detect edits and reset cadence from now.
    var lastSchedule: RoutineSchedule?
    /// Scheduled fire time of the last scheduled occurrence that was executed or skipped.
    var lastProcessedScheduledAt: Date?
    /// Start and end timestamps of the last completed (non-cancelled) run.
    var lastStartedAt: Date?
    var lastFinishedAt: Date?
    var lastStatus: LastStatus?
    /// Last non-empty error line when `lastStatus == .failure`; cleared on success.
    var lastError: String?
    /// Unacknowledged scheduled failure; persists across later successes until acknowledged.
    var unseenFailure: UnseenFailure?
    /// Scheduled successes not yet presented to the user.
    var unseenSuccess: UnseenSuccess?

    /// Updates state after a run completes.
    /// - Cancelled runs leave state untouched.
    /// - Only scheduled runs record failure/success alerts; direct runs update only the last result.
    /// - A later success does not clear an unacknowledged failure.
    mutating func recordRun(
        outcome: ActionOutcome,
        startedAt: Date,
        finishedAt: Date,
        scheduled: Bool,
        scheduledFor: Date? = nil
    ) {
        switch outcome.kind {
        case .cancelled:
            return
        case .success:
            lastStartedAt = startedAt
            lastFinishedAt = finishedAt
            lastStatus = .success
            lastError = nil
            if scheduled {
                if let scheduledFor { lastProcessedScheduledAt = scheduledFor }
                let previous = unseenSuccess?.count ?? 0
                unseenSuccess = UnseenSuccess(count: previous + 1, lastAt: finishedAt)
            }
        case .failure:
            lastStartedAt = startedAt
            lastFinishedAt = finishedAt
            lastStatus = .failure
            let line = Self.lastErrorLine(from: outcome) ?? ""
            lastError = line
            if scheduled {
                if let scheduledFor { lastProcessedScheduledAt = scheduledFor }
                unseenFailure = UnseenFailure(at: finishedAt, message: line)
            }
        }
    }

    /// Marks a user-cancelled scheduled occurrence as handled without changing
    /// the last result or alerts. Interval schedules restart from `cancelledAt`.
    mutating func recordScheduledCancellation(schedule: RoutineSchedule, scheduledFor: Date, cancelledAt: Date) {
        lastProcessedScheduledAt = schedule.isInterval ? cancelledAt : scheduledFor
    }

    mutating func acknowledgeFailure(upTo shownAt: Date? = nil) {
        guard let failure = unseenFailure else { return }
        if let shownAt, failure.at > shownAt { return }
        unseenFailure = nil
    }

    mutating func clearUnseenSuccess() {
        unseenSuccess = nil
    }

    /// Subtracts successes that were presented to the user up to `shownLastAt`,
    /// preserving any newer successes that finished after the alert snapshot.
    mutating func consumeUnseenSuccess(count shownCount: Int, upTo shownLastAt: Date) {
        guard shownCount > 0, let current = unseenSuccess, current.count > 0 else { return }
        if current.lastAt <= shownLastAt {
            let remaining = current.count - shownCount
            unseenSuccess = remaining > 0 ? UnseenSuccess(count: remaining, lastAt: current.lastAt) : nil
        } else if current.count > shownCount {
            unseenSuccess = UnseenSuccess(count: current.count - shownCount, lastAt: current.lastAt)
        }
    }

    static func lastErrorLine(from outcome: ActionOutcome) -> String? {
        guard case .failure(let message) = outcome.kind else { return nil }
        let lines = outcome.errorOutput
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return lines.last ?? message
    }
}

/// Last run's output (`<routine>/.jumper/output.json`), read only when viewing results.
struct RoutineOutput: Codable, Equatable {
    static let maxBytes = 1 << 20

    var stdout: String
    var stderr: String
    var error: String?
    var startedAt: Date
    var finishedAt: Date
    var succeeded: Bool

    init(stdout: String, stderr: String, error: String?, startedAt: Date, finishedAt: Date, succeeded: Bool) {
        self.stdout = Self.clampUTF8(stdout, maxBytes: Self.maxBytes)
        self.stderr = Self.clampUTF8(stderr, maxBytes: Self.maxBytes)
        self.error = error
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.succeeded = succeeded
    }

    init?(outcome: ActionOutcome, startedAt: Date, finishedAt: Date) {
        switch outcome.kind {
        case .cancelled:
            return nil
        case .success:
            self.init(
                stdout: outcome.output,
                stderr: outcome.errorOutput,
                error: nil,
                startedAt: startedAt,
                finishedAt: finishedAt,
                succeeded: true
            )
        case .failure(let message):
            self.init(
                stdout: outcome.output,
                stderr: outcome.errorOutput,
                error: message,
                startedAt: startedAt,
                finishedAt: finishedAt,
                succeeded: false
            )
        }
    }

    private static func clampUTF8(_ text: String, maxBytes: Int) -> String {
        let data = Data(text.utf8)
        guard data.count > maxBytes else { return text }
        return String(decoding: data.prefix(maxBytes), as: UTF8.self)
    }
}

/// Reads and writes `.jumper/state.json` and `.jumper/output.json` inside a routine folder.
/// States are loaded once into memory and only written back when modified.
final class RoutineStateStore: @unchecked Sendable {
    private let lock = NSLock()
    private let ioQueue = DispatchQueue(label: "jumper.routine-state.io", qos: .utility)
    private var cache: [String: RoutineState] = [:]
    private var _diskReadCount = 0
    private let fractionalISO: ISO8601DateFormatter
    private let plainISO: ISO8601DateFormatter

    init() {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        fractionalISO = f

        let p = ISO8601DateFormatter()
        p.formatOptions = [.withInternetDateTime]
        plainISO = p
    }

    /// Number of times `state.json` has been read from disk (for tests).
    var diskReadCount: Int {
        lock.withLock { _diskReadCount }
    }

    static func stateURL(in routineDirectory: URL) -> URL {
        routineDirectory
            .appendingPathComponent(".jumper", isDirectory: true)
            .appendingPathComponent("state.json")
    }

    static func outputURL(in routineDirectory: URL) -> URL {
        routineDirectory
            .appendingPathComponent(".jumper", isDirectory: true)
            .appendingPathComponent("output.json")
    }

    private static func cacheKey(for routineDirectory: URL) -> String {
        routineDirectory.standardizedFileURL.path
    }

    private static func directoryExists(_ dir: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir) && isDir.boolValue
    }

    func loadState(for routineDirectory: URL, now: Date = Date()) -> RoutineState {
        lock.withLock {
            loadStateLocked(for: routineDirectory, key: Self.cacheKey(for: routineDirectory), now: now)
        }
    }

    /// Atomically reads (from cache or disk), mutates, and persists state only if it changed.
    /// Does not recreate deleted routine directories.
    @discardableResult
    func updateState(
        for routineDirectory: URL,
        now: Date = Date(),
        _ mutate: (inout RoutineState) -> Void
    ) -> RoutineState {
        lock.withLock {
            let key = Self.cacheKey(for: routineDirectory)
            let current = loadStateLocked(for: routineDirectory, key: key, now: now)
            var updated = current
            mutate(&updated)
            guard updated != current else { return current }
            guard Self.directoryExists(routineDirectory) else {
                cache.removeValue(forKey: key)
                return updated
            }
            cache[key] = updated
            writeStateLocked(updated, to: routineDirectory, now: now)
            return updated
        }
    }

    func saveState(_ state: RoutineState, for routineDirectory: URL, now: Date = Date()) {
        lock.withLock {
            let key = Self.cacheKey(for: routineDirectory)
            guard Self.directoryExists(routineDirectory) else {
                cache.removeValue(forKey: key)
                return
            }
            cache[key] = state
            writeStateLocked(state, to: routineDirectory, now: now)
        }
    }

    /// Drops cached entries for routine folders that no longer exist in the active list.
    func pruneCache(keeping directories: [URL]) {
        let keep = Set(directories.map { Self.cacheKey(for: $0) })
        lock.withLock {
            cache = cache.filter { keep.contains($0.key) }
        }
    }

    /// Reads the last saved output. Called only when the user opens the routine's result.
    func loadOutput(for routineDirectory: URL, now: Date = Date()) -> RoutineOutput? {
        lock.withLock {
            let url = Self.outputURL(in: routineDirectory)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            if let data = try? Data(contentsOf: url),
               let output = try? decodeLocked(RoutineOutput.self, from: data) {
                return output
            }
            BrokenFile.preserveIfUnreadable(url, now: now) { data in
                (try? self.decodeLocked(RoutineOutput.self, from: data)) != nil
            }
            return nil
        }
    }

    func saveOutput(_ output: RoutineOutput, for routineDirectory: URL, now: Date = Date()) {
        lock.withLock {
            guard Self.directoryExists(routineDirectory) else { return }
            let url = Self.outputURL(in: routineDirectory)
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            BrokenFile.preserveIfUnreadable(url, now: now) { data in
                (try? self.decodeLocked(RoutineOutput.self, from: data)) != nil
            }
            guard let data = try? encodeLocked(output) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    func acknowledgeFailure(for routineDirectory: URL, upTo shownAt: Date? = nil) {
        updateState(for: routineDirectory) { $0.acknowledgeFailure(upTo: shownAt) }
    }

    func acknowledgeAllFailures(in routineDirectories: [URL]) {
        for dir in routineDirectories {
            acknowledgeFailure(for: dir)
        }
    }

    func acknowledgeFailures(_ items: [(directory: URL, upTo: Date)]) {
        for item in items {
            acknowledgeFailure(for: item.directory, upTo: item.upTo)
        }
    }

    func clearUnseenSuccess(for routineDirectory: URL) {
        updateState(for: routineDirectory) { $0.clearUnseenSuccess() }
    }

    func clearUnseenSuccesses(in routineDirectories: [URL]) {
        for dir in routineDirectories {
            clearUnseenSuccess(for: dir)
        }
    }

    /// Consumes presented successes up to each snapshot's count and timestamp.
    /// When `asyncWrite` is true, updates the in-memory cache immediately and flushes
    /// `state.json` on a serial utility queue using the latest cached state.
    func consumeUnseenSuccesses(
        _ items: [(directory: URL, count: Int, lastAt: Date)],
        asyncWrite: Bool = false,
        now: Date = Date()
    ) {
        var dirtyDirs: [URL] = []
        lock.withLock {
            for item in items {
                let key = Self.cacheKey(for: item.directory)
                let current = loadStateLocked(for: item.directory, key: key, now: now)
                var updated = current
                updated.consumeUnseenSuccess(count: item.count, upTo: item.lastAt)
                guard updated != current else { continue }
                guard Self.directoryExists(item.directory) else {
                    cache.removeValue(forKey: key)
                    continue
                }
                cache[key] = updated
                if asyncWrite {
                    dirtyDirs.append(item.directory)
                } else {
                    writeStateLocked(updated, to: item.directory, now: now)
                }
            }
        }
        if !dirtyDirs.isEmpty {
            ioQueue.async { [self] in
                for dir in dirtyDirs {
                    self.flushCachedState(for: dir, now: now)
                }
            }
        }
    }

    private func flushCachedState(for routineDirectory: URL, now: Date) {
        lock.withLock {
            let key = Self.cacheKey(for: routineDirectory)
            guard let state = cache[key] else { return }
            guard Self.directoryExists(routineDirectory) else {
                cache.removeValue(forKey: key)
                return
            }
            writeStateLocked(state, to: routineDirectory, now: now)
        }
    }

    // MARK: - Locked helpers & JSON coding

    private func loadStateLocked(for routineDirectory: URL, key: String, now: Date) -> RoutineState {
        if let cached = cache[key] { return cached }
        let url = Self.stateURL(in: routineDirectory)
        guard FileManager.default.fileExists(atPath: url.path) else {
            let fresh = RoutineState()
            cache[key] = fresh
            return fresh
        }
        _diskReadCount += 1
        if let data = try? Data(contentsOf: url),
           let state = try? decodeLocked(RoutineState.self, from: data) {
            cache[key] = state
            return state
        }
        BrokenFile.preserveIfUnreadable(url, now: now) { data in
            (try? self.decodeLocked(RoutineState.self, from: data)) != nil
        }
        let fresh = RoutineState()
        cache[key] = fresh
        return fresh
    }

    private func writeStateLocked(_ state: RoutineState, to routineDirectory: URL, now: Date) {
        let url = Self.stateURL(in: routineDirectory)
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        BrokenFile.preserveIfUnreadable(url, now: now) { data in
            (try? self.decodeLocked(RoutineState.self, from: data)) != nil
        }
        guard let data = try? encodeLocked(state) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func encodeLocked<T: Encodable>(_ value: T) throws -> Data {
        let formatter = fractionalISO
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, enc in
            var c = enc.singleValueContainer()
            try c.encode(formatter.string(from: date))
        }
        return try encoder.encode(value)
    }

    private func decodeLocked<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let withFraction = fractionalISO
        let plain = plainISO
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { dec in
            let c = try dec.singleValueContainer()
            let string = try c.decode(String.self)
            if let date = withFraction.date(from: string) { return date }
            if let date = plain.date(from: string) { return date }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid ISO8601 date: \(string)")
        }
        return try decoder.decode(type, from: data)
    }
}

// MARK: - Notification summary

/// Input to the pure notification summary function.
struct RoutineAlertItem: Equatable {
    let routineID: String
    let name: String
    let state: RoutineState
}

/// Banner shown below the search bar when scheduled routines have finished.
struct RoutineAlert: Equatable {
    enum Kind: Equatable {
        case failure
        case success
    }

    struct FailureSnapshot: Equatable {
        let routineID: String
        let at: Date
    }

    struct SuccessSnapshot: Equatable {
        let routineID: String
        let count: Int
        let lastAt: Date
    }

    let kind: Kind
    let message: String
    /// IDs of routines included in this alert, ordered most recent first.
    let routineIDs: [String]
    /// Failure timestamps captured when this alert was built (for timestamp-bounded X dismissal).
    let shownFailures: [FailureSnapshot]
    /// Success counts and timestamps captured when this alert was built (including hidden successes).
    let consumedSuccesses: [SuccessSnapshot]

    var consumedSuccessRoutineIDs: [String] {
        consumedSuccesses.map(\.routineID)
    }

    init(
        kind: Kind,
        message: String,
        routineIDs: [String],
        shownFailures: [FailureSnapshot] = [],
        consumedSuccesses: [SuccessSnapshot] = []
    ) {
        self.kind = kind
        self.message = message
        self.routineIDs = routineIDs
        self.shownFailures = shownFailures
        self.consumedSuccesses = consumedSuccesses
    }

    var singleRoutineID: String? {
        routineIDs.count == 1 ? routineIDs[0] : nil
    }

    /// Builds the alert banner from routine states:
    /// - Failures take precedence over successes (only failures are shown when both exist).
    /// - Successes that are shown or hidden by failures are returned in `consumedSuccesses`
    ///   so they are cleared up to their snapshotted count/timestamp once actually displayed.
    static func summarize(_ items: [RoutineAlertItem], calendar: Calendar = .autoupdatingCurrent) -> RoutineAlert? {
        let successes = items.compactMap { item -> (item: RoutineAlertItem, success: RoutineState.UnseenSuccess)? in
            guard let s = item.state.unseenSuccess, s.count > 0 else { return nil }
            return (item, s)
        }
        let consumedSuccesses = successes.map {
            SuccessSnapshot(routineID: $0.item.routineID, count: $0.success.count, lastAt: $0.success.lastAt)
        }

        let failures = items.compactMap { item -> (item: RoutineAlertItem, failure: RoutineState.UnseenFailure)? in
            guard let f = item.state.unseenFailure else { return nil }
            return (item, f)
        }.sorted { a, b in
            if a.failure.at != b.failure.at { return a.failure.at > b.failure.at }
            let cmp = a.item.name.localizedStandardCompare(b.item.name)
            if cmp != .orderedSame { return cmp == .orderedAscending }
            return a.item.routineID < b.item.routineID
        }

        if let latest = failures.first {
            let others = failures.count - 1
            let message: String
            if others == 0 {
                message = L(
                    "%@: “%@” routine failed.",
                    formatDateTime(latest.failure.at, calendar: calendar),
                    latest.item.name
                )
            } else if others == 1 {
                message = L(
                    "%@: “%@” and 1 other routine failed.",
                    formatDate(latest.failure.at, calendar: calendar),
                    latest.item.name
                )
            } else {
                message = L(
                    "%@: “%@” and %d other routines failed.",
                    formatDate(latest.failure.at, calendar: calendar),
                    latest.item.name,
                    others
                )
            }
            return RoutineAlert(
                kind: .failure,
                message: message,
                routineIDs: failures.map(\.item.routineID),
                shownFailures: failures.map { FailureSnapshot(routineID: $0.item.routineID, at: $0.failure.at) },
                consumedSuccesses: consumedSuccesses
            )
        }

        let sortedSuccesses = successes.sorted { a, b in
            if a.success.lastAt != b.success.lastAt { return a.success.lastAt > b.success.lastAt }
            let cmp = a.item.name.localizedStandardCompare(b.item.name)
            if cmp != .orderedSame { return cmp == .orderedAscending }
            return a.item.routineID < b.item.routineID
        }

        guard let latest = sortedSuccesses.first else { return nil }
        let others = sortedSuccesses.count - 1
        let totalCount = sortedSuccesses.reduce(0) { $0 + $1.success.count }
        let message: String
        if others == 0 {
            if totalCount == 1 {
                message = L(
                    "%@: “%@” routine succeeded.",
                    formatDateTime(latest.success.lastAt, calendar: calendar),
                    latest.item.name
                )
            } else {
                message = L(
                    "%@: “%@” routine ran %d times.",
                    formatDate(latest.success.lastAt, calendar: calendar),
                    latest.item.name,
                    totalCount
                )
            }
        } else if others == 1 {
            message = L(
                "%@: “%@” and 1 other routine ran %d times.",
                formatDate(latest.success.lastAt, calendar: calendar),
                latest.item.name,
                totalCount
            )
        } else {
            message = L(
                "%@: “%@” and %d other routines ran %d times.",
                formatDate(latest.success.lastAt, calendar: calendar),
                latest.item.name,
                others,
                totalCount
            )
        }
        return RoutineAlert(
            kind: .success,
            message: message,
            routineIDs: sortedSuccesses.map(\.item.routineID),
            shownFailures: [],
            consumedSuccesses: sortedSuccesses.map {
                SuccessSnapshot(routineID: $0.item.routineID, count: $0.success.count, lastAt: $0.success.lastAt)
            }
        )
    }

    static func formatDateTime(_ date: Date, calendar: Calendar) -> String {
        let g = RoutineSchedule.gregorianCalendar(from: calendar)
        let c = g.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(
            format: "%04d-%02d-%02d %02d:%02d:%02d",
            c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0
        )
    }

    static func formatDate(_ date: Date, calendar: Calendar) -> String {
        let g = RoutineSchedule.gregorianCalendar(from: calendar)
        let c = g.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

import Foundation

/// A local clock time (`HH:mm`, 00:00 through 23:59).
struct ClockTime: Equatable, Hashable {
    var hour: Int
    var minute: Int

    init?(hour: Int, minute: Int) {
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        self.hour = hour
        self.minute = minute
    }

    init?(string: String) {
        let chars = Array(string)
        guard chars.count == 5, chars[2] == ":",
              chars[0].isASCII, chars[0].isNumber,
              chars[1].isASCII, chars[1].isNumber,
              chars[3].isASCII, chars[3].isNumber,
              chars[4].isASCII, chars[4].isNumber,
              let h = Int(String(chars[0...1])),
              let m = Int(String(chars[3...4]))
        else { return nil }
        self.init(hour: h, minute: m)
    }

    var formatted: String {
        String(format: "%02d:%02d", hour, minute)
    }
}

/// A Gregorian calendar date (`YYYY-MM-DD`), independent of time zone.
struct CalendarDay: Equatable, Hashable {
    var year: Int
    var month: Int
    var day: Int

    init?(year: Int, month: Int, day: Int) {
        guard (1...9999).contains(year), (1...12).contains(month) else { return nil }
        let maxDay = CalendarDay.daysInMonth(year: year, month: month)
        guard (1...maxDay).contains(day) else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    init?(string: String) {
        let chars = Array(string)
        guard chars.count == 10, chars[4] == "-", chars[7] == "-" else { return nil }
        for i in [0, 1, 2, 3, 5, 6, 8, 9] {
            guard chars[i].isASCII, chars[i].isNumber else { return nil }
        }
        guard let y = Int(String(chars[0...3])),
              let m = Int(String(chars[5...6])),
              let d = Int(String(chars[8...9]))
        else { return nil }
        self.init(year: y, month: m, day: d)
    }

    init(date: Date, calendar: Calendar) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.year = c.year ?? 1970
        self.month = c.month ?? 1
        self.day = c.day ?? 1
    }

    /// Days since 1970-01-01 in the proleptic Gregorian calendar (O(1)).
    var dayNumber: Int {
        let y = year - (month <= 2 ? 1 : 0)
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468
    }

    init(dayNumber: Int) {
        let z = dayNumber + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let y = yoe + era * 400
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp + (mp < 10 ? 3 : -9)
        self.year = y + (m <= 2 ? 1 : 0)
        self.month = m
        self.day = d
    }

    func addingDays(_ delta: Int) -> CalendarDay {
        CalendarDay(dayNumber: dayNumber + delta)
    }

    var formatted: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
    }

    static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: return 31
        case 4, 6, 9, 11: return 30
        case 2: return isLeapYear(year) ? 29 : 28
        default: return 0
        }
    }

    static func maxDaysInMonth(_ month: Int) -> Int {
        month == 2 ? 29 : daysInMonth(year: 2024, month: month)
    }
}

/// When a routine runs: either on a calendar cadence or after a fixed delay
/// since the last run finished.
enum RoutineSchedule: Equatable, Hashable {
    case daily(time: ClockTime)
    case everyDays(Int, anchor: CalendarDay, time: ClockTime)
    /// `weekday`: 1 = Sunday ... 7 = Saturday (matches `Calendar.Component.weekday`).
    case weekly(weekday: Int, time: ClockTime)
    /// `day`: 1...31. Clamped to the last day of shorter months.
    case monthly(day: Int, time: ClockTime)
    /// `month`: 1...12, `day`: 1...maxDaysInMonth. Feb 29 clamps to Feb 28 in non-leap years.
    case yearly(month: Int, day: Int, time: ClockTime)
    /// Minutes after the previous run ended (or after scheduling was enabled); >= 1.
    case interval(minutes: Int)

    var isInterval: Bool {
        if case .interval = self { return true }
        return false
    }

    /// Always uses the Gregorian calendar with `calendar`'s time zone so anchor dates,
    /// leap years, and formatted dates stay valid under non-Gregorian system calendars.
    static func gregorianCalendar(from calendar: Calendar = .autoupdatingCurrent) -> Calendar {
        if calendar.identifier == .gregorian { return calendar }
        var g = Calendar(identifier: .gregorian)
        g.timeZone = calendar.timeZone
        return g
    }

    /// First scheduled instant strictly after `after`.
    /// For `.interval`, returns `after + minutes`.
    func next(after: Date, calendar: Calendar = .autoupdatingCurrent) -> Date? {
        let calendar = Self.gregorianCalendar(from: calendar)
        switch self {
        case .interval(let minutes):
            guard minutes >= 1 else { return nil }
            return after.addingTimeInterval(TimeInterval(minutes) * 60)

        case .daily(let time):
            let today = CalendarDay(date: after, calendar: calendar)
            if let d = Self.date(on: today, at: time, calendar: calendar), d > after { return d }
            return Self.date(on: today.addingDays(1), at: time, calendar: calendar)

        case .everyDays(let n, let anchor, let time):
            guard n >= 1 else { return nil }
            let today = CalendarDay(date: after, calendar: calendar)
            let diff = today.dayNumber - anchor.dayNumber
            let rem = ((diff % n) + n) % n
            let firstDay = today.dayNumber + (rem == 0 ? 0 : n - rem)
            if let d = Self.date(on: CalendarDay(dayNumber: firstDay), at: time, calendar: calendar), d > after {
                return d
            }
            return Self.date(on: CalendarDay(dayNumber: firstDay + n), at: time, calendar: calendar)

        case .weekly(let weekday, let time):
            guard (1...7).contains(weekday) else { return nil }
            let today = CalendarDay(date: after, calendar: calendar)
            let todayWeekday = calendar.component(.weekday, from: after)
            let delta = (weekday - todayWeekday + 7) % 7
            if let d = Self.date(on: today.addingDays(delta), at: time, calendar: calendar), d > after {
                return d
            }
            return Self.date(on: today.addingDays(delta + 7), at: time, calendar: calendar)

        case .monthly(let day, let time):
            guard (1...31).contains(day) else { return nil }
            let today = CalendarDay(date: after, calendar: calendar)
            let thisMonthDay = min(day, CalendarDay.daysInMonth(year: today.year, month: today.month))
            if let cand = CalendarDay(year: today.year, month: today.month, day: thisMonthDay),
               let d = Self.date(on: cand, at: time, calendar: calendar), d > after {
                return d
            }
            let nextYear = today.month == 12 ? today.year + 1 : today.year
            let nextMonth = today.month == 12 ? 1 : today.month + 1
            let clamped = min(day, CalendarDay.daysInMonth(year: nextYear, month: nextMonth))
            guard let cand = CalendarDay(year: nextYear, month: nextMonth, day: clamped) else { return nil }
            return Self.date(on: cand, at: time, calendar: calendar)

        case .yearly(let month, let day, let time):
            guard (1...12).contains(month), (1...CalendarDay.maxDaysInMonth(month)).contains(day) else { return nil }
            let today = CalendarDay(date: after, calendar: calendar)
            let thisYearDay = min(day, CalendarDay.daysInMonth(year: today.year, month: month))
            if let cand = CalendarDay(year: today.year, month: month, day: thisYearDay),
               let d = Self.date(on: cand, at: time, calendar: calendar), d > after {
                return d
            }
            let nextYear = today.year + 1
            let nextYearDay = min(day, CalendarDay.daysInMonth(year: nextYear, month: month))
            guard let cand = CalendarDay(year: nextYear, month: month, day: nextYearDay) else { return nil }
            return Self.date(on: cand, at: time, calendar: calendar)
        }
    }

    /// Latest calendar occurrence at or before `date`. Returns nil for `.interval`.
    func previousOrEqual(to date: Date, calendar: Calendar = .autoupdatingCurrent) -> Date? {
        let calendar = Self.gregorianCalendar(from: calendar)
        switch self {
        case .interval:
            return nil

        case .daily(let time):
            let today = CalendarDay(date: date, calendar: calendar)
            if let d = Self.date(on: today, at: time, calendar: calendar), d <= date { return d }
            return Self.date(on: today.addingDays(-1), at: time, calendar: calendar)

        case .everyDays(let n, let anchor, let time):
            guard n >= 1 else { return nil }
            let today = CalendarDay(date: date, calendar: calendar)
            let diff = today.dayNumber - anchor.dayNumber
            let rem = ((diff % n) + n) % n
            let lastDay = today.dayNumber - rem
            if let d = Self.date(on: CalendarDay(dayNumber: lastDay), at: time, calendar: calendar), d <= date {
                return d
            }
            return Self.date(on: CalendarDay(dayNumber: lastDay - n), at: time, calendar: calendar)

        case .weekly(let weekday, let time):
            guard (1...7).contains(weekday) else { return nil }
            let today = CalendarDay(date: date, calendar: calendar)
            let todayWeekday = calendar.component(.weekday, from: date)
            let delta = (todayWeekday - weekday + 7) % 7
            if let d = Self.date(on: today.addingDays(-delta), at: time, calendar: calendar), d <= date {
                return d
            }
            return Self.date(on: today.addingDays(-delta - 7), at: time, calendar: calendar)

        case .monthly(let day, let time):
            guard (1...31).contains(day) else { return nil }
            let today = CalendarDay(date: date, calendar: calendar)
            let thisMonthDay = min(day, CalendarDay.daysInMonth(year: today.year, month: today.month))
            if let cand = CalendarDay(year: today.year, month: today.month, day: thisMonthDay),
               let d = Self.date(on: cand, at: time, calendar: calendar), d <= date {
                return d
            }
            let prevYear = today.month == 1 ? today.year - 1 : today.year
            let prevMonth = today.month == 1 ? 12 : today.month - 1
            let clamped = min(day, CalendarDay.daysInMonth(year: prevYear, month: prevMonth))
            guard let cand = CalendarDay(year: prevYear, month: prevMonth, day: clamped) else { return nil }
            return Self.date(on: cand, at: time, calendar: calendar)

        case .yearly(let month, let day, let time):
            guard (1...12).contains(month), (1...CalendarDay.maxDaysInMonth(month)).contains(day) else { return nil }
            let today = CalendarDay(date: date, calendar: calendar)
            let thisYearDay = min(day, CalendarDay.daysInMonth(year: today.year, month: month))
            if let cand = CalendarDay(year: today.year, month: month, day: thisYearDay),
               let d = Self.date(on: cand, at: time, calendar: calendar), d <= date {
                return d
            }
            let prevYear = today.year - 1
            let prevYearDay = min(day, CalendarDay.daysInMonth(year: prevYear, month: month))
            guard let cand = CalendarDay(year: prevYear, month: month, day: prevYearDay) else { return nil }
            return Self.date(on: cand, at: time, calendar: calendar)
        }
    }

    /// Resolves `(day, time)` to a single `Date` in `calendar`:
    /// - DST spring-forward gap: the next valid local instant after the gap.
    /// - DST fall-back repeat: the first occurrence only.
    private static func date(on day: CalendarDay, at time: ClockTime, calendar: Calendar) -> Date? {
        let prev = day.addingDays(-1)
        let prevNoon = DateComponents(year: prev.year, month: prev.month, day: prev.day, hour: 12, minute: 0, second: 0)
        guard let anchor = calendar.date(from: prevNoon) else { return nil }
        let target = DateComponents(
            year: day.year, month: day.month, day: day.day,
            hour: time.hour, minute: time.minute, second: 0
        )
        return calendar.nextDate(
            after: anchor,
            matching: target,
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first
        )
    }

    // MARK: - Display summary

    var summary: String {
        switch self {
        case .daily(let time):
            return L("Every day at %@", time.formatted)
        case .everyDays(let n, _, let time):
            if n == 1 { return L("Every day at %@", time.formatted) }
            return L("Every %d days at %@", n, time.formatted)
        case .weekly(let weekday, let time):
            return L("Every %@ at %@", Self.weekdayName(weekday), time.formatted)
        case .monthly(let day, let time):
            return L("Monthly on day %d at %@", day, time.formatted)
        case .yearly(let month, let day, let time):
            return L("Every year on %@ %d at %@", Self.monthName(month), day, time.formatted)
        case .interval(let minutes):
            return L("%@ after the last run", Self.formatDuration(minutes: minutes))
        }
    }

    private static func weekdayName(_ weekday: Int) -> String {
        switch weekday {
        case 1: return L("Sunday")
        case 2: return L("Monday")
        case 3: return L("Tuesday")
        case 4: return L("Wednesday")
        case 5: return L("Thursday")
        case 6: return L("Friday")
        case 7: return L("Saturday")
        default: return ""
        }
    }

    private static func monthName(_ month: Int) -> String {
        switch month {
        case 1: return L("Jan")
        case 2: return L("Feb")
        case 3: return L("Mar")
        case 4: return L("Apr")
        case 5: return L("May")
        case 6: return L("Jun")
        case 7: return L("Jul")
        case 8: return L("Aug")
        case 9: return L("Sep")
        case 10: return L("Oct")
        case 11: return L("Nov")
        case 12: return L("Dec")
        default: return ""
        }
    }

    private static func formatDuration(minutes: Int) -> String {
        let total = max(1, minutes)
        let days = total / 1440
        let hours = (total % 1440) / 60
        let mins = total % 60
        var parts: [String] = []
        if days > 0 { parts.append(L("%d d", days)) }
        if hours > 0 { parts.append(L("%d h", hours)) }
        if mins > 0 { parts.append(L("%d min", mins)) }
        return parts.joined(separator: " ")
    }
}

// MARK: - Codable

extension RoutineSchedule: Codable {
    private enum CodingKeys: String, CodingKey {
        case type, unit, every, anchor, time, weekday, day, month, minutes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "calendar":
            let unit = try c.decode(String.self, forKey: .unit)
            let timeString = try c.decode(String.self, forKey: .time)
            guard let time = ClockTime(string: timeString) else {
                throw DecodingError.dataCorruptedError(forKey: .time, in: c, debugDescription: "Invalid time: \(timeString)")
            }
            switch unit {
            case "day":
                let every = try c.decode(Int.self, forKey: .every)
                guard every >= 1 else {
                    throw DecodingError.dataCorruptedError(forKey: .every, in: c, debugDescription: "every must be >= 1")
                }
                if every == 1 {
                    if let anchorString = try c.decodeIfPresent(String.self, forKey: .anchor),
                       CalendarDay(string: anchorString) == nil {
                        throw DecodingError.dataCorruptedError(forKey: .anchor, in: c, debugDescription: "Invalid anchor: \(anchorString)")
                    }
                    self = .daily(time: time)
                } else {
                    let anchorString = try c.decode(String.self, forKey: .anchor)
                    guard let anchor = CalendarDay(string: anchorString) else {
                        throw DecodingError.dataCorruptedError(forKey: .anchor, in: c, debugDescription: "Invalid anchor: \(anchorString)")
                    }
                    self = .everyDays(every, anchor: anchor, time: time)
                }
            case "week":
                let weekday = try c.decode(Int.self, forKey: .weekday)
                guard (1...7).contains(weekday) else {
                    throw DecodingError.dataCorruptedError(forKey: .weekday, in: c, debugDescription: "weekday must be 1...7")
                }
                self = .weekly(weekday: weekday, time: time)
            case "month":
                let day = try c.decode(Int.self, forKey: .day)
                guard (1...31).contains(day) else {
                    throw DecodingError.dataCorruptedError(forKey: .day, in: c, debugDescription: "day must be 1...31")
                }
                self = .monthly(day: day, time: time)
            case "year":
                let month = try c.decode(Int.self, forKey: .month)
                guard (1...12).contains(month) else {
                    throw DecodingError.dataCorruptedError(forKey: .month, in: c, debugDescription: "month must be 1...12")
                }
                let day = try c.decode(Int.self, forKey: .day)
                guard (1...CalendarDay.maxDaysInMonth(month)).contains(day) else {
                    throw DecodingError.dataCorruptedError(forKey: .day, in: c, debugDescription: "Invalid day \(day) for month \(month)")
                }
                self = .yearly(month: month, day: day, time: time)
            default:
                throw DecodingError.dataCorruptedError(forKey: .unit, in: c, debugDescription: "Unknown calendar unit: \(unit)")
            }

        case "interval":
            let minutes = try c.decode(Int.self, forKey: .minutes)
            guard minutes >= 1 else {
                throw DecodingError.dataCorruptedError(forKey: .minutes, in: c, debugDescription: "minutes must be >= 1")
            }
            self = .interval(minutes: minutes)

        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "Unknown schedule type: \(type)")
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .daily(let time):
            try c.encode("calendar", forKey: .type)
            try c.encode("day", forKey: .unit)
            try c.encode(1, forKey: .every)
            try c.encode(time.formatted, forKey: .time)
        case .everyDays(let n, let anchor, let time):
            try c.encode("calendar", forKey: .type)
            try c.encode("day", forKey: .unit)
            try c.encode(n, forKey: .every)
            if n > 1 {
                try c.encode(anchor.formatted, forKey: .anchor)
            }
            try c.encode(time.formatted, forKey: .time)
        case .weekly(let weekday, let time):
            try c.encode("calendar", forKey: .type)
            try c.encode("week", forKey: .unit)
            try c.encode(weekday, forKey: .weekday)
            try c.encode(time.formatted, forKey: .time)
        case .monthly(let day, let time):
            try c.encode("calendar", forKey: .type)
            try c.encode("month", forKey: .unit)
            try c.encode(day, forKey: .day)
            try c.encode(time.formatted, forKey: .time)
        case .yearly(let month, let day, let time):
            try c.encode("calendar", forKey: .type)
            try c.encode("year", forKey: .unit)
            try c.encode(month, forKey: .month)
            try c.encode(day, forKey: .day)
            try c.encode(time.formatted, forKey: .time)
        case .interval(let minutes):
            try c.encode("interval", forKey: .type)
            try c.encode(minutes, forKey: .minutes)
        }
    }
}

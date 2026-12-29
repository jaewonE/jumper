import XCTest

final class RoutineScheduleTests: XCTestCase {
    private func makeCalendar(timeZone id: String) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: id)!
        return cal
    }

    private func date(
        _ year: Int, _ month: Int, _ day: Int,
        _ hour: Int, _ minute: Int, _ second: Int = 0,
        calendar: Calendar
    ) -> Date {
        calendar.date(from: DateComponents(
            year: year, month: month, day: day,
            hour: hour, minute: minute, second: second
        ))!
    }

    // MARK: - Next occurrence: calendar cadences

    func testDailyNext() {
        let cal = makeCalendar(timeZone: "Asia/Seoul")
        let s = RoutineSchedule.daily(time: ClockTime(hour: 9, minute: 0)!)

        XCTAssertEqual(
            s.next(after: date(2026, 12, 29, 8, 59, 59, calendar: cal), calendar: cal),
            date(2026, 12, 29, 9, 0, 0, calendar: cal)
        )
        // Strictly after: at exact 09:00:00, next is tomorrow.
        XCTAssertEqual(
            s.next(after: date(2026, 12, 29, 9, 0, 0, calendar: cal), calendar: cal),
            date(2026, 12, 30, 9, 0, 0, calendar: cal)
        )
    }

    func testEveryNDaysFromAnchor() {
        let cal = makeCalendar(timeZone: "Asia/Seoul")
        let anchor = CalendarDay(year: 2026, month: 12, day: 29)!
        let s = RoutineSchedule.everyDays(3, anchor: anchor, time: ClockTime(hour: 9, minute: 0)!)

        // On anchor day before time.
        XCTAssertEqual(
            s.next(after: date(2026, 12, 29, 8, 0, calendar: cal), calendar: cal),
            date(2026, 12, 29, 9, 0, calendar: cal)
        )
        // On anchor day at time -> +3 days (2027-01-01).
        XCTAssertEqual(
            s.next(after: date(2026, 12, 29, 9, 0, calendar: cal), calendar: cal),
            date(2027, 1, 1, 9, 0, calendar: cal)
        )
        // Between anchor days -> next multiple of 3.
        XCTAssertEqual(
            s.next(after: date(2026, 12, 30, 12, 0, calendar: cal), calendar: cal),
            date(2027, 1, 1, 9, 0, calendar: cal)
        )
        // Far in the future (100 years later) computes in O(1).
        let far = date(2126, 12, 29, 8, 0, calendar: cal)
        let nextFar = s.next(after: far, calendar: cal)!
        let farDay = CalendarDay(date: nextFar, calendar: cal)
        XCTAssertEqual((farDay.dayNumber - anchor.dayNumber) % 3, 0)
        XCTAssertGreaterThan(nextFar, far)
    }

    func testWeeklyNext() {
        let cal = makeCalendar(timeZone: "Asia/Seoul")
        // 2026-12-29 is Tuesday (weekday 3). Monday is weekday 2.
        let s = RoutineSchedule.weekly(weekday: 2, time: ClockTime(hour: 9, minute: 0)!)
        XCTAssertEqual(
            s.next(after: date(2026, 12, 29, 8, 0, calendar: cal), calendar: cal),
            date(2027, 1, 4, 9, 0, calendar: cal)
        )
        // On Monday before 09:00 -> same day.
        XCTAssertEqual(
            s.next(after: date(2027, 1, 4, 8, 30, calendar: cal), calendar: cal),
            date(2027, 1, 4, 9, 0, calendar: cal)
        )
        // On Monday at 09:00 -> next Monday.
        XCTAssertEqual(
            s.next(after: date(2027, 1, 4, 9, 0, calendar: cal), calendar: cal),
            date(2027, 1, 11, 9, 0, calendar: cal)
        )
    }

    func testMonthly31stClampsToEndOfShorterMonths() {
        let cal = makeCalendar(timeZone: "Asia/Seoul")
        let s = RoutineSchedule.monthly(day: 31, time: ClockTime(hour: 9, minute: 0)!)

        // Jan 31 -> Feb 28 (non-leap 2026) -> Mar 31 -> Apr 30.
        XCTAssertEqual(
            s.next(after: date(2026, 1, 31, 9, 0, calendar: cal), calendar: cal),
            date(2026, 2, 28, 9, 0, calendar: cal)
        )
        XCTAssertEqual(
            s.next(after: date(2026, 2, 28, 9, 0, calendar: cal), calendar: cal),
            date(2026, 3, 31, 9, 0, calendar: cal)
        )
        XCTAssertEqual(
            s.next(after: date(2026, 3, 31, 9, 0, calendar: cal), calendar: cal),
            date(2026, 4, 30, 9, 0, calendar: cal)
        )
        // Leap year Feb 29 (2024).
        XCTAssertEqual(
            s.next(after: date(2024, 1, 31, 9, 0, calendar: cal), calendar: cal),
            date(2024, 2, 29, 9, 0, calendar: cal)
        )
    }

    func testYearlyFeb29ClampsInNonLeapYears() {
        let cal = makeCalendar(timeZone: "Asia/Seoul")
        let s = RoutineSchedule.yearly(month: 2, day: 29, time: ClockTime(hour: 9, minute: 0)!)

        XCTAssertEqual(
            s.next(after: date(2024, 2, 29, 8, 0, calendar: cal), calendar: cal),
            date(2024, 2, 29, 9, 0, calendar: cal)
        )
        XCTAssertEqual(
            s.next(after: date(2024, 2, 29, 9, 0, calendar: cal), calendar: cal),
            date(2025, 2, 28, 9, 0, calendar: cal)
        )
        XCTAssertEqual(
            s.next(after: date(2027, 2, 28, 9, 0, calendar: cal), calendar: cal),
            date(2028, 2, 29, 9, 0, calendar: cal)
        )
    }

    // MARK: - DST and time zone changes

    func testDSTSpringForwardUsesNextValidInstant() {
        let ny = makeCalendar(timeZone: "America/New_York")
        // 2026-03-08: 02:00 EST jumps straight to 03:00 EDT; 02:30 does not exist.
        let s = RoutineSchedule.daily(time: ClockTime(hour: 2, minute: 30)!)
        let beforeGap = date(2026, 3, 8, 1, 59, calendar: ny)
        let next = s.next(after: beforeGap, calendar: ny)!
        let comps = ny.dateComponents([.year, .month, .day, .hour, .minute, .second], from: next)
        XCTAssertEqual(comps.year, 2026)
        XCTAssertEqual(comps.month, 3)
        XCTAssertEqual(comps.day, 8)
        XCTAssertEqual(comps.hour, 3)
        XCTAssertEqual(comps.minute, 0)
        XCTAssertEqual(comps.second, 0)
        XCTAssertTrue(ny.timeZone.isDaylightSavingTime(for: next))

        // After 03:00 EDT on spring-forward day, next is March 9 at 02:30 EDT.
        let afterGap = s.next(after: next, calendar: ny)!
        let nextComps = ny.dateComponents([.year, .month, .day, .hour, .minute], from: afterGap)
        XCTAssertEqual(nextComps.day, 9)
        XCTAssertEqual(nextComps.hour, 2)
        XCTAssertEqual(nextComps.minute, 30)
    }

    func testDSTFallBackRunsFirstOccurrenceOnly() {
        let ny = makeCalendar(timeZone: "America/New_York")
        // 2026-11-01: 01:00..01:59 occurs twice (EDT -04:00, then EST -05:00).
        let s = RoutineSchedule.daily(time: ClockTime(hour: 1, minute: 30)!)
        let before = date(2026, 11, 1, 0, 30, calendar: ny)
        let first = s.next(after: before, calendar: ny)!
        XCTAssertTrue(ny.timeZone.isDaylightSavingTime(for: first), "Must pick first (EDT) occurrence")
        let firstComps = ny.dateComponents([.year, .month, .day, .hour, .minute], from: first)
        XCTAssertEqual(firstComps.day, 1)
        XCTAssertEqual(firstComps.hour, 1)
        XCTAssertEqual(firstComps.minute, 30)

        // Immediately after the first 01:30 EDT (before the second 01:30 EST): must skip to Nov 2!
        let second = s.next(after: first, calendar: ny)!
        let secondComps = ny.dateComponents([.year, .month, .day, .hour, .minute], from: second)
        XCTAssertEqual(secondComps.day, 2)
        XCTAssertEqual(secondComps.hour, 1)
        XCTAssertEqual(secondComps.minute, 30)
        XCTAssertFalse(ny.timeZone.isDaylightSavingTime(for: second))
    }

    func testTimeZoneChangeRecomputesInNewLocalZone() {
        let seoul = makeCalendar(timeZone: "Asia/Seoul")
        let ny = makeCalendar(timeZone: "America/New_York")
        let s = RoutineSchedule.daily(time: ClockTime(hour: 9, minute: 0)!)

        // 2026-12-29 08:00 KST is 2026-12-28 18:00 EST.
        let instant = date(2026, 12, 29, 8, 0, calendar: seoul)
        let nextSeoul = s.next(after: instant, calendar: seoul)!
        let nextNY = s.next(after: instant, calendar: ny)!

        XCTAssertEqual(nextSeoul, date(2026, 12, 29, 9, 0, calendar: seoul))
        XCTAssertEqual(nextNY, date(2026, 12, 29, 9, 0, calendar: ny))
        // 14 hours apart in winter (UTC+9 vs UTC-5).
        XCTAssertEqual(nextNY.timeIntervalSince(nextSeoul), 14 * 3600, accuracy: 0.001)
    }

    func testIntervalNextAddsMinutesAfterReference() {
        let cal = makeCalendar(timeZone: "Asia/Seoul")
        let s = RoutineSchedule.interval(minutes: 150)
        let finished = date(2026, 12, 29, 10, 15, calendar: cal)

        XCTAssertEqual(s.next(after: finished, calendar: cal), finished.addingTimeInterval(150 * 60))
    }

    // MARK: - Codable & validation

    func testCodableRoundTripAllTypes() throws {
        let schedules: [RoutineSchedule] = [
            .daily(time: ClockTime(hour: 9, minute: 0)!),
            .everyDays(3, anchor: CalendarDay(year: 2026, month: 12, day: 29)!, time: ClockTime(hour: 9, minute: 0)!),
            .weekly(weekday: 2, time: ClockTime(hour: 9, minute: 0)!),
            .monthly(day: 31, time: ClockTime(hour: 9, minute: 0)!),
            .yearly(month: 2, day: 29, time: ClockTime(hour: 9, minute: 0)!),
            .interval(minutes: 150),
        ]
        for original in schedules {
            let data = try JSONEncoder().encode(original)
            let decoded = try JSONDecoder().decode(RoutineSchedule.self, from: data)
            XCTAssertEqual(decoded, original)
        }
    }

    func testInvalidScheduleJSONFailsDecodingButManifestFallsBackToNil() throws {
        let invalidJSONs = [
            #"{"type":"calendar","unit":"day","every":1,"time":"25:00"}"#,
            #"{"type":"calendar","unit":"day","every":1,"time":"09:60"}"#,
            #"{"type":"calendar","unit":"day","every":0,"anchor":"2026-12-29","time":"09:00"}"#,
            #"{"type":"calendar","unit":"day","every":3,"time":"09:00"}"#,
            #"{"type":"calendar","unit":"day","every":3,"anchor":"2026-02-29","time":"09:00"}"#,
            #"{"type":"calendar","unit":"week","weekday":0,"time":"09:00"}"#,
            #"{"type":"calendar","unit":"week","weekday":8,"time":"09:00"}"#,
            #"{"type":"calendar","unit":"month","day":0,"time":"09:00"}"#,
            #"{"type":"calendar","unit":"month","day":32,"time":"09:00"}"#,
            #"{"type":"calendar","unit":"year","month":2,"day":30,"time":"09:00"}"#,
            #"{"type":"calendar","unit":"year","month":13,"day":1,"time":"09:00"}"#,
            #"{"type":"interval","minutes":0}"#,
            #"{"type":"interval","minutes":-10}"#,
            #"{"type":"cron","expr":"* * * * *"}"#,
        ]
        for json in invalidJSONs {
            XCTAssertThrowsError(try JSONDecoder().decode(RoutineSchedule.self, from: Data(json.utf8)), json)

            let manifestJSON = #"{"name":"r","runner":"bash","entry":"main.sh","schedule":\#(json)}"#
            let manifest = try JSONDecoder().decode(ActionManifest.self, from: Data(manifestJSON.utf8))
            XCTAssertNil(manifest.schedule, "Manifest should load with schedule == nil for \(json)")
        }
    }

    func testNonGregorianBuddhistCalendarMatchesGregorian() {
        let gregorian = makeCalendar(timeZone: "Asia/Seoul")
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = TimeZone(identifier: "Asia/Seoul")!

        let anchor = CalendarDay(year: 2026, month: 12, day: 29)!
        let every3 = RoutineSchedule.everyDays(3, anchor: anchor, time: ClockTime(hour: 9, minute: 0)!)
        let after = date(2026, 12, 29, 9, 0, calendar: gregorian)
        XCTAssertEqual(
            every3.next(after: after, calendar: buddhist),
            date(2027, 1, 1, 9, 0, calendar: gregorian)
        )

        let leap = RoutineSchedule.yearly(month: 2, day: 29, time: ClockTime(hour: 9, minute: 0)!)
        let beforeLeap = date(2024, 2, 29, 8, 0, calendar: gregorian)
        XCTAssertEqual(
            leap.next(after: beforeLeap, calendar: buddhist),
            date(2024, 2, 29, 9, 0, calendar: gregorian)
        )
    }

    // MARK: - Display summaries (English & Korean)

    func testSummariesEnglishAndKorean() {
        let before = AppLanguage.current
        defer { AppLanguage.current = before }

        let cases: [(RoutineSchedule, String, String)] = [
            (.daily(time: ClockTime(hour: 9, minute: 0)!),
             "Every day at 09:00", "매일 09:00"),
            (.everyDays(3, anchor: CalendarDay(year: 2026, month: 12, day: 29)!, time: ClockTime(hour: 9, minute: 0)!),
             "Every 3 days at 09:00", "3일마다 09:00"),
            (.weekly(weekday: 2, time: ClockTime(hour: 9, minute: 0)!),
             "Every Monday at 09:00", "매주 월요일 09:00"),
            (.monthly(day: 31, time: ClockTime(hour: 9, minute: 0)!),
             "Monthly on day 31 at 09:00", "매월 31일 09:00"),
            (.yearly(month: 2, day: 29, time: ClockTime(hour: 9, minute: 0)!),
             "Every year on Feb 29 at 09:00", "매년 2월 29일 09:00"),
            (.interval(minutes: 150),
             "2 h 30 min after the last run", "마지막 실행 후 2시간 30분"),
        ]

        AppLanguage.current = .english
        for (schedule, expectedEN, _) in cases {
            XCTAssertEqual(schedule.summary, expectedEN)
        }

        AppLanguage.current = .korean
        for (schedule, _, expectedKO) in cases {
            XCTAssertEqual(schedule.summary, expectedKO)
        }
    }
}

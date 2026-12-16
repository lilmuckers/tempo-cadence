import Foundation
import Testing
@testable import TempoCore

struct QuickAddParserTests {
    let gb = QuickAddParser(calendar: Fixture.calendar, locale: Locale(identifier: "en_GB"))
    let us = QuickAddParser(calendar: Fixture.calendar, locale: Locale(identifier: "en_US"))

    func parse(_ s: String) -> QuickAddResult { gb.parse(s, now: Fixture.now) }

    @Test func plainTitle() {
        let r = parse("Buy milk")
        #expect(r.title == "Buy milk")
        #expect(r.due == nil && r.priority == nil && r.areaName == nil && r.recurrence == nil)
    }

    @Test func todayTomorrow() {
        #expect(parse("Call Sam today").due == .day(Fixture.today))
        #expect(parse("Call Sam tomorrow").due == .day(Fixture.day(1)))
        #expect(parse("Call Sam tomorrow").title == "Call Sam")
    }

    @Test func weekdayIsNextOccurrence() {
        // Wednesday today: "friday" is in 2 days, "wednesday" a week on, "on mon" drops the "on".
        #expect(parse("Report friday").due == .day(Fixture.day(2)))
        #expect(parse("Report wednesday").due == .day(Fixture.day(7)))
        let r = parse("Report on mon")
        #expect(r.due == .day(Fixture.day(5)))
        #expect(r.title == "Report")
    }

    @Test func nextWeekIsMondayAfterThisWeek() {
        #expect(parse("Plan Q1 next week").due == .day(DayDate(year: 2026, month: 12, day: 21)))
    }

    @Test func numericDatesFollowLocale() {
        #expect(parse("Renew 12/1").due == .day(DayDate(year: 2027, month: 1, day: 12)))
        #expect(us.parse("Renew 12/1", now: Fixture.now).due == .day(DayDate(year: 2026, month: 12, day: 1).adding(days: 365, calendar: Fixture.calendar)))
        #expect(parse("Renew 31/2").due == nil)
        #expect(parse("Renew 20/12/27").due == .day(DayDate(year: 2027, month: 12, day: 20)))
    }

    @Test func priorityAndArea() {
        let r = parse("Fix login !1 #Travelodge")
        #expect(r.title == "Fix login")
        #expect(r.priority == .p1)
        #expect(r.areaName == "Travelodge")
        #expect(parse("Wow !4").priority == nil)
    }

    @Test func recurrence() {
        let r = parse("Timesheet every Friday !2")
        #expect(r.title == "Timesheet")
        #expect(r.recurrence == .weekly([6]))
        #expect(r.due == .day(Fixture.day(2)))
        #expect(parse("Stand-up notes every day").recurrence == .daily)
        #expect(parse("Water plants every mon").recurrence == .weekly([2]))
    }
}

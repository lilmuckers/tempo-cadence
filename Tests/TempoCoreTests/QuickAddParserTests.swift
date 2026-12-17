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

    func at(_ day: DayDate, _ h: Int, _ m: Int = 0) -> Due {
        .time(Fixture.calendar.date(bySettingHour: h, minute: m, second: 0, of: day.start(in: Fixture.calendar))!)
    }

    @Test func timeWithDate() {
        let r = parse("Call Sam friday 3pm !1 #Clients")
        #expect(r.title == "Call Sam")
        #expect(r.due == at(Fixture.day(2), 15))
        #expect(r.priority == .p1 && r.areaName == "Clients")
        #expect(parse("Call Sam at 3:30pm tomorrow").due == at(Fixture.day(1), 15, 30))
        #expect(parse("Call Sam tomorrow at 9 am").due == at(Fixture.day(1), 9))
        #expect(parse("Call Sam tomorrow at 9 am").title == "Call Sam")
        #expect(parse("Standup tmr 15:00").due == at(Fixture.day(1), 15))
        #expect(parse("Lunch tomorrow noon").due == at(Fixture.day(1), 12))
        #expect(parse("Late call friday 12am").due == at(Fixture.day(2), 0))
    }

    @Test func timeAloneIsNextOccurrence() {
        // It's 09:00: 3pm is later today, 8am has passed so it's tomorrow.
        #expect(parse("Call Sam 3pm").due == at(Fixture.today, 15))
        #expect(parse("Call Sam 8am").due == at(Fixture.day(1), 8))
    }

    @Test func notTimes() {
        #expect(parse("Buy 3 apples").due == nil)
        #expect(parse("Buy 3 apples").title == "Buy 3 apples")
        #expect(parse("Room 25:00").due == nil)
        #expect(parse("Book 13pm").due == nil)
        #expect(parse("Meet at the cafe").title == "Meet at the cafe")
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

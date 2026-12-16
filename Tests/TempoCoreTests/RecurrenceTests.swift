import Foundation
import Testing
@testable import TempoCore

struct RecurrenceTests {
    let cal = Fixture.calendar

    @Test func next() {
        #expect(Recurrence.daily.next(after: Fixture.today, calendar: cal) == Fixture.day(1))
        #expect(Recurrence.weekly([6]).next(after: Fixture.today, calendar: cal) == Fixture.day(2))
        #expect(Recurrence.weekly([4]).next(after: Fixture.today, calendar: cal) == Fixture.day(7))
        #expect(Recurrence.monthly(31).next(after: DayDate(year: 2027, month: 1, day: 31), calendar: cal) == DayDate(year: 2027, month: 2, day: 28))
        #expect(Recurrence.monthly(15).next(after: Fixture.today, calendar: cal) == DayDate(year: 2027, month: 1, day: 15))
    }

    @Test func textRoundTrip() {
        for r in [Recurrence.daily, .weekly([2, 6]), .monthly(15)] {
            #expect(Recurrence(string: r.description) == r)
        }
        #expect(Recurrence.weekly([2, 6]).description == "weekly:mon,fri")
        #expect(Recurrence(string: "weekly:") == nil)
    }
}

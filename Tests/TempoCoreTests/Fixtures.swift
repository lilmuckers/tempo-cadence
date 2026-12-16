import Foundation
@testable import TempoCore

/// A fixed calendar and clock: Wednesday 16 Dec 2026, 09:00 UTC.
enum Fixture {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.locale = Locale(identifier: "en_GB")
        c.firstWeekday = 2
        return c
    }()
    static let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 9))!
    static let today = DayDate(year: 2026, month: 12, day: 16)

    static func day(_ offset: Int) -> DayDate { today.adding(days: offset, calendar: calendar) }
}

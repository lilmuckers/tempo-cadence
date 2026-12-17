import Foundation

/// What Quick Add understood from one line of text.
public struct QuickAddResult: Hashable, Sendable {
    public var title: String
    public var due: Due?
    public var priority: Priority?
    /// The `#name` given, as typed (matched to an Area by the caller).
    public var areaName: String?
    public var recurrence: Recurrence?
}

/// Rule-based Quick Add parsing; needs no AI.
///
/// - dates: today, tomorrow, weekday names, 12/1, next week
/// - times: 3pm, 3:30pm, 3 pm, 15:00, noon (optionally after "at"); a time with no date is today,
///   or tomorrow if that time has already passed
/// - priority: `!1` to `!3`
/// - area: `#name`
/// - recurrence: "every mon", "every Friday", "every day", "every month"
///
/// Recognised phrases are removed from the title. Numeric dates follow the locale's day/month order.
public struct QuickAddParser: Sendable {
    public var calendar: Calendar
    public var locale: Locale

    public init(calendar: Calendar = .current, locale: Locale = .current) {
        self.calendar = calendar
        self.locale = locale
    }

    public func parse(_ text: String, now: Date = Date()) -> QuickAddResult {
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var result = QuickAddResult(title: "")
        let today = DayDate(now, calendar: calendar)

        // Single tokens: !1, #area
        words.removeAll { word in
            if result.priority == nil, word.count == 2, word.first == "!", let n = Int(word.dropFirst()), let p = Priority(rawValue: n) {
                result.priority = p
                return true
            }
            if result.areaName == nil, word.count > 1, word.first == "#" {
                result.areaName = String(word.dropFirst())
                return true
            }
            return false
        }

        // Phrases, scanning left to right.
        var time: (hour: Int, minute: Int)?
        var i = 0
        while i < words.count {
            let w = Self.normalised(words[i])
            let next = i + 1 < words.count ? Self.normalised(words[i + 1]) : nil

            if result.recurrence == nil, w == "every", let next {
                if let r = recurrence(next) {
                    result.recurrence = r
                    if result.due == nil, case .weekly(let days) = r, let first = days.min() {
                        result.due = .day(nextWeekday(first, after: today, includingToday: true))
                    } else if result.due == nil, r == .daily {
                        result.due = .day(today)
                    }
                    words.removeSubrange(i...(i + 1))
                    continue
                }
            }
            if time == nil {
                // "3pm", "15:00", "noon"; or "3 pm" over two words. A preceding "at" goes too.
                var parsed = Self.timeOfDay(w)
                var last = i
                if parsed == nil, let next, next == "am" || next == "pm" {
                    parsed = Self.timeOfDay(w + next)
                    last = i + 1
                }
                if let parsed {
                    time = parsed
                    let from = i > 0 && Self.normalised(words[i - 1]) == "at" ? i - 1 : i
                    words.removeSubrange(from...last); i = from; continue
                }
            }
            if result.due == nil {
                if w == "today" || w == "tod" {
                    result.due = .day(today); words.remove(at: i); continue
                }
                if w == "tomorrow" || w == "tmr" || w == "tmrw" {
                    result.due = .day(today.adding(days: 1, calendar: calendar)); words.remove(at: i); continue
                }
                if w == "next", next == "week" {
                    // The Monday after this week.
                    result.due = .day(nextWeekday(2, after: today, includingToday: false, skipThisWeek: true))
                    words.removeSubrange(i...(i + 1)); continue
                }
                if let wd = Self.weekday(w) {
                    // "on friday" drops the "on" too.
                    result.due = .day(nextWeekday(wd, after: today, includingToday: false))
                    let from = i > 0 && Self.normalised(words[i - 1]) == "on" ? i - 1 : i
                    words.removeSubrange(from...i); i = from; continue
                }
                if let day = numericDate(w, today: today) {
                    result.due = .day(day)
                    let from = i > 0 && Self.normalised(words[i - 1]) == "on" ? i - 1 : i
                    words.removeSubrange(from...i); i = from; continue
                }
            }
            i += 1
        }

        if let time {
            var day: DayDate
            if case .day(let d) = result.due {
                day = d
            } else {
                day = today
                if let at = Self.date(day, time, calendar), at <= now { day = today.adding(days: 1, calendar: calendar) }
            }
            if let at = Self.date(day, time, calendar) { result.due = .time(at) }
        }

        result.title = words.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return result
    }

    // MARK: Pieces

    private static func date(_ day: DayDate, _ time: (hour: Int, minute: Int), _ calendar: Calendar) -> Date? {
        calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day.start(in: calendar))
    }

    /// "3pm", "3:30pm", "3:30 p.m." (joined), "15:00", "noon". A bare number isn't a time.
    static func timeOfDay(_ w: String) -> (hour: Int, minute: Int)? {
        var s = w.lowercased().replacingOccurrences(of: ".", with: "")
        if s == "noon" || s == "midday" { return (12, 0) }
        var meridiem: String?
        for suffix in ["am", "pm", "a", "p"] where s.hasSuffix(suffix) && s.count > suffix.count {
            meridiem = String(suffix.prefix(1))
            s.removeLast(suffix.count)
            break
        }
        let parts = s.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count <= 2, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              let hour = Int(parts[0]), parts[0].count <= 2 else { return nil }
        var minute = 0
        if parts.count == 2 {
            guard parts[1].count == 2, let m = Int(parts[1]), m < 60 else { return nil }
            minute = m
        }
        if let meridiem {
            guard (1...12).contains(hour) else { return nil }
            return (meridiem == "p" ? (hour % 12) + 12 : hour % 12, minute)
        }
        // 24-hour times need the colon.
        guard parts.count == 2, (0...23).contains(hour) else { return nil }
        return (hour, minute)
    }

    private static func normalised(_ word: String) -> String {
        word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",.;:"))
    }

    static let weekdayNames: [[String]] = [
        ["sunday", "sun"], ["monday", "mon"], ["tuesday", "tue", "tues"], ["wednesday", "wed"],
        ["thursday", "thu", "thur", "thurs"], ["friday", "fri"], ["saturday", "sat"],
    ]

    /// 1 = Sunday … 7 = Saturday.
    static func weekday(_ w: String) -> Int? {
        weekdayNames.firstIndex { $0.contains(w) }.map { $0 + 1 }
    }

    private func recurrence(_ w: String) -> Recurrence? {
        if w == "day" || w == "daily" { return .daily }
        if w == "weekday" || w == "weekdays" { return .weekly([2, 3, 4, 5, 6]) }
        if let wd = Self.weekday(w) { return .weekly([wd]) }
        if w == "month" { return .monthly(calendar.component(.day, from: Date())) }
        return nil
    }

    private func nextWeekday(_ weekday: Int, after day: DayDate, includingToday: Bool, skipThisWeek: Bool = false) -> DayDate {
        let start = includingToday ? 0 : 1
        for offset in start...(skipThisWeek ? 13 : 7) {
            let candidate = day.adding(days: offset, calendar: calendar)
            guard calendar.component(.weekday, from: candidate.start(in: calendar)) == weekday else { continue }
            if skipThisWeek, calendar.isDate(candidate.start(in: calendar), equalTo: day.start(in: calendar), toGranularity: .weekOfYear) {
                continue
            }
            return candidate
        }
        return day.adding(days: 7, calendar: calendar)
    }

    /// `12/1` or `12/1/27`: day/month or month/day per the locale. The next such date, this year or next.
    private func numericDate(_ w: String, today: DayDate) -> DayDate? {
        let parts = w.split(separator: "/").map(String.init)
        guard (2...3).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        let a = Int(parts[0])!, b = Int(parts[1])!
        let (day, month) = monthFirst ? (b, a) : (a, b)
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        if parts.count == 3, var year = Int(parts[2]) {
            if year < 100 { year += 2000 }
            return valid(DayDate(year: year, month: month, day: day))
        }
        guard let thisYear = valid(DayDate(year: today.year, month: month, day: day)) else { return nil }
        return thisYear >= today ? thisYear : valid(DayDate(year: today.year + 1, month: month, day: day))
    }

    private func valid(_ d: DayDate) -> DayDate? {
        DayDate(d.start(in: calendar), calendar: calendar) == d ? d : nil
    }

    /// Whether the locale writes the month before the day (en_US) or after (en_GB).
    private var monthFirst: Bool {
        let format = DateFormatter.dateFormat(fromTemplate: "dM", options: 0, locale: locale) ?? "d/M"
        guard let m = format.firstIndex(of: "M"), let d = format.firstIndex(of: "d") else { return false }
        return m < d
    }
}

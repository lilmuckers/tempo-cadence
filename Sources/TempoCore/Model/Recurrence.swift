import Foundation

/// How a task repeats. Completing a recurring task creates the next occurrence as a new task,
/// so history stays intact and sync never sees one task changing state by itself.
public enum Recurrence: Hashable, Sendable, Codable, CustomStringConvertible {
    case daily
    /// Weekdays the task falls on (1 = Sunday … 7 = Saturday, as in `Calendar`).
    case weekly(Set<Int>)
    /// Day of the month; clamped to the month's last day.
    case monthly(Int)

    /// The first due day after `day`.
    public func next(after day: DayDate, calendar: Calendar = .current) -> DayDate {
        switch self {
        case .daily:
            return day.adding(days: 1, calendar: calendar)
        case .weekly(let weekdays):
            let wanted = weekdays.isEmpty ? [calendar.component(.weekday, from: day.start(in: calendar))] : weekdays
            for offset in 1...7 {
                let candidate = day.adding(days: offset, calendar: calendar)
                if wanted.contains(calendar.component(.weekday, from: candidate.start(in: calendar))) { return candidate }
            }
            return day.adding(days: 7, calendar: calendar)
        case .monthly(let dom):
            let start = day.start(in: calendar)
            for monthOffset in 0...1 {
                let month = calendar.date(byAdding: .month, value: monthOffset, to: start)!
                let range = calendar.range(of: .day, in: .month, for: month)!
                var c = calendar.dateComponents([.year, .month], from: month)
                c.day = min(dom, range.upperBound - 1)
                let candidate = DayDate(calendar.date(from: c)!, calendar: calendar)
                if candidate > day { return candidate }
            }
            return day.adding(days: 28, calendar: calendar)
        }
    }

    // MARK: Text form: "daily", "weekly:mon,fri", "monthly:15"

    static let weekdayCodes = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]

    public var description: String {
        switch self {
        case .daily: "daily"
        case .weekly(let days): "weekly:" + days.sorted().map { Self.weekdayCodes[$0 - 1] }.joined(separator: ",")
        case .monthly(let d): "monthly:\(d)"
        }
    }

    /// Human-readable, e.g. "every Friday".
    public var summary: String {
        switch self {
        case .daily: return "every day"
        case .weekly(let days):
            let names = Calendar(identifier: .gregorian).weekdaySymbols
            return "every " + days.sorted().map { names[$0 - 1] }.joined(separator: ", ")
        case .monthly(let d): return "monthly on day \(d)"
        }
    }

    public init?(string s: String) {
        let parts = s.lowercased().split(separator: ":", maxSplits: 1).map(String.init)
        switch parts.first {
        case "daily": self = .daily
        case "weekly":
            let days = (parts.count > 1 ? parts[1] : "").split(separator: ",").compactMap {
                Self.weekdayCodes.firstIndex(of: String($0.prefix(3))).map { $0 + 1 }
            }
            guard !days.isEmpty else { return nil }
            self = .weekly(Set(days))
        case "monthly":
            guard parts.count > 1, let d = Int(parts[1]), (1...31).contains(d) else { return nil }
            self = .monthly(d)
        default: return nil
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let s = try c.decode(String.self)
        guard let r = Recurrence(string: s) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not a recurrence: \(s)")
        }
        self = r
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(description)
    }
}

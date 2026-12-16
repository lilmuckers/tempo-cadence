import Foundation

/// A to-do. Fields follow the plan's data model; those marked *shared* are also written to the
/// FiftyPIFS ledger when the task is linked to Cadence or Reprise.
public struct TempoTask: Identifiable, Hashable, Sendable, Codable {
    /// Minted by whichever app created the task. *Shared.*
    public var id: UUID
    /// *Shared.*
    public var title: String
    /// *Shared.*
    public var status: TaskStatus
    /// A time only when one was given. *Shared.*
    public var due: Due?
    public var areaID: UUID?
    /// Subtasks only, one level deep.
    public var parentID: UUID?
    public var created: Date
    public var completed: Date?
    /// *Shared.*
    public var source: TaskSource
    /// The source's own id for this item. *Shared.*
    public var sourceRef: String?
    /// Forces the task into Incoming. *Shared.*
    public var needsReview: Bool
    /// Waiting in Incoming for Add or Dismiss. Typed tasks never start here.
    public var incoming: Bool
    /// Manual override: sits at the top whatever its score.
    public var pinned: Bool
    /// Explicit priority from `!1`…`!3`.
    public var priority: Priority?
    public var recurrence: Recurrence?
    public var tags: [String]
    /// Namespaced keys: `user.*`, `cadence.*`, `reprise.*`, `mcp.*`. The ledger carries `user.*`
    /// and the owning app's namespace.
    public var meta: [String: String]
    /// `fiftypifs://` links to meetings, digests and so on. *Shared.*
    public var links: [String]
    /// The day the task was committed to in the morning's Today list.
    public var today: DayDate?
    /// The MCP client that created it, for `update_task`'s "only your own tasks" rule.
    public var createdBy: String?

    public init(id: UUID = UUID(), title: String, status: TaskStatus = .open, due: Due? = nil,
                areaID: UUID? = nil, parentID: UUID? = nil, created: Date = Date(), completed: Date? = nil,
                source: TaskSource = .typed, sourceRef: String? = nil, needsReview: Bool = false,
                incoming: Bool = false, pinned: Bool = false, priority: Priority? = nil,
                recurrence: Recurrence? = nil, tags: [String] = [], meta: [String: String] = [:],
                links: [String] = [], today: DayDate? = nil, createdBy: String? = nil) {
        self.id = id
        self.title = title
        self.status = status
        self.due = due
        self.areaID = areaID
        self.parentID = parentID
        self.created = created
        self.completed = completed
        self.source = source
        self.sourceRef = sourceRef
        self.needsReview = needsReview
        self.incoming = incoming
        self.pinned = pinned
        self.priority = priority
        self.recurrence = recurrence
        self.tags = tags
        self.meta = meta
        self.links = links
        self.today = today
        self.createdBy = createdBy
    }

    public var isOpen: Bool { status == .open }
    /// In Incoming: waiting for Add/Dismiss, or flagged for review.
    public var isInIncoming: Bool { isOpen && (incoming || needsReview) }
}

public enum TaskStatus: String, Sendable, Codable, CaseIterable {
    case open, done
    /// Deleted, or gone from its source.
    case dropped
}

public enum TaskSource: String, Sendable, Codable, CaseIterable {
    case typed, cadence, reprise, mcp
}

/// `!1` (highest) to `!3`.
public enum Priority: Int, Sendable, Codable, CaseIterable, Comparable {
    case p1 = 1, p2 = 2, p3 = 3
    public static func < (a: Priority, b: Priority) -> Bool { a.rawValue < b.rawValue }
    public var label: String { "!\(rawValue)" }
}

/// A due date, or a date and time. A time is kept only when one was given.
public enum Due: Hashable, Sendable, Codable, Comparable {
    case day(DayDate)
    case time(Date)

    /// The calendar day it falls on, in `calendar`'s time zone.
    public func day(in calendar: Calendar = .current) -> DayDate {
        switch self {
        case .day(let d): d
        case .time(let t): DayDate(t, calendar: calendar)
        }
    }

    /// The moment it is due: the given time, or the start of the day.
    public func date(in calendar: Calendar = .current) -> Date {
        switch self {
        case .day(let d): d.start(in: calendar)
        case .time(let t): t
        }
    }

    public var hasTime: Bool { if case .time = self { true } else { false } }

    public static func < (a: Due, b: Due) -> Bool { a.date() < b.date() }

    /// `2026-12-18` for a day, ISO 8601 date-time for a time.
    public var stringValue: String {
        switch self {
        case .day(let d): d.stringValue
        case .time(let t): ISO8601DateFormatter().string(from: t)
        }
    }

    public init?(string s: String, calendar: Calendar = .current) {
        if let d = DayDate(string: s) { self = .day(d); return }
        let f = ISO8601DateFormatter()
        if let t = f.date(from: s) { self = .time(t); return }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let t = f.date(from: s) { self = .time(t); return }
        return nil
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let s = try c.decode(String.self)
        guard let due = Due(string: s) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not a date or date-time: \(s)")
        }
        self = due
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(stringValue)
    }
}

/// A calendar day with no time or zone, e.g. 2026-12-18.
public struct DayDate: Hashable, Sendable, Codable, Comparable, CustomStringConvertible {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year!, month: c.month!, day: c.day!)
    }

    public init?(string s: String) {
        let parts = s.split(separator: "-")
        guard parts.count == 3, parts[0].count == 4, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m), (1...31).contains(d) else { return nil }
        self.init(year: y, month: m, day: d)
    }

    public func start(in calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    public func adding(days n: Int, calendar: Calendar = .current) -> DayDate {
        DayDate(calendar.date(byAdding: .day, value: n, to: start(in: calendar))!, calendar: calendar)
    }

    /// Whole days from `self` to `other` (positive when `other` is later).
    public func days(until other: DayDate, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: start(in: calendar), to: other.start(in: calendar)).day ?? 0
    }

    public static func < (a: DayDate, b: DayDate) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }

    public var stringValue: String { String(format: "%04d-%02d-%02d", year, month, day) }
    public var description: String { stringValue }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let s = try c.decode(String.self)
        guard let d = DayDate(string: s) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not a date: \(s)")
        }
        self = d
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(stringValue)
    }
}

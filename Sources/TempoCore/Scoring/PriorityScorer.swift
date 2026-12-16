import Foundation

/// A task's computed priority: 0–100, never stored as truth.
public struct TaskScore: Hashable, Sendable, Codable {
    public struct Part: Hashable, Sendable, Codable {
        public var label: String
        public var points: Int
    }

    public var value: Int
    public var parts: [Part]
    public var urgent: Bool
    public var overdue: Bool

    /// The two biggest parts, e.g. "promised in a meeting; Dev sync at 16:00".
    public var reason: String {
        parts.filter { $0.points > 0 }.sorted { $0.points > $1.points }.prefix(2).map(\.label).joined(separator: "; ")
    }
}

/// The scoring weights. Starting values from the plan, to tune in use.
public struct ScoringWeights: Hashable, Sendable, Codable {
    public var overdue = 45
    public var dueToday = 40
    public var dueTomorrow = 30
    public var dueThisWeek = 20
    public var dueLater = 10
    public var priority1 = 25
    public var priority2 = 12
    public var priority3 = 0
    public var promisedInMeeting = 10
    public var meetingWithin4Hours = 15
    public var meetingWithin24Hours = 8
    /// One point per this many days open…
    public var daysPerAgePoint = 2
    /// …up to this many points.
    public var maxAgePoints = 10
    public var urgentThreshold = 70
    /// Scores this close count as tied.
    public var tieWindow = 3

    public init() {}
}

/// A meeting a task is linked to (from Cadence or Reprise), for the "meeting soon" part.
public struct LinkedMeeting: Hashable, Sendable {
    public var title: String
    public var start: Date
    public init(title: String, start: Date) {
        self.title = title
        self.start = start
    }
}

/// Rule-based priority scoring. AI never changes a score.
public struct PriorityScorer: Sendable {
    public var weights: ScoringWeights
    public var calendar: Calendar

    public init(weights: ScoringWeights = ScoringWeights(), calendar: Calendar = .current) {
        self.weights = weights
        self.calendar = calendar
    }

    public func score(_ task: TempoTask, now: Date = Date(), meeting: LinkedMeeting? = nil) -> TaskScore {
        let w = weights
        var parts: [TaskScore.Part] = []
        var overdue = false

        if let due = task.due {
            let today = DayDate(now, calendar: calendar)
            let dueDay = due.day(in: calendar)
            let days = today.days(until: dueDay, calendar: calendar)
            overdue = due.hasTime ? due.date(in: calendar) < now : days < 0
            if overdue {
                parts.append(.init(label: "overdue", points: w.overdue))
            } else if days == 0 {
                parts.append(.init(label: due.hasTime ? "due today at \(Self.time(due.date(in: calendar)))" : "due today", points: w.dueToday))
            } else if days == 1 {
                parts.append(.init(label: "due tomorrow", points: w.dueTomorrow))
            } else if days <= 7 {
                parts.append(.init(label: "due in \(days) days", points: w.dueThisWeek))
            } else {
                parts.append(.init(label: "due \(dueDay)", points: w.dueLater))
            }
        }

        switch task.priority {
        case .p1: parts.append(.init(label: "priority !1", points: w.priority1))
        case .p2: parts.append(.init(label: "priority !2", points: w.priority2))
        case .p3: parts.append(.init(label: "priority !3", points: w.priority3))
        case nil: break
        }

        if Self.isPromisedInMeeting(task) {
            parts.append(.init(label: "promised in a meeting", points: w.promisedInMeeting))
        }

        if let meeting, meeting.start > now {
            let hours = meeting.start.timeIntervalSince(now) / 3600
            let label = "\(meeting.title) at \(Self.time(meeting.start))"
            if hours <= 4 { parts.append(.init(label: label, points: w.meetingWithin4Hours)) }
            else if hours <= 24 { parts.append(.init(label: label, points: w.meetingWithin24Hours)) }
        }

        let daysOpen = max(0, calendar.dateComponents([.day], from: task.created, to: now).day ?? 0)
        let age = min(w.maxAgePoints, daysOpen / max(1, w.daysPerAgePoint))
        if age > 0 { parts.append(.init(label: "open \(daysOpen) days", points: age)) }

        let value = min(100, parts.reduce(0) { $0 + $1.points })
        return TaskScore(value: value, parts: parts, urgent: overdue || value >= w.urgentThreshold, overdue: overdue)
    }

    /// A Reprise action the user owns.
    public static func isPromisedInMeeting(_ task: TempoTask) -> Bool {
        task.source == .reprise && task.meta["reprise.owner"] == "me"
    }

    /// Pinned first, then by score. Scores within the tie window are ordered by `tieBreak` when
    /// given (AI's order), otherwise oldest first.
    public func order(_ scored: [(task: TempoTask, score: TaskScore)],
                      tieBreak: (([TempoTask]) -> [TempoTask])? = nil) -> [(task: TempoTask, score: TaskScore)] {
        let pinned = scored.filter(\.task.pinned).sorted { $0.task.created < $1.task.created }
        let rest = scored.filter { !$0.task.pinned }.sorted {
            $0.score.value != $1.score.value ? $0.score.value > $1.score.value : $0.task.created < $1.task.created
        }
        var ordered = pinned
        var i = 0
        while i < rest.count {
            var j = i + 1
            while j < rest.count, rest[i].score.value - rest[j].score.value <= weights.tieWindow { j += 1 }
            let group = Array(rest[i..<j])
            if group.count > 1 {
                let tasks = tieBreak?(group.map(\.task)) ?? group.map(\.task).sorted { $0.created < $1.created }
                let byID = Dictionary(uniqueKeysWithValues: group.map { ($0.task.id, $0) })
                ordered += tasks.compactMap { byID[$0.id] }
            } else {
                ordered += group
            }
            i = j
        }
        return ordered
    }

    private static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}

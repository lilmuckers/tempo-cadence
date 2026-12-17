import Foundation

/// A task with its computed score, ready to show.
public struct ScoredTask: Identifiable, Hashable, Sendable {
    public var task: TempoTask
    public var score: TaskScore
    public var subtasks: [TempoTask]
    public var id: UUID { task.id }

    public init(task: TempoTask, score: TaskScore, subtasks: [TempoTask] = []) {
        self.task = task
        self.score = score
        self.subtasks = subtasks
    }
}

/// The lists Tempo shows (sidebar, menu bar, MCP's `list_tasks`), computed from a snapshot of tasks.
public struct TaskLists: Sendable {
    public enum View: String, Sendable, CaseIterable, Codable {
        case today, incoming, upcoming, done, area, all
    }

    public var tasks: [TempoTask]
    public var now: Date
    public var scorer: PriorityScorer
    /// Linked meetings by task id, from Cadence/Reprise (empty until those integrations land).
    public var meetings: [UUID: LinkedMeeting]
    /// The last day the user pressed Start the day.
    public var dayStarted: DayDate?

    public init(tasks: [TempoTask], now: Date = Date(), scorer: PriorityScorer = PriorityScorer(),
                meetings: [UUID: LinkedMeeting] = [:], dayStarted: DayDate? = nil) {
        self.tasks = tasks
        self.now = now
        self.scorer = scorer
        self.meetings = meetings
        self.dayStarted = dayStarted
    }

    /// Whether the user has started today (so Today is their committed list, not the proposal).
    public var hasStartedToday: Bool { dayStarted == todayDay }

    private var calendar: Calendar { scorer.calendar }
    private var todayDay: DayDate { DayDate(now, calendar: calendar) }

    /// Top-level open tasks on the list (not in Incoming), scored and ordered, with their subtasks.
    public func list(_ view: View, area: UUID? = nil) -> [ScoredTask] {
        switch view {
        case .today: return today()
        case .incoming: return ordered(topLevel.filter(\.isInIncoming))
        case .upcoming:
            // By due date, then score.
            return ordered(onList.filter { $0.due != nil }).sorted {
                $0.task.due! != $1.task.due! ? $0.task.due! < $1.task.due! : $0.score.value > $1.score.value
            }
        case .done: return doneToday()
        case .area: return ordered(onList.filter { $0.areaID == area })
        case .all: return ordered(onList)
        }
    }

    /// The open tasks on Today: the committed list once the day has started, otherwise the proposal.
    public func today() -> [ScoredTask] {
        hasStartedToday ? ordered(onList.filter { $0.today == todayDay }) : proposedToday()
    }

    /// After Start the day: tasks that would now be proposed but aren't on the committed list
    /// ("N added since morning"). They don't count towards the menu bar number.
    public func addedSinceMorning() -> [ScoredTask] {
        guard hasStartedToday else { return [] }
        return proposedToday().filter { $0.task.today != todayDay }
    }

    /// Today's progress: committed tasks done out of committed tasks once started; before that,
    /// tasks done today out of those plus the proposal.
    public var todayProgress: (done: Int, total: Int) {
        if hasStartedToday {
            let committed = topLevel.filter { $0.today == todayDay }
            return (committed.filter { $0.status == .done }.count, committed.count)
        }
        let done = doneToday().count
        return (done, done + proposedToday().count)
    }

    /// The morning proposal: everything due today (or overdue), plus open tasks above the urgent threshold.
    public func proposedToday() -> [ScoredTask] {
        ordered(onList).filter { scored in
            if let due = scored.task.due, due.day(in: calendar) <= todayDay { return true }
            return scored.score.urgent || scored.task.pinned
        }
    }

    /// Tasks ticked off today (each one can be un-ticked).
    public func doneToday() -> [ScoredTask] {
        topLevel.filter { $0.status == .done && $0.completed.map { calendar.isDate($0, inSameDayAs: now) } == true }
            .sorted { ($0.completed ?? .distantPast) > ($1.completed ?? .distantPast) }
            .map { ScoredTask(task: $0, score: score($0), subtasks: subtasks(of: $0.id)) }
    }

    /// The menu bar number: urgent tasks left in today's list.
    public var urgentCount: Int { today().filter { $0.score.urgent && $0.task.isOpen }.count }

    /// Snare's mood from the urgent count.
    public var mood: SnareMood { SnareMood(urgentCount: urgentCount) }

    // MARK: Helpers

    private var topLevel: [TempoTask] { tasks.filter { $0.parentID == nil && $0.status != .dropped } }
    private var onList: [TempoTask] { topLevel.filter { $0.isOpen && !$0.isInIncoming } }

    private func subtasks(of id: UUID) -> [TempoTask] {
        tasks.filter { $0.parentID == id && $0.status != .dropped }.sorted { $0.created < $1.created }
    }

    private func score(_ task: TempoTask) -> TaskScore {
        scorer.score(task, now: now, meeting: meetings[task.id])
    }

    private func ordered(_ list: [TempoTask]) -> [ScoredTask] {
        scorer.order(list.map { ($0, score($0)) }).map { ScoredTask(task: $0.task, score: $0.score, subtasks: subtasks(of: $0.task.id)) }
    }
}

/// Snare's face in the menu bar: worried at 3+ urgent tasks, calm at 1–2, grinning at none.
public enum SnareMood: String, Sendable {
    case worried, calm, grin

    public init(urgentCount: Int) {
        self = urgentCount >= 3 ? .worried : urgentCount > 0 ? .calm : .grin
    }
}

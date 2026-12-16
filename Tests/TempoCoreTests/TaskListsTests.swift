import Foundation
import Testing
@testable import TempoCore

struct TaskListsTests {
    func lists(_ tasks: [TempoTask]) -> TaskLists {
        TaskLists(tasks: tasks, now: Fixture.now, scorer: PriorityScorer(calendar: Fixture.calendar))
    }

    @Test func todayProposalAndIncoming() {
        let dueToday = TempoTask(title: "due today", due: .day(Fixture.today), created: Fixture.now)
        let urgent = TempoTask(title: "urgent", due: .day(Fixture.day(1)), created: Fixture.now, priority: .p1, meta: [:]) // 55, not urgent
        let overdue = TempoTask(title: "overdue", due: .day(Fixture.day(-1)), created: Fixture.now)
        let later = TempoTask(title: "later", due: .day(Fixture.day(20)), created: Fixture.now)
        let incoming = TempoTask(title: "in", due: .day(Fixture.today), created: Fixture.now, source: .mcp, incoming: true)
        let l = lists([dueToday, urgent, overdue, later, incoming])
        #expect(Set(l.today().map(\.task.title)) == ["due today", "overdue"])
        #expect(l.list(.incoming).map(\.task.title) == ["in"])
        #expect(l.urgentCount == 1)
        #expect(l.mood == .calm)
        #expect(l.list(.upcoming).map(\.task.title) == ["overdue", "due today", "urgent", "later"])
    }

    @Test func committedTodayWinsOnceStarted() {
        var a = TempoTask(title: "a", created: Fixture.now)
        a.today = Fixture.today
        let b = TempoTask(title: "b", due: .day(Fixture.today), created: Fixture.now)
        var l = lists([a, b])
        #expect(l.today().map(\.task.title) == ["b"])          // not started: the proposal
        l.dayStarted = Fixture.today
        #expect(l.today().map(\.task.title) == ["a"])
        #expect(l.addedSinceMorning().map(\.task.title) == ["b"])
        #expect(l.todayProgress.total == 1)
        l.dayStarted = Fixture.day(-1)                           // yesterday's start doesn't count
        #expect(!l.hasStartedToday)
    }

    @Test func startedEmptyDayStaysEmptyAndCalm() {
        let overdue = TempoTask(title: "overdue", due: .day(Fixture.day(-1)), created: Fixture.now)
        var l = lists([overdue])
        l.dayStarted = Fixture.today
        #expect(l.today().isEmpty)
        #expect(l.urgentCount == 0)
        #expect(l.addedSinceMorning().count == 1)
    }

    @Test func progressCountsCommittedDone() {
        var a = TempoTask(title: "a", status: .done, created: Fixture.now, completed: Fixture.now)
        a.today = Fixture.today
        var b = TempoTask(title: "b", created: Fixture.now)
        b.today = Fixture.today
        var l = lists([a, b])
        l.dayStarted = Fixture.today
        #expect(l.todayProgress == (1, 2))
    }

    @Test func moods() {
        #expect(SnareMood(urgentCount: 0) == .grin)
        #expect(SnareMood(urgentCount: 2) == .calm)
        #expect(SnareMood(urgentCount: 3) == .worried)
    }
}

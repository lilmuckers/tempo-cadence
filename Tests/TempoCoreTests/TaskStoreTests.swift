import Foundation
import Testing
@testable import TempoCore

struct TaskStoreTests {
    func store() throws -> TaskStore { try TaskStore.inMemory(calendar: Fixture.calendar) }

    @Test func addReadRoundTripsEveryField() async throws {
        let s = try store()
        let area = try await s.save(Area(name: "Travelodge", color: "#FF9500", rules: [.attendeeDomain("travelodge.co.uk")]))
        let t = TempoTask(title: "  Send notes ", due: .time(Fixture.now), areaID: area.id, created: Fixture.now,
                          source: .reprise, sourceRef: "m1#a2", needsReview: true, pinned: true, priority: .p2,
                          recurrence: .weekly([6]), tags: ["x"], meta: ["reprise.owner": "me"],
                          links: ["fiftypifs://reprise/meeting/m1"], today: Fixture.today, createdBy: "claude")
        try await s.add(t)
        var expected = t
        expected.title = "Send notes"
        let read = try #require(try await s.task(t.id))
        #expect(read == expected)
        #expect(try await s.task(source: .reprise, ref: "m1#a2")?.id == t.id)
        #expect(try await s.areas() == [area])
    }

    @Test func emptyTitleIsRefused() async throws {
        await #expect(throws: TaskStore.StoreError.emptyTitle) { try await store().add(TempoTask(title: "  ")) }
    }

    @Test func subtasksAreOneLevelDeep() async throws {
        let s = try store()
        let parent = try await s.add(TempoTask(title: "Parent"))
        let child = try await s.add(TempoTask(title: "Child", parentID: parent.id))
        await #expect(throws: TaskStore.StoreError.subtaskTooDeep) { try await s.add(TempoTask(title: "Grandchild", parentID: child.id)) }
        try await s.update(parent.id, TaskChange(subtasks: ["Second"]))
        #expect(try await s.subtasks(of: parent.id).map(\.title) == ["Child", "Second"])
        try await s.drop(parent.id)
        #expect(try await s.tasks().isEmpty)
    }

    @Test func completingRecurringTaskCreatesNextAndUntickRemovesIt() async throws {
        let s = try store()
        let t = try await s.add(TempoTask(title: "Timesheet", due: .day(Fixture.day(2)), recurrence: .weekly([6])))
        let (done, next) = try await s.setDone(t.id, true, now: Fixture.now)
        #expect(done.status == .done && done.completed == Fixture.now)
        let n = try #require(next)
        #expect(n.due == .day(Fixture.day(9)))
        #expect(n.status == .open && n.id != t.id)

        let (undone, _) = try await s.setDone(t.id, false, now: Fixture.now)
        #expect(undone.status == .open && undone.completed == nil)
        #expect(try await s.task(n.id)?.status == .dropped)
    }

    @Test func importsUpsertBySourceRefAndKeepUserChanges() async throws {
        let s = try store()
        let first = try await s.upsertImported(TempoTask(title: "Draft", source: .reprise, sourceRef: "a1", meta: ["reprise.v": "1"]), autoAccept: false)
        #expect(first.isInIncoming)
        try await s.update(first.id, TaskChange(priority: .p1, meta: ["user.note": "mine"]))
        let again = try await s.upsertImported(TempoTask(title: "Draft v2", source: .reprise, sourceRef: "a1", meta: ["reprise.v": "2"]), autoAccept: true)
        #expect(again.id == first.id)
        #expect(again.title == "Draft v2")
        #expect(again.priority == .p1)
        #expect(again.meta == ["reprise.v": "2", "user.note": "mine"])
        #expect(try await s.tasks().count == 1)
    }

    @Test func suggestionsApplyAndDismiss() async throws {
        let s = try store()
        let t = try await s.add(TempoTask(title: "Sort out the thing"))
        let sug = try await s.add(Suggestion(taskID: t.id, change: TaskChange(title: "Email Dev the budget", subtasks: ["Find numbers"]), reason: "clearer", from: "AI"))
        #expect(try await s.suggestions().count == 1)
        let applied = try await s.apply(suggestion: sug.id)
        #expect(applied.title == "Email Dev the budget")
        #expect(try await s.subtasks(of: t.id).map(\.title) == ["Find numbers"])
        #expect(try await s.suggestions().isEmpty)
    }

    @Test func changesStreamFires() async throws {
        let s = try store()
        let stream = await s.changes()
        var it = stream.makeAsyncIterator()
        _ = await it.next() // initial
        try await s.add(TempoTask(title: "x"))
        #expect(await it.next() != nil)
    }

    @Test func startDayCommitsAndRecords() async throws {
        let s = try store()
        let a = try await s.add(TempoTask(title: "a"))
        let b = try await s.add(TempoTask(title: "b"))
        #expect(try await s.dayStarted() == nil)
        try await s.startDay([a.id], day: Fixture.today)
        #expect(try await s.dayStarted() == Fixture.today)
        #expect(try await s.task(a.id)?.today == Fixture.today)
        #expect(try await s.task(b.id)?.today == nil)
        try await s.setOnToday(b.id, true, day: Fixture.today)
        try await s.startDay([b.id], day: Fixture.today) // restarting replaces the list
        #expect(try await s.task(a.id)?.today == nil)
        try await s.setSetting("x", "1")
        #expect(try await s.setting("x") == "1")
        try await s.setSetting("x", nil)
        #expect(try await s.setting("x") == nil)
    }

    @Test func persistsAcrossReopen() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tempo-\(UUID()).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        let id = try await TaskStore(url: url).add(TempoTask(title: "Keep me")).id
        #expect(try await TaskStore(url: url).task(id)?.title == "Keep me")
    }
}

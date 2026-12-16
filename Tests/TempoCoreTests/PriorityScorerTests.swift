import Foundation
import Testing
@testable import TempoCore

struct PriorityScorerTests {
    let scorer = PriorityScorer(calendar: Fixture.calendar)

    func task(due: Due? = nil, priority: Priority? = nil, ageDays: Int = 0, source: TaskSource = .typed,
              meta: [String: String] = [:], pinned: Bool = false) -> TempoTask {
        TempoTask(title: "t", due: due, created: Fixture.now.addingTimeInterval(-Double(ageDays) * 86_400),
                  source: source, pinned: pinned, priority: priority, meta: meta)
    }

    func score(_ t: TempoTask, meeting: LinkedMeeting? = nil) -> TaskScore { scorer.score(t, now: Fixture.now, meeting: meeting) }

    @Test func dueParts() {
        #expect(score(task(due: .day(Fixture.day(-1)))).value == 45)
        #expect(score(task(due: .day(Fixture.day(0)))).value == 40)
        #expect(score(task(due: .day(Fixture.day(1)))).value == 30)
        #expect(score(task(due: .day(Fixture.day(6)))).value == 20)
        #expect(score(task(due: .day(Fixture.day(30)))).value == 10)
        #expect(score(task()).value == 0)
    }

    @Test func timedDueIsOverdueOnceThePastTime() {
        let earlier = score(task(due: .time(Fixture.now.addingTimeInterval(-60))))
        #expect(earlier.overdue && earlier.urgent)
        let later = score(task(due: .time(Fixture.now.addingTimeInterval(3600))))
        #expect(!later.overdue && later.value == 40)
    }

    @Test func overdueIsUrgentWhateverTheScore() {
        let s = score(task(due: .day(Fixture.day(-1))))
        #expect(s.value < 70 && s.urgent)
    }

    @Test func sumIsCappedAndReasonNamesTopTwo() {
        let meeting = LinkedMeeting(title: "Dev sync", start: Fixture.now.addingTimeInterval(2 * 3600))
        let s = score(task(due: .day(Fixture.day(-2)), priority: .p1, ageDays: 40, source: .reprise, meta: ["reprise.owner": "me"]), meeting: meeting)
        // 45 + 25 + 10 + 15 + 10 = 105 → 100
        #expect(s.value == 100)
        #expect(s.urgent)
        #expect(s.reason.hasPrefix("overdue; priority !1"))
    }

    @Test func ageIsOnePointPerTwoDaysUpToTen() {
        #expect(score(task(ageDays: 7)).value == 3)
        #expect(score(task(ageDays: 100)).value == 10)
    }

    @Test func meetingWindows() {
        let soon = LinkedMeeting(title: "A", start: Fixture.now.addingTimeInterval(3 * 3600))
        let later = LinkedMeeting(title: "B", start: Fixture.now.addingTimeInterval(20 * 3600))
        let past = LinkedMeeting(title: "C", start: Fixture.now.addingTimeInterval(-3600))
        #expect(score(task(), meeting: soon).value == 15)
        #expect(score(task(), meeting: later).value == 8)
        #expect(score(task(), meeting: past).value == 0)
    }

    @Test func orderPinnedFirstThenScoreTiesOldestFirst() {
        let pinned = task(pinned: true)
        let high = task(due: .day(Fixture.day(0)))                    // 40
        let tieNew = task(due: .day(Fixture.day(1)), ageDays: 0)      // 30
        let tieOld = task(due: .day(Fixture.day(6)), priority: .p3, ageDays: 20) // 20 + 10 = 30, older
        let ordered = scorer.order([tieNew, high, pinned, tieOld].map { ($0, score($0)) }).map(\.task.id)
        #expect(ordered == [pinned.id, high.id, tieOld.id, tieNew.id])
    }
}

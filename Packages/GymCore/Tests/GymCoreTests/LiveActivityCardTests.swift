import Foundation
import Testing
import UserNotifications
@testable import GymCore

@Suite struct LiveActivityCardTests {
    private let end = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func restShowsOnlyUntilItsEnd() {
        func shows(_ offset: TimeInterval, paused: Bool = false, stale: Bool = false) -> Bool {
            LiveActivityCard.showsRest(endsAt: end, isPaused: paused, isStale: stale, now: end.addingTimeInterval(offset))
        }
        #expect(shows(-1))
        #expect(!shows(0)) // over, even though iOS has not marked the card stale yet
        #expect(!shows(30))
        #expect(!shows(-1, stale: true))
        #expect(shows(30, paused: true)) // a paused rest has no end
        #expect(shows(30, paused: true, stale: true))
    }

    @Test func nextCaptionNamesOnlyAnotherExercise() {
        #expect(LiveActivityCard.nextCaption(shownExercise: "Leg Curl", nextExercise: "Leg Curl") == "Next set")
        #expect(LiveActivityCard.nextCaption(shownExercise: "Leg Curl", nextExercise: "Chest Fly") == "Next: Chest Fly")
        #expect(LiveActivityCard.nextCaption(shownExercise: "Leg Curl", nextExercise: "") == "Next set")
    }

    @Test func workoutNameOnlyWhenItSaysMore() {
        func name(_ w: String, _ e: String?) -> String? { LiveActivityCard.distinctWorkoutName(w, exercise: e) }
        #expect(name("Hip Adduction", "Hip Adductor (Machine)") == nil)
        #expect(name("Chest Press Machine", "Chest Press (Machine)") == nil)
        #expect(name("Leg Day", "Leg Press") == "Leg Day")
        #expect(name("Hip Abduction", "Hip Adductor (Machine)") == "Hip Abduction")
        #expect(name("Evening Workout", "Leg Press") == "Evening Workout")
        #expect(name("Evening Workout", nil) == "Evening Workout")
        #expect(name("", "Leg Press") == nil)
    }
}

/// Keeps pending requests like the system does: one per identifier; adds before permission is granted are dropped.
private final class FakeCenter: RestNoticeCenter {
    var allowed = true
    var pending: [UNNotificationRequest] = []
    func add(_ request: UNNotificationRequest, withCompletionHandler: (@Sendable (Error?) -> Void)?) {
        guard allowed else { return }
        removePendingNotificationRequests(withIdentifiers: [request.identifier])
        pending.append(request)
    }
    func removePendingNotificationRequests(withIdentifiers ids: [String]) { pending.removeAll { ids.contains($0.identifier) } }
}

@Suite struct RestNoticeScheduleTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func rest(_ seconds: TimeInterval = 90) -> RestTimerState {
        .start(seconds: seconds, now: now, setID: UUID(), exerciseName: "Leg Curl", nextSetText: "90 lb x 8 (set 3 of 4)", nextSetNumber: 3, setCount: 4)
    }
    private func fireIn(_ c: FakeCenter) -> TimeInterval? { (c.pending.first?.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval }

    @Test func allowedMidRestSchedulesExactlyOnce() {
        let c = FakeCenter(), state = rest()
        c.allowed = false
        RestNotice.apply(state, cardShowsNext: true, now: now, to: c)
        #expect(c.pending.isEmpty)
        c.allowed = true
        for _ in 0..<3 { RestNotice.apply(state, cardShowsNext: true, now: now.addingTimeInterval(20), to: c) }
        #expect(c.pending.count == 1)
        #expect(fireIn(c) == 70) // still the rest's own end
    }

    @Test func nothingPendingWhenPausedOverOrSkipped() {
        for gone in [nil, rest().paused(at: now), rest(-1)] as [RestTimerState?] {
            let c = FakeCenter()
            RestNotice.apply(rest(), cardShowsNext: true, now: now, to: c)
            #expect(c.pending.count == 1)
            for _ in 0..<2 { RestNotice.apply(gone, cardShowsNext: true, now: now, to: c) }
            #expect(c.pending.isEmpty)
        }
    }

    @Test func bannerNamesTheNextSetOnlyWithoutTheCard() {
        let c = FakeCenter()
        RestNotice.apply(rest(), cardShowsNext: true, now: now, to: c)
        #expect(c.pending.first?.content.title == "Rest complete" && c.pending.first?.content.body == "")
        RestNotice.apply(rest(), cardShowsNext: false, now: now, to: c)
        #expect(c.pending.first?.content.body == "Next: Leg Curl - 90 lb x 8 (set 3 of 4)")
    }
}

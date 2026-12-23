import Foundation
import SwiftData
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
    var delivered: [String] = []
    func removeDeliveredNotifications(withIdentifiers ids: [String]) { delivered.removeAll { ids.contains($0) } }
    var fireIn: TimeInterval? { (pending.first?.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval }
    func removePendingNotificationRequests(withIdentifiers ids: [String]) { pending.removeAll { ids.contains($0.identifier) } }
}

@Suite struct RestNoticeScheduleTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let progress = WorkoutProgress(workoutID: UUID(), name: "Leg Curl", startedAt: .now, setsDone: 2, setsTotal: 4,
                                           nextSetID: UUID(), nextExercise: "Leg Curl", nextSetText: "90 lb x 8 (set 3 of 4)")
    private func rest(_ seconds: TimeInterval = 90) -> RestTimerState {
        .start(seconds: seconds, now: now, setID: UUID(), exerciseName: "Leg Curl", nextSetText: "90 lb x 8 (set 3 of 4)", nextSetNumber: 3, setCount: 4)
    }

    @Test func allowedMidRestSchedulesExactlyOnce() {
        let c = FakeCenter(), state = rest()
        c.allowed = false
        RestNotice.apply(state, progress: progress, now: now, to: c)
        #expect(c.pending.isEmpty)
        c.allowed = true
        for _ in 0..<3 { RestNotice.apply(state, progress: progress, now: now.addingTimeInterval(20), to: c) }
        #expect(c.pending.count == 1)
        #expect(c.fireIn == 70) // still the rest's own end
    }

    @Test func nothingPendingWhenPausedCancelledOrFinished() {
        func pending(after change: (FakeCenter) -> Void) -> Int {
            let c = FakeCenter()
            RestNotice.apply(rest(), progress: progress, now: now, to: c)
            #expect(c.pending.count == 1)
            for _ in 0..<2 { change(c) }
            return c.pending.count
        }
        #expect(pending { RestNotice.apply(rest().paused(at: now), progress: progress, now: now, to: $0) } == 0)
        #expect(pending { RestNotice.apply(rest(), progress: nil, now: now, to: $0) } == 0) // no active workout any more
        #expect(pending { RestNotice.apply(nil, progress: nil, now: now, to: $0) } == 0)
        #expect(pending { RestNotice.cancel(in: $0) } == 0)
    }

    /// A new rest takes the last one's banner away; a rest that just ended keeps its own.
    @Test func onlyANewRestRemovesTheOldBanner() {
        let c = FakeCenter()
        c.delivered = [RestNotice.identifier]
        RestNotice.apply(nil, progress: progress, now: now, to: c)
        RestNotice.cancel(in: c)
        #expect(c.delivered == [RestNotice.identifier])
        RestNotice.apply(rest(), progress: progress, now: now, to: c)
        #expect(c.delivered.isEmpty && c.pending.count == 1)
    }

    /// The app saw the end a moment before iOS fired: the alert must still come.
    @Test func restRunningOutKeepsItsNotification() {
        let c = FakeCenter(), state = rest()
        RestNotice.apply(state, progress: progress, now: now, to: c)
        RestNotice.apply(state, progress: progress, now: state.endsAt, to: c)
        RestNotice.apply(nil, progress: progress, now: state.endsAt, to: c)
        #expect(c.pending.count == 1 && c.fireIn == 90)
    }
}

/// The buttons on the "Rest complete" notification, from what the notification carries to what is on disk.
@Suite struct RestNoticeActionTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private var end: Date { t0.addingTimeInterval(90) }

    /// Three sets of 90 lb x 8 with 90 s rests, the first `ticked` done; the last one's rest is running from `t0`.
    private struct Gym {
        let context: ModelContext
        let store: RestTimerStore
        let sets: [SetEntry]
        let center = FakeCenter()

        init(ticked: Int, at t0: Date) throws {
            context = try makeContext()
            store = RestTimerStore(defaults: try #require(UserDefaults(suiteName: "gymcore.tests.\(UUID())")))
            let exercise = Exercise(name: "Leg Curl", category: .machine, bodyPart: .legs)
            context.insert(exercise)
            let workout = Workout(name: "Leg Curl", startedAt: t0.addingTimeInterval(-600))
            context.insert(workout)
            let entry = WorkoutExercise(order: 0, exercise: exercise)
            workout.entries.append(entry)
            for i in 0..<3 { entry.sets.append(SetEntry(order: i, weight: 90, reps: 8, restSeconds: 90)) }
            sets = entry.sortedSets
            try context.save()
            for i in 0..<ticked {
                guard case .completed(let timer) = try QuickSet.complete(setID: sets[i].id, in: context, currentTimer: nil, now: t0) else { continue }
                store.save(timer)
            }
        }

        /// Schedules as the app does after every save; returns the pending notification.
        @discardableResult
        func schedule(now: Date) -> UNNotificationContent? {
            let workout = QuickSet.activeWorkout(in: context)
            RestNotice.apply(store.load(), progress: workout.map { QuickSet.progress(of: $0, in: context, timer: store.load(), now: now) },
                             now: now, to: center)
            return center.pending.first?.content
        }

        func tap(_ action: String, _ content: UNNotificationContent, now: Date) throws -> Bool {
            try RestNotice.perform(action, userInfo: content.userInfo, in: context, store: store, now: now)
        }

        /// Read by a fresh context: only what was saved.
        var doneOnDisk: [Bool] {
            QuickSet.activeWorkout(in: ModelContext(context.container))?.sortedEntries[0].sortedSets.map(\.isCompleted) ?? []
        }
    }

    private func titles(_ content: UNNotificationContent) -> [String]? {
        RestNotice.categories.first { $0.identifier == content.categoryIdentifier }?.actions.map(\.title)
    }

    @Test func notificationHasTheWatchAlertsButtons() throws {
        let gym = try Gym(ticked: 1, at: t0)
        let content = try #require(gym.schedule(now: t0))
        #expect(content.title == "Rest complete" && content.body == "90 lb × 8, set 2 of 3\nLeg Curl")
        #expect(content.categoryIdentifier == "gymlog.rest.next")
        #expect(titles(content) == ["Done", "+15 s", "Open"])
        #expect(PropertyListSerialization.propertyList(content.userInfo, isValidFor: .binary)) // iOS drops anything else
        let ids = RestNotice.categories.flatMap(\.actions).map(\.identifier)
        #expect(Set(ids) == ["gymlog.rest.done", "gymlog.rest.extend", "gymlog.rest.open"])
    }

    /// Whether the app cleared the finished rest itself (alive) or not (killed: it is still stored).
    @Test(arguments: [false, true]) func doneLogsExactlyOneSet(appWasKilled: Bool) throws {
        let gym = try Gym(ticked: 1, at: t0)
        let content = try #require(gym.schedule(now: t0))
        if !appWasKilled { gym.store.save(nil) }
        let tap = end.addingTimeInterval(5)
        #expect(try gym.tap(RestNotice.doneAction, content, now: tap))
        #expect(gym.doneOnDisk == [true, true, false])
        #expect(gym.store.load()?.setID == gym.sets[1].id && gym.store.load()?.endsAt == tap.addingTimeInterval(90))
        // Delivered again, at once and much later: nothing changes.
        let after = gym.store.load()
        for delay in [0.1, 60] { #expect(try !gym.tap(RestNotice.doneAction, content, now: tap.addingTimeInterval(delay))) }
        #expect(gym.doneOnDisk == [true, true, false] && gym.store.load() == after)
        // Nor does +15 s on that old notification stretch the new rest.
        #expect(try !gym.tap(RestNotice.extendAction, content, now: tap.addingTimeInterval(1)))
        #expect(gym.store.load() == after)
    }

    @Test(arguments: [false, true]) func plus15LeavesOneNotificationAtTheNewEnd(appWasKilled: Bool) throws {
        let gym = try Gym(ticked: 1, at: t0)
        let content = try #require(gym.schedule(now: t0))
        if !appWasKilled { gym.store.save(nil) }
        let tap = end.addingTimeInterval(5)
        #expect(try gym.tap(RestNotice.extendAction, content, now: tap))
        gym.schedule(now: tap)
        #expect(gym.store.load()?.endsAt == tap.addingTimeInterval(15) && gym.store.load()?.total == 105)
        #expect(gym.center.pending.count == 1 && gym.center.fireIn == 15)

        // Delivered twice: still one, at the same time. Also once that extra rest is over and cleared.
        #expect(try !gym.tap(RestNotice.extendAction, content, now: tap.addingTimeInterval(1)))
        gym.schedule(now: tap.addingTimeInterval(1))
        #expect(gym.center.pending.count == 1 && gym.center.fireIn == 14)
        let second = try #require(gym.center.pending.first?.content)
        gym.store.save(nil)
        #expect(try !gym.tap(RestNotice.extendAction, content, now: tap.addingTimeInterval(20)))
        #expect(gym.store.load() == nil)

        // The next notification has its own +15 s, and no set was logged by any of this.
        #expect(try gym.tap(RestNotice.extendAction, second, now: tap.addingTimeInterval(20)))
        #expect(gym.store.load()?.endsAt == tap.addingTimeInterval(35))
        #expect(gym.doneOnDisk == [true, false, false])
    }

    @Test func noDoneAfterTheLastSet() throws {
        let gym = try Gym(ticked: 3, at: t0)
        let content = try #require(gym.schedule(now: t0))
        #expect(content.body == "Last set done" && content.categoryIdentifier == "gymlog.rest.last")
        #expect(titles(content) == ["+15 s", "Open"])
        #expect(try !gym.tap(RestNotice.doneAction, content, now: end))
        #expect(try gym.tap(RestNotice.extendAction, content, now: end))
        #expect(gym.store.load()?.endsAt == end.addingTimeInterval(15))
    }

    @Test func buttonsDoNothingOnceTheWorkoutMovedOn() throws {
        let gym = try Gym(ticked: 1, at: t0)
        let content = try #require(gym.schedule(now: t0))
        gym.store.save(nil)
        #expect(try !gym.tap(RestNotice.openAction, content, now: end))
        #expect(try !gym.tap(UNNotificationDefaultActionIdentifier, content, now: end))
        gym.sets[0].completedAt = nil // un-ticked in the app
        try gym.context.save()
        #expect(try !gym.tap(RestNotice.extendAction, content, now: end))
        gym.sets[0].completedAt = t0
        gym.sets[0].workoutExercise?.workout?.endedAt = end // finished
        try gym.context.save()
        #expect(try !gym.tap(RestNotice.doneAction, content, now: end))
        #expect(try !gym.tap(RestNotice.extendAction, content, now: end))
        #expect(gym.store.load() == nil && !gym.sets[1].isCompleted)
    }
}

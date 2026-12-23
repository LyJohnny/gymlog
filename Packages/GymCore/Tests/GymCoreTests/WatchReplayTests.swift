import Foundation
import SwiftData
import Testing
@testable import GymCore

// Late watch commands on the phone (App/WatchSync/WatchReplay.swift, compiled in here through a symlink).

@MainActor struct WatchReplayTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let container: ModelContainer
    let workout: Workout
    let sets: [SetEntry]

    init() throws {
        container = try GymStore.makeContainer(inMemory: true)
        workout = Workout(name: "Chest", startedAt: t0)
        container.mainContext.insert(workout)
        let entry = WorkoutExercise(order: 0, exercise: nil)
        workout.entries.append(entry)
        for i in 0..<4 { entry.sets.append(SetEntry(order: i, restSeconds: 120)) }
        sets = entry.sortedSets
        try container.mainContext.save()
    }

    func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }
    func rest(_ i: Int, from start: TimeInterval) -> RestTimerState {
        .start(seconds: 120, now: at(start), setID: sets[i].id, exerciseName: "", nextSetText: "")
    }

    // Verifier P2: set 2 on the watch out of range, set 3 on the phone 5 minutes later, reconnect.
    @Test func lateTickOnlyLogsItsSet() {
        sets[0].completedAt = at(0); sets[2].completedAt = at(400)
        #expect(WatchReplay.tick(sets[1], at: at(100), rest: rest(2, from: 400), now: at(420)) == .logOnly)
        // Also once that newer rest is over or was skipped.
        #expect(WatchReplay.tick(sets[1], at: at(100), rest: nil, now: at(900)) == .logOnly)
        WatchReplay.log(sets[1], weight: 95, reps: nil, placeholder: (90, 8), at: at(100))
        #expect(sets[1].completedAt == at(100) && sets[1].weight == 95 && sets[1].reps == 8)
        #expect(sets[1].restTakenSeconds == nil && sets[2].restTakenSeconds == nil)
        // The same command again.
        #expect(WatchReplay.tick(sets[1], at: at(100), rest: rest(2, from: 400), now: at(430)) == .nothing)
        WatchReplay.log(sets[1], weight: 1, reps: 1, placeholder: (nil, nil), at: at(5))
        #expect(sets[1].completedAt == at(100) && sets[1].weight == 95)
    }

    @Test func newestTickDrivesTheRestUntilItsOwnIsOver() {
        sets[0].completedAt = at(0)
        #expect(WatchReplay.tick(sets[1], at: at(100), rest: rest(0, from: 0), now: at(100.3)) == .drivesRest)
        #expect(WatchReplay.tick(sets[1], at: at(100), rest: rest(0, from: 0), now: at(219)) == .drivesRest)
        #expect(WatchReplay.tick(sets[1], at: at(100), rest: rest(0, from: 0), now: at(220)) == .restAlreadyOver)
        sets[1].restSeconds = 0
        #expect(WatchReplay.tick(sets[1], at: at(100), rest: rest(0, from: 0), now: at(900)) == .drivesRest)
    }

    @Test func aRestStartedOrPausedSinceIsNewer() {
        sets[0].completedAt = at(0)
        #expect(WatchReplay.tick(sets[1], at: at(100), rest: rest(0, from: 110), now: at(130)) == .logOnly) // reset / manual
        let paused = rest(0, from: 0).paused(at: at(105))
        #expect(WatchReplay.tick(sets[1], at: at(100), rest: paused, now: at(130)) == .logOnly)
        #expect(WatchReplay.tick(sets[1], at: at(129), rest: paused, now: at(130)) == .drivesRest) // live tap
        #expect(!WatchReplay.adjustsRest(in: workout, at: at(100), rest: rest(0, from: 110), now: at(130)))
        #expect(WatchReplay.adjustsRest(in: workout, at: at(100), rest: rest(0, from: 0), now: at(110)))
    }

    @Test func tickForAWorkoutPausedOrResumedSinceOnlyLogs() {
        workout.pausedAt = at(200)
        #expect(WatchReplay.set(sets[1].id, workoutID: workout.id, in: container.mainContext)?.id == sets[1].id)
        #expect(WatchReplay.tick(sets[1], at: at(150), rest: nil, now: at(210)) == .logOnly)
        workout.pausedAt = nil; workout.resumedAt = at(205)
        #expect(WatchReplay.tick(sets[1], at: at(150), rest: nil, now: at(210)) == .logOnly)
        workout.endedAt = at(300)
        #expect(WatchReplay.set(sets[1].id, workoutID: workout.id, in: container.mainContext) == nil)
    }

    // Verifier P3
    @Test func lateFinishIsIgnored() {
        sets[0].completedAt = at(0)
        func finishes(_ now: TimeInterval, edit: Date? = nil) -> Bool {
            WatchReplay.finishes(workout, at: at(100), rest: nil, lastEdit: edit, now: at(now))
        }
        #expect(finishes(101) && finishes(220))
        #expect(!finishes(221) && !finishes(3 * 86400))
        #expect(!finishes(130, edit: at(120)) && finishes(130, edit: at(90)))
        sets[1].completedAt = at(110)
        #expect(!finishes(130))
    }

    @Test func editClockSeesEditsButNotRestEndsOrWatchCommands() {
        var clock = WatchReplay.EditClock()
        clock.note(workout, now: at(1))
        #expect(clock.lastEdit == nil)
        sets[0].restTakenSeconds = 90
        clock.note(workout, now: at(2))
        #expect(clock.lastEdit == nil)
        sets[1].weight = 105
        clock.note(workout, now: at(3))
        #expect(clock.lastEdit == at(3))
        sets[1].completedAt = at(4)
        clock.absorb(workout)
        clock.note(workout, now: at(5))
        #expect(clock.lastEdit == at(3))
        clock.note(nil, now: at(6))
        #expect(clock.lastEdit == nil)
    }

    @Test func restTakenIsTheGapWhenTheNextTickCameSooner() {
        sets[0].completedAt = at(0); sets[0].restTakenSeconds = 120
        WatchReplay.shortenRest(before: at(300), in: workout)
        #expect(sets[0].restTakenSeconds == 120)
        WatchReplay.shortenRest(before: at(60), in: workout)
        #expect(sets[0].restTakenSeconds == 60)
    }
}

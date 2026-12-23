import Foundation
import SwiftData
import Testing
@testable import GymCore

/// Rest taken = the time really rested, without the time the rest timer was paused, however the rest ended.
struct RestTakenTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 8e8)
    private func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }
    private func rest(_ seconds: TimeInterval = 90, set: UUID? = nil) -> RestTimerState {
        .start(seconds: seconds, now: t0, setID: set, exerciseName: "", nextSetText: "")
    }
    /// 30 s rested, paused for 60 s, running again from second 90 (60 s left, ends at 150).
    private func pausedOnce(set: UUID? = nil) -> RestTimerState { rest(set: set).paused(at: at(30)).resumed(at: at(90)) }

    @Test func ranOut() {
        #expect(QuickSet.restTaken(rest(), now: at(90)) == 90)
        #expect(QuickSet.restTaken(pausedOnce(), now: at(150)) == 90)
        #expect(QuickSet.restTaken(pausedOnce(), now: at(900)) == 90) // noticed late: idle time is not rest
    }

    @Test func ranOutAfterPlusAndMinus15() {
        #expect(QuickSet.restTaken(rest().adjusted(by: 15, now: at(20)), now: at(105)) == 105)
        #expect(QuickSet.restTaken(rest().adjusted(by: -15, now: at(20)), now: at(75)) == 75)
        #expect(QuickSet.restTaken(rest().adjusted(by: -15, now: at(80)), now: at(80)) == 80) // only 10 s were left
        let changedWhilePaused = rest().paused(at: at(30)).adjusted(by: 15, now: at(50)).resumed(at: at(90))
        #expect(QuickSet.restTaken(changedWhilePaused, now: at(165)) == 105)
    }

    @Test func skippedWhileRunning() {
        #expect(QuickSet.restTaken(rest(), now: at(40)) == 40)
        #expect(QuickSet.restTaken(pausedOnce(), now: at(100)) == 40)
        #expect(QuickSet.restTaken(pausedOnce().adjusted(by: 15, now: at(95)), now: at(100)) == 40)
    }

    /// Skip, -15 s down to zero, pausing or finishing the workout: all while the rest timer is paused.
    @Test func endedWhilePaused() {
        let paused = rest().paused(at: at(30))
        #expect(QuickSet.restTaken(paused, now: at(31)) == 30)
        #expect(QuickSet.restTaken(paused, now: at(500)) == 30)
        #expect(QuickSet.restTaken(paused.adjusted(by: 15, now: at(60)), now: at(500)) == 30)
        #expect(QuickSet.restTaken(paused.adjusted(by: -60, now: at(60)), now: at(500)) == 30)
    }

    @Test func pausedTwice() {
        let twice = pausedOnce().paused(at: at(100)).resumed(at: at(400)) // 40 s rested
        #expect(QuickSet.restTaken(twice, now: at(410)) == 50)
        #expect(QuickSet.restTaken(twice, now: at(450)) == 90)
    }

    /// "Reset" starts the countdown again; what was rested before it still counts.
    @Test func resetKeepsWhatWasRested() {
        #expect(QuickSet.restTaken(rest().reset(now: at(60)), now: at(70)) == 70)
        #expect(QuickSet.restTaken(rest().reset(now: at(60)), now: at(150)) == 150)
        #expect(QuickSet.restTaken(rest().paused(at: at(30)).reset(now: at(90)), now: at(180)) == 120)
        #expect(QuickSet.restTaken(pausedOnce().reset(now: at(100)).reset(now: at(110)), now: at(120)) == 60)
    }

    /// Times with fractions, as real taps have: never a second short.
    @Test func noSecondLostToRounding() {
        for i in 0..<200 {
            let f = Double(i) * 0.37
            let s = rest().paused(at: at(f)).resumed(at: at(f + 13.7))
            #expect(QuickSet.restTaken(s, now: at(f + 13.7 + 10 - (f - f.rounded(.down)))) == Int(f.rounded(.down)) + 10)
        }
    }

    enum Ending: CaseIterable { case done, lockScreen, notification }
    enum Pause: CaseIterable { case none, over, stillPaused }

    /// Ticking the next set (watch and session use the same record), Done on the lock screen, Done on the notification.
    @Test(arguments: Ending.allCases, Pause.allCases) func nextSetDone(_ ending: Ending, _ pause: Pause) throws {
        let ctx = ModelContext(try GymStore.makeContainer(inMemory: true))
        let exercise = Exercise(name: "Leg Curl", category: .machine, bodyPart: .legs)
        ctx.insert(exercise)
        let workout = Workout(name: "Leg Curls", startedAt: at(-60))
        ctx.insert(workout)
        let entry = WorkoutExercise(order: 0, exercise: exercise)
        workout.entries.append(entry)
        for i in 0..<3 { entry.sets.append(SetEntry(order: i, restSeconds: 90)) }
        let sets = entry.sortedSets
        sets[0].completedAt = t0
        try ctx.save()

        let state = switch pause {
        case .none: rest(set: sets[0].id)
        case .over: pausedOnce(set: sets[0].id)
        case .stillPaused: rest(set: sets[0].id).paused(at: at(30))
        }
        let expected = switch pause { case .none: 90; case .over: 40; case .stillPaused: 30 }
        switch ending {
        case .done:
            _ = try QuickSet.complete(setID: sets[1].id, in: ctx, currentTimer: state, now: at(100))
        case .lockScreen:
            _ = try QuickSet.completeFromLockScreen(setID: sets[1].id, in: ctx, currentTimer: state, now: at(100))
        case .notification:
            let store = RestTimerStore(defaults: try #require(UserDefaults(suiteName: "RestTakenTests-\(UUID().uuidString)")))
            store.save(state)
            let changed = try RestNotice.perform(RestNotice.doneAction, userInfo: ["nextSet": sets[1].id.uuidString], in: ctx,
                                                 store: store, now: at(100))
            #expect(changed)
        }
        #expect(sets[0].restTakenSeconds == expected)
    }
}

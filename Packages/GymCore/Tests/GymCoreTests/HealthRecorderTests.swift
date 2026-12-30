import Foundation
import SwiftData
import Testing
@testable import GymCore

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
private func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

/// The watch's Health workout, driven by the snapshots it sees.
@Suite struct HealthRecorderTests {
    let a = UUID(), b = UUID(), s1 = UUID(), s2 = UUID()

    func active(_ id: UUID, start: Double, done: Int = 0, stretch: Double? = nil, lastPause: Double? = nil) -> WatchSnapshot.ActiveWorkout {
        .init(id: id, name: "Chest", startedAt: at(start), exercises: [
            .init(name: "Press", weightStep: 5, sets: [
                .init(id: s1, order: 0, weight: 90, reps: 10, isDone: done > 0), .init(id: s2, order: 1, weight: 100, reps: 5, isDone: done > 1),
            ]),
        ], stretchStart: at(stretch ?? start), lastPausedAt: lastPause.map(at))
    }

    func snap(_ minute: Double, _ active: WatchSnapshot.ActiveWorkout? = nil, paused: [WatchSnapshot.PausedWorkout] = [],
              ended: [WatchSnapshot.EndedWorkout]? = []) -> WatchSnapshot {
        WatchSnapshot(active: active, generatedAt: at(minute), paused: paused, ended: ended)
    }

    func started(done: Int = 1) -> HealthRecorder {
        var r = HealthRecorder()
        #expect(r.update(snap(0, active(a, start: 0)), now: at(0)) == [.start(at: at(0))])
        if done > 0 { #expect(r.update(snap(10, active(a, start: 0, done: done)), now: at(10)).isEmpty) }
        return r
    }

    func end(_ actions: [HealthRecorder.Action]) -> Date? {
        for case let .end(save) in actions { return save.end }
        return nil
    }

    @Test func sameSnapshotTwiceDoesNothingMore() {
        var r = started()
        let before = r
        #expect(r.update(snap(10, active(a, start: 0, done: 1)), now: at(11)).isEmpty)
        #expect(r == before)
        let over = snap(30, ended: [.init(id: a, endedAt: at(30), name: "Chest", setCount: 2, volume: 1400)])
        #expect(r.update(over, now: at(30)) == [.end(.init(end: at(30), summary: .init(workoutID: a, name: "Chest", setCount: 2, volume: 1400)))])
        #expect(r.update(over, now: at(31)).isEmpty)
        #expect(!r.isRunning)
    }

    @Test func lateFinishEndsAtTheRealTime() {
        // Forgotten on the phone: finished 2.5 h later, ending at the last set. The message arrives later still.
        var r = started()
        #expect(end(r.update(snap(160, ended: [.init(id: a, endedAt: at(12))]), now: at(170))) == at(12))
        // Never in the future.
        var f = started()
        #expect(end(f.update(snap(20, ended: [.init(id: a, endedAt: at(500))]), now: at(20))) == at(20))
        // Over before the watch began: nothing to save.
        var n = started()
        #expect(n.update(snap(20, ended: [.init(id: a, endedAt: at(-5))]), now: at(20)) == [.discard])
    }

    @Test func finishAndNextWorkoutInOneSnapshot() {
        var r = started()
        let actions = r.update(snap(45, active(b, start: 44), ended: [.init(id: a, endedAt: at(40))]), now: at(45))
        #expect(end(actions) == at(40))
        #expect(actions.last == .start(at: at(44)))
    }

    @Test func discardLeavesNothing() {
        var r = started()
        #expect(r.update(snap(20, ended: [.init(id: a, endedAt: nil)]), now: at(20)) == [.discard])
        #expect(r.closing == nil)
        // Paused (its first stretch is saved), then discarded: the saved one is deleted, once.
        var p = started()
        #expect(end(p.update(snap(16, paused: [.init(id: a, pausedAt: at(15))]), now: at(16))) == at(15))
        let gone = snap(30, ended: [.init(id: a, endedAt: nil)])
        #expect(p.update(gone, now: at(30)) == [.delete(a)])
        #expect(p.update(gone, now: at(31)).isEmpty)
        // A workout this watch never saved is not touched.
        var other = HealthRecorder()
        #expect(other.update(gone, now: at(30)).isEmpty)
    }

    @Test func pauseAndResumeAreTwoStretches() {
        var r = started()
        #expect(end(r.update(snap(16, paused: [.init(id: a, pausedAt: at(15))]), now: at(16))) == at(15))
        #expect(r.update(snap(40, active(a, start: 0, done: 1, stretch: 40, lastPause: 15)), now: at(41)) == [.start(at: at(40))])
        // Missed the pause: ends there, and the next begins at the resume.
        var m = started()
        let both = m.update(snap(40, active(a, start: 0, done: 1, stretch: 40, lastPause: 15)), now: at(41))
        #expect(end(both) == at(15) && both.last == .start(at: at(40)))
    }

    @Test func movedStartIsTheSameStretch() {
        var r = started()
        #expect(r.update(snap(12, active(a, start: -10, done: 1)), now: at(12)).isEmpty)
        #expect(end(r.update(snap(30, ended: [.init(id: a, endedAt: at(30))]), now: at(30))) == at(30))
    }

    @Test func capEndsAtTheLastActivityAndStaysOff() {
        var r = started(done: 2)
        #expect(r.tick(now: at(180)).isEmpty) // 170 min after the last tick
        // The phone keeps talking, but nothing changes: that is not training.
        #expect(r.update(snap(185, active(a, start: 0, done: 2)), now: at(185)).isEmpty)
        #expect(end(r.tick(now: at(191))) == at(10))
        #expect(r.tick(now: at(192)).isEmpty)
        #expect(r.update(snap(195, active(a, start: 0, done: 2)), now: at(195)).isEmpty) // not started again
        // Never a set ticked: nothing to keep.
        var e = started(done: 0)
        #expect(e.tick(now: at(181)) == [.discard])
        // A long session with a recent tick is not cut.
        var long = started()
        #expect(long.update(snap(175, active(a, start: 0, done: 2)), now: at(175)).isEmpty)
        #expect(long.tick(now: at(300)).isEmpty)
    }

    @Test func finishOnTheWatchWaitsForThePhone() {
        // Optimistic: the workout vanishes, the phone's word comes later.
        var r = started()
        let gone = snap(10, ended: nil)
        #expect(r.update(gone, now: at(20)).isEmpty && r.isRunning)
        #expect(r.tick(now: at(21)).isEmpty)
        var confirmed = r
        #expect(end(confirmed.update(snap(21, ended: [.init(id: a, endedAt: at(20))]), now: at(21))) == at(20))
        // Unreachable phone (or an older one that never says): ends where he tapped Finish.
        #expect(end(r.tick(now: at(23))) == at(20))
        // The phone dropped that Finish and the workout went on: records again, without overlap.
        #expect(r.update(snap(24, active(a, start: 0, done: 1)), now: at(24)) == [.start(at: at(20))])
    }

    @Test func wokenWithoutASnapshot() {
        var r = HealthRecorder()
        #expect(r.woken(WatchSnapshot(generatedAt: at(-60)), now: at(0)) == [.start(at: at(0))])
        #expect(r.woken(WatchSnapshot(generatedAt: at(-60)), now: at(0)).isEmpty) // woken twice: one session
        #expect(r.update(snap(-1), now: at(0.1)).isEmpty) // older than the wake
        #expect(r.update(snap(0.1, active(a, start: 0)), now: at(0.2)).isEmpty) // now it has a name
        #expect(end(r.update(snap(30, ended: [.init(id: a, endedAt: at(30))]), now: at(30))) == at(30))
        // Nothing ever comes, or the phone says there is no workout.
        var silent = HealthRecorder()
        _ = silent.woken(WatchSnapshot(generatedAt: at(-60)), now: at(0))
        #expect(silent.tick(now: at(4)).isEmpty)
        #expect(silent.tick(now: at(6)) == [.discard])
        var none = HealthRecorder()
        _ = none.woken(WatchSnapshot(generatedAt: at(-60)), now: at(0))
        #expect(none.update(snap(1), now: at(1)) == [.discard])
    }

    @Test func anotherAppsWorkoutIsLeftAlone() {
        var r = started(done: 0)
        #expect(r.lost(recorded: 1, now: at(0.1)) == [.discard])
        let s = snap(1, active(a, start: 0, done: 1))
        #expect(r.update(s, now: at(1)).isEmpty) // no retry
        #expect(r.woken(s, now: at(2)).isEmpty)
        #expect(r.update(snap(60, active(b, start: 60)), now: at(60)) == [.start(at: at(60))]) // the next workout is a new chance
        // Taken over half way: what was recorded is kept.
        var half = started()
        #expect(end(half.lost(recorded: 1500, now: at(25))) == at(25))
        // Woken without a snapshot and refused: its workout is not tried again either.
        var woken = HealthRecorder()
        _ = woken.woken(WatchSnapshot(generatedAt: at(-60)), now: at(0.1))
        #expect(woken.lost(recorded: 0, now: at(0.1)) == [.discard])
        #expect(woken.update(snap(0.2, active(a, start: 0)), now: at(0.2)).isEmpty)
    }

    @Test func staleOpenWorkoutStartsNothing() {
        var r = HealthRecorder()
        #expect(r.update(snap(24 * 60, active(a, start: 0, done: 1)), now: at(24 * 60)).isEmpty)
    }

    @Test func switchWithoutWordEndsAtTheLastSet() {
        var r = started()
        let actions = r.update(snap(100, active(b, start: 99), ended: nil), now: at(100))
        #expect(end(actions) == at(10) && actions.last == .start(at: at(99)))
    }

    @Test func survivesACrashWhileSaving() throws {
        var r = started()
        _ = r.update(snap(30, ended: [.init(id: a, endedAt: at(30))]), now: at(30))
        var back = try JSONDecoder().decode(HealthRecorder.self, from: JSONEncoder().encode(r))
        #expect(back == r && back.mayNeedRecovery)
        let save = try #require(back.closing)
        #expect(save.end == at(30))
        back.closed(save)
        #expect(!back.mayNeedRecovery)
    }

    // MARK: Snapshot field

    @Test func oldPayloadStillDecodes() throws {
        // As sent by a phone build before `ended` (and `paused`) existed.
        let old = #"{"templates":[],"processedCommandIDs":[],"generatedAt":700000000,"active":{"id":"6F0E1B8C-52A5-4C0B-9C3C-0D8B6F3B0001","name":"Chest","startedAt":699999000,"exercises":[]}}"#
        let snap = try JSONDecoder().decode(WatchSnapshot.self, from: Data(old.utf8))
        #expect(snap.ended == nil && snap.active?.name == "Chest")
        // And an older watch ignores the new key: same rule the other way round.
        struct OldSnapshot: Decodable { var generatedAt: Date; var processedCommandIDs: [UUID] }
        let new = try JSONEncoder().encode(self.snap(1, ended: [.init(id: a, endedAt: at(1), name: "Chest", setCount: 3, volume: 10)]))
        #expect(try JSONDecoder().decode(OldSnapshot.self, from: new).generatedAt == at(1))
        #expect(try JSONDecoder().decode(WatchSnapshot.self, from: new).ended?.first?.endedAt == at(1))
    }

    @Test func phoneRemembersHowWorkoutsEnded() {
        var log = EndedWorkouts()
        let end = WatchSnapshot.EndedWorkout(id: a, endedAt: at(30))
        log.note(open: [a]) { _ in .gone }
        #expect(log.ended.isEmpty)
        log.note(open: [a, b]) { _ in .gone } // a paused, b active
        log.note(open: [b]) { _ in .ended(end) }
        #expect(log.ended == [end])
        log.note(open: [b]) { _ in .gone }
        #expect(log.ended == [end]) // the same state twice adds nothing
        log.note(open: []) { _ in .unknown }
        #expect(log.ended == [end])
        log.note(open: []) { _ in .gone }
        #expect(log.ended == [end, .init(id: b, endedAt: nil)])
        // A restored backup is not a discard.
        log.note(open: [a]) { _ in .gone }
        log.forgetOpen()
        log.note(open: []) { _ in .gone }
        #expect(log.ended.count == 2)
    }
}

@MainActor @Suite struct WatchWakeTests {
    let defaults: UserDefaults = {
        let name = "wake-\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }()

    @Test func hungLauncherReturnsAtOnceAndStopsAtTwo() async throws {
        var calls = 0
        let waker = WatchWaker(defaults: defaults, timeout: 0.05, isAllowed: { true }, launch: { _ in calls += 1 }) // never calls back
        let id = UUID()
        let clock = ContinuousClock()
        let took = clock.measure { #expect(waker.note(id, startedAt: at(0), lastTick: nil, now: at(0))) }
        #expect(took < .milliseconds(50))
        #expect(!waker.note(id, startedAt: at(0), lastTick: nil, now: at(1))) // same state again
        #expect(waker.note(id, startedAt: at(0), lastTick: at(2), now: at(2))) // first ticked set
        for m in 3..<9 { #expect(!waker.note(id, startedAt: at(0), lastTick: at(Double(m)), now: at(Double(m)))) }
        try await Task.sleep(for: .milliseconds(300))
        #expect(calls == 2)
        #expect(waker.policy.tries(for: id) == 2)
        // A relaunch does not start over.
        let again = WatchWaker(defaults: defaults, isAllowed: { true }, launch: { _ in calls += 1 })
        #expect(!again.note(id, startedAt: at(0), lastTick: at(9), now: at(9)))
    }

    @Test func oneTryWhenItWorked() async throws {
        var calls = 0
        let waker = WatchWaker(defaults: defaults, isAllowed: { true }, launch: { done in calls += 1; done(true) })
        let id = UUID()
        waker.note(id, startedAt: at(0), lastTick: nil, now: at(0))
        for _ in 0..<100 where !waker.policy.isSettled(id) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!waker.note(id, startedAt: at(0), lastTick: at(1), now: at(1)))
        #expect(calls == 1)
    }

    @Test func switchOffDoesNothing() {
        var calls = 0, on = false
        let waker = WatchWaker(defaults: defaults, isAllowed: { on }, launch: { _ in calls += 1 })
        let id = UUID()
        #expect(!waker.note(id, startedAt: at(0), lastTick: nil, now: at(0)))
        #expect(!waker.note(id, startedAt: at(0), lastTick: at(1), now: at(1)))
        #expect(calls == 0 && waker.policy.tries(for: id) == 0)
        on = true // switched on during the workout: the next tick counts as the first try
        #expect(waker.note(id, startedAt: at(0), lastTick: at(12), now: at(12)))
    }

    @Test func oldOpenWorkoutDoesNotWakeTheWatch() {
        var policy = WatchWakePolicy()
        let tried = policy.shouldTry(UUID(), startedAt: at(0), lastTick: at(5), now: at(600))
        #expect(!tried)
    }

    @Test func boundedCallTakesOnlyTheFirstAnswer() async {
        #expect(await Bounded.run(seconds: 5) { $0(true); $0(false) })
        #expect(await !Bounded.run(seconds: 0.02) { _ in })
    }

    @Test func startShortcut() {
        let t = UUID()
        // No template picked, or none exist (any more): only opens Start.
        #expect(StartIntentPlan.decide(hasActiveWorkout: false, template: nil, known: [t]) == .openStart)
        #expect(StartIntentPlan.decide(hasActiveWorkout: false, template: t, known: []) == .openStart)
        // Run twice: one workout.
        #expect(StartIntentPlan.decide(hasActiveWorkout: false, template: t, known: [t]) == .start(t))
        #expect(StartIntentPlan.decide(hasActiveWorkout: true, template: t, known: [t]) == .openWorkout)
        #expect(StartIntentPlan.decide(hasActiveWorkout: true, template: nil, known: []) == .openWorkout)
    }
}

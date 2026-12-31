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

    /// The phone and the watch must put the same end on a workout with a break in it.
    @Test func agreesWithThePhoneAboutABreak() throws {
        let context = try makeContext()
        let w = Workout(name: "Chest", startedAt: at(0))
        w.id = a
        context.insert(w)
        let e = WorkoutExercise(order: 0, exercise: nil)
        w.entries.append(e)
        let one = SetEntry(order: 0, weight: 90, reps: 10), two = SetEntry(order: 1, weight: 100, reps: 5)
        one.id = s1; two.id = s2
        e.sets = [one, two]
        one.completedAt = at(10)
        // The next set comes 200 min later. With the clock's own check before it, or not (`ticking`).
        for ticking in [true, false] {
            var r = started()
            let first = ticking ? r.tick(now: at(191)) : []
            two.completedAt = at(210)
            let late = r.update(snap(210, active(a, start: 0, done: 2)), now: at(210))
            let phone = try #require(ForgottenWorkout.end(of: w, planned: nil, lastEdit: at(210), now: at(215)))
            #expect(end(first + late) == phone.date && phone.date == at(10))
            #expect(!r.isRunning)
            // Finish then changes nothing.
            #expect(r.update(snap(215, ended: [.init(id: a, endedAt: phone.date)]), now: at(215)).isEmpty)
        }
        // No break: both go on, also when only a value was typed in between.
        two.completedAt = nil
        var r = started()
        var typed = active(a, start: 0, done: 1)
        typed.exercises[0].sets[1].weight = 105
        #expect(r.update(snap(170, typed), now: at(170)).isEmpty)
        #expect(r.tick(now: at(340)).isEmpty)
        #expect(ForgottenWorkout.end(of: w, planned: nil, lastEdit: at(170), now: at(340)) == nil)
        // Then forgotten: the set, not the typing.
        #expect(end(r.tick(now: at(351))) == at(10))
        #expect(ForgottenWorkout.end(of: w, planned: nil, lastEdit: at(170), now: at(351))?.date == at(10))
    }

    @Test func endNowBeforeTheCapWins() {
        var r = started()
        #expect(end(r.update(snap(191, ended: [.init(id: a, endedAt: at(191))]), now: at(191))) == at(191))
    }

    @Test func theCapUsesTheExactTickAndForgetsUntickedSets() {
        var r = started()
        var s = snap(30, active(a, start: 0, done: 2))
        s.rest = .start(seconds: 90, now: at(29.5), setID: s2, exerciseName: "Press", nextSetText: "")
        #expect(r.update(s, now: at(30)).isEmpty)
        var unticked = r
        #expect(end(r.tick(now: at(211))) == at(29.5))
        #expect(unticked.update(snap(31, active(a, start: 0, done: 1)), now: at(31)).isEmpty)
        #expect(end(unticked.tick(now: at(212))) == at(10))
    }

    /// Resumed and forgotten with no new set: the sets were all before the pause, whose part is already saved.
    @Test func resumedAndForgottenSavesNoSecondPart() {
        var r = started()
        _ = r.update(snap(16, paused: [.init(id: a, pausedAt: at(15))]), now: at(16))
        _ = r.update(snap(40, active(a, start: 0, done: 1, stretch: 40, lastPause: 15)), now: at(40))
        #expect(r.tick(now: at(221)) == [.discard])
        // Both parts saved, then discarded: one delete covers everything with that workout's id.
        var d = started()
        _ = d.update(snap(16, paused: [.init(id: a, pausedAt: at(15))]), now: at(16))
        _ = d.update(snap(40, active(a, start: 0, done: 1, stretch: 40, lastPause: 15)), now: at(40))
        #expect(end(d.update(snap(51, paused: [.init(id: a, pausedAt: at(50))]), now: at(51))) == at(50))
        #expect(d.update(snap(60, ended: [.init(id: a, endedAt: nil)]), now: at(60)) == [.delete(a)])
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

    /// The watch slept through hours (no clock ticks), then sees the workout gone and the phone never says how it ended:
    /// it left at the last set, not when the watch noticed.
    @Test func goneAfterABreakEndsAtTheLastSet() {
        var r = started()
        #expect(r.update(snap(300, ended: nil), now: at(300)).isEmpty)
        #expect(r.tick(now: at(300)).isEmpty) // waits for the phone's word first
        #expect(end(r.tick(now: at(303))) == at(10))
        // The phone does answer: its end wins.
        var told = started()
        _ = told.update(snap(300, ended: nil), now: at(300))
        #expect(end(told.update(snap(301, ended: [.init(id: a, endedAt: at(12))]), now: at(301))) == at(12))
        // Nothing ticked before the break: nothing to keep.
        var empty = started(done: 0)
        _ = empty.update(snap(300, ended: nil), now: at(300))
        #expect(empty.tick(now: at(303)) == [.discard])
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
        // Taken over half way: kept up to the last set.
        var half = started()
        #expect(end(half.lost(recorded: 1500, now: at(25))) == at(10))
        // Woken without a snapshot and refused: its workout is not tried again either.
        var woken = HealthRecorder()
        _ = woken.woken(WatchSnapshot(generatedAt: at(-60)), now: at(0.1))
        #expect(woken.lost(recorded: 0, now: at(0.1)) == [.discard])
        #expect(woken.update(snap(0.2, active(a, start: 0)), now: at(0.2)).isEmpty)
    }

    /// Broken off while nobody looked: the same end as the cap, never the moment it was noticed.
    @Test func lostSessionEndsAtTheLastSet() {
        var late = started()
        #expect(end(late.lost(recorded: .infinity, now: at(600))) == at(10))
        #expect(!late.isRunning)
        var nothingTicked = started(done: 0)
        #expect(nothingTicked.lost(recorded: 7200, now: at(120)) == [.discard])
    }

    /// More than 3 h: exactly 3 h is not a break yet.
    @Test func capBoundary() {
        var r = started() // last set at 10
        #expect(r.tick(now: at(190)).isEmpty)
        #expect(end(r.tick(now: at(190).addingTimeInterval(1))) == at(10))
        var news = started()
        #expect(news.update(snap(190, active(a, start: 0, done: 2)), now: at(190)).isEmpty)
        var late = started()
        #expect(end(late.update(snap(190.1, active(a, start: 0, done: 2)), now: at(190.1))) == at(10))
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
        let waker = WatchWaker(defaults: defaults, timeout: 0.05, gate: { .open }, launch: { _, _ in calls += 1 }) // never calls back
        let id = WatchWakePolicy.Stretch(workoutID: UUID())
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
        let again = WatchWaker(defaults: defaults, gate: { .open }, launch: { _, _ in calls += 1 })
        #expect(!again.note(id, startedAt: at(0), lastTick: at(9), now: at(9)))
    }

    @Test func oneTryWhenItWorked() async throws {
        var calls = 0
        let waker = WatchWaker(defaults: defaults, gate: { .open }, launch: { _, done in calls += 1; done(.worked) })
        let id = WatchWakePolicy.Stretch(workoutID: UUID())
        waker.note(id, startedAt: at(0), lastTick: nil, now: at(0))
        for _ in 0..<100 where !waker.policy.isSettled(id) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!waker.note(id, startedAt: at(0), lastTick: at(1), now: at(1)))
        #expect(calls == 1)
    }

    @Test func switchOffDoesNothing() {
        var calls = 0, on = false
        let waker = WatchWaker(defaults: defaults, gate: { on ? .open : .off }, launch: { _, _ in calls += 1 })
        let id = WatchWakePolicy.Stretch(workoutID: UUID())
        #expect(!waker.note(id, startedAt: at(0), lastTick: nil, now: at(0)))
        #expect(!waker.note(id, startedAt: at(0), lastTick: at(1), now: at(1)))
        #expect(calls == 0 && waker.policy.tries(for: id) == 0)
        on = true // switched on during the workout: the next tick counts as the first try
        waker.reconsider()
        #expect(waker.note(id, startedAt: at(0), lastTick: at(12), now: at(12)))
    }

    @Test func oldOpenWorkoutDoesNotWakeTheWatch() {
        var policy = WatchWakePolicy()
        let tried = policy.shouldTry(.init(workoutID: UUID()), startedAt: at(0), lastTick: at(5), now: at(600))
        #expect(!tried)
    }

    /// Resuming is a new stretch: again at most two tries. The same state twice does nothing, per stretch.
    @Test func resumeWakesTheWatchAgain() async throws {
        var calls = 0
        let waker = WatchWaker(defaults: defaults, gate: { .open }, launch: { _, done in calls += 1; done(.worked) })
        let w = Workout(name: "W", startedAt: at(0))
        func note(_ now: Double) -> Bool {
            guard let stretch = WatchWakePolicy.Stretch(w) else { return false }
            return waker.note(stretch, startedAt: w.resumedAt ?? w.startedAt, lastTick: nil, now: at(now))
        }
        #expect(note(0))
        #expect(!note(0))
        w.startedAt = at(-5) // moved start: still the same stretch
        #expect(!note(1))
        WorkoutPause.pause(w, now: at(10))
        #expect(!note(11)) // paused: never
        WorkoutPause.resume(w, now: at(40))
        #expect(note(40))
        #expect(!note(40))
        w.endedAt = at(50)
        #expect(!note(50))
        for _ in 0..<100 where calls < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(calls == 2)
    }

    /// Not even one that was never tried before its pause (the watch was not there, the switch was off).
    @Test func pausedWorkoutNeverWakesTheWatch() {
        let w = Workout(name: "W", startedAt: at(0))
        #expect(WatchWakePolicy.Stretch(w) != nil)
        WorkoutPause.pause(w, now: at(1))
        #expect(WatchWakePolicy.Stretch(w) == nil)
        WorkoutPause.resume(w, now: at(2))
        #expect(WatchWakePolicy.Stretch(w) == .init(workoutID: w.id, resumedAt: at(2)))
        w.endedAt = at(3)
        #expect(WatchWakePolicy.Stretch(w) == nil)
    }

    /// Without a watch, with the switch off or without Health access nothing is asked again at every tick.
    @Test func givesUpAStretchAtOnce() async throws {
        let stretch = WatchWakePolicy.Stretch(workoutID: UUID())
        func ticks(_ waker: WatchWaker) { for m in 0..<20 { waker.note(stretch, startedAt: at(0), lastTick: at(Double(m)), now: at(Double(m))) } }
        var gates = 0, calls = 0, refusals = 0
        let off = WatchWaker(defaults: defaults, gate: { gates += 1; return .off }, launch: { _, _ in calls += 1 })
        ticks(off)
        #expect(gates == 1 && calls == 0 && off.isSettled(stretch))

        let denied = WatchWaker(defaults: defaults, gate: { .open }, launch: { _, done in calls += 1; done(.refused) }, refused: { refusals += 1 })
        #expect(denied.note(stretch, startedAt: at(0), lastTick: nil, now: at(0)))
        for _ in 0..<100 where refusals == 0 { try await Task.sleep(for: .milliseconds(10)) }
        ticks(denied)
        #expect(calls == 1 && refusals == 1 && denied.isSettled(stretch))
        #expect(denied.policy.tries(for: stretch) == 0) // the watch was not asked
        denied.reconsider() // he allowed it: at once, without waiting for a tick
        #expect(denied.note(stretch, startedAt: at(0), lastTick: nil, now: at(1)))
    }

    /// The link to the watch is not up yet: nothing is decided.
    @Test func unknownWatchIsNotGivenUp() {
        var gate = WatchWaker.Gate.unknown
        let waker = WatchWaker(defaults: defaults, gate: { gate }, launch: { _, _ in })
        let stretch = WatchWakePolicy.Stretch(workoutID: UUID())
        #expect(!waker.note(stretch, startedAt: at(0), lastTick: nil, now: at(0)))
        #expect(!waker.isSettled(stretch))
        gate = .open
        #expect(waker.note(stretch, startedAt: at(0), lastTick: nil, now: at(0)))
    }

    @Test func hungLaunchStopsAtTwoPerStretch() {
        var policy = WatchWakePolicy()
        let id = UUID()
        for (n, stretch) in [WatchWakePolicy.Stretch(workoutID: id), .init(workoutID: id, resumedAt: at(100))].enumerated() {
            let t = Double(n * 100)
            var tries = 0
            for m in 0..<8 where policy.shouldTry(stretch, startedAt: at(t), lastTick: m == 0 ? nil : at(t + Double(m)), now: at(t + Double(m))) { tries += 1 }
            #expect(tries == 2)
        }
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

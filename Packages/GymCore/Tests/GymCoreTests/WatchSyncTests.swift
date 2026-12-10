import Foundation
import Testing
@testable import GymCore

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
private let s1 = UUID(), s2 = UUID(), s3 = UUID(), tpl = UUID(), wid = UUID()

private func snapshot() -> WatchSnapshot {
    WatchSnapshot(
        templates: [.init(id: tpl, name: "Chest", summary: "Chest Press (Machine)", lastPerformedAt: t0)],
        active: .init(id: wid, name: "Chest", startedAt: t0, exercises: [
            .init(name: "Chest Press (Machine)", weightStep: 5, sets: [
                .init(id: s1, order: 0, placeholderWeight: 90, placeholderReps: 8, restSeconds: 90),
                .init(id: s2, order: 1, placeholderWeight: 90, placeholderReps: 8, restSeconds: 0),
            ]),
            .init(name: "Lat Pulldown (Cable)", weightStep: 5, sets: [
                .init(id: s3, order: 0, placeholderWeight: 100, placeholderReps: 10, restSeconds: 100),
            ]),
        ]),
        generatedAt: t0)
}

@Test func watchSnapshotRoundTripsThroughJSON() throws {
    var snap = snapshot().applying(WatchCommand(.completeSet(workoutID: wid, setID: s1, weight: 92.5, reps: 7)), now: t0)
    snap.processedCommandIDs = [UUID()]
    let data = try #require(WatchWire.encode(snap))
    let back = try #require(WatchWire.decode(WatchSnapshot.self, from: [WatchWire.snapshotKey: data], key: WatchWire.snapshotKey))
    #expect(back == snap)
    #expect(back.rest?.endsAt == t0.addingTimeInterval(90))
}

@Test func watchCommandsRoundTripThroughJSON() throws {
    let all: [WatchCommand.Action] = [.startTemplate(id: tpl), .completeSet(workoutID: wid, setID: s1, weight: nil, reps: 8),
                                      .skipRest(workoutID: wid, setID: s1),
                                      .adjustRest(workoutID: wid, setID: s1, seconds: 15), .finish(workoutID: wid, discardUnfinished: true), .requestSnapshot]
    for action in all {
        let cmd = WatchCommand(action, sentAt: t0)
        let data = try #require(WatchWire.encode(cmd))
        #expect(WatchWire.decode(WatchCommand.self, from: ["command": data], key: WatchWire.commandKey) == cmd)
    }
    #expect(WatchWire.decode(WatchCommand.self, from: ["command": "junk"], key: WatchWire.commandKey) == nil)
}

@Test func positionIsFirstUnfinishedSet() {
    var snap = snapshot()
    #expect(snap.position == .init(exerciseIndex: 0, setIndex: 0, number: 1, count: 2))
    snap = snap.applying(WatchCommand(.completeSet(workoutID: wid, setID: s1, weight: nil, reps: nil)), now: t0)
    #expect(snap.position == .init(exerciseIndex: 0, setIndex: 1, number: 2, count: 2))
    snap = snap.applying(WatchCommand(.completeSet(workoutID: wid, setID: s2, weight: nil, reps: nil)), now: t0)
    #expect(snap.position == .init(exerciseIndex: 1, setIndex: 0, number: 1, count: 1))
    #expect(snap.remainingSetCount == 1)
    #expect(WatchSnapshot().position == nil)
}

@Test func completeSetFillsPlaceholdersAndStartsRest() {
    let snap = snapshot().applying(WatchCommand(.completeSet(workoutID: wid, setID: s1, weight: nil, reps: 9)), now: t0)
    let set = snap.active!.exercises[0].sets[0]
    #expect(set.isDone && set.weight == 90 && set.reps == 9)
    #expect(snap.rest?.setID == s1)
    #expect(snap.rest?.total == 90)
    #expect(snap.rest?.nextSetText == "90 lb x 8 (set 2 of 2)")
}

@Test func completeSetWithNoRestClearsRestAndNextCrossesExercises() {
    var snap = snapshot().applying(WatchCommand(.completeSet(workoutID: wid, setID: s1, weight: nil, reps: nil)), now: t0)
    snap = snap.applying(WatchCommand(.completeSet(workoutID: wid, setID: s2, weight: nil, reps: nil)), now: t0)
    #expect(snap.rest == nil)
    #expect(snap.nextSetText(afterExercise: 0, set: 1) == "Lat Pulldown (Cable) - 100 lb x 10 (set 1 of 1)")
    snap = snap.applying(WatchCommand(.completeSet(workoutID: wid, setID: s3, weight: nil, reps: nil)), now: t0)
    #expect(snap.rest?.nextSetText == "Last set done")
}

@Test func completeSetReplayIsHarmless() {
    let cmd = WatchCommand(.completeSet(workoutID: wid, setID: s1, weight: 95, reps: 8))
    let once = snapshot().applying(cmd, now: t0)
    // A replay 30 s later must not restart the rest or change values.
    let twice = once.applying(cmd, now: t0.addingTimeInterval(30))
    #expect(once == twice)
    // Even a different command for an already-done set changes nothing.
    #expect(once.applying(WatchCommand(.completeSet(workoutID: wid, setID: s1, weight: 200, reps: 1)), now: t0) == once)
}

@Test func unknownSetIsIgnored() {
    let snap = snapshot()
    #expect(snap.applying(WatchCommand(.completeSet(workoutID: wid, setID: UUID(), weight: 1, reps: 1)), now: t0) == snap)
    let empty = WatchSnapshot(generatedAt: t0)
    #expect(empty.applying(WatchCommand(.completeSet(workoutID: wid, setID: s1, weight: 1, reps: 1))) == empty)
}

@Test func restCommands() {
    let resting = snapshot().applying(WatchCommand(.completeSet(workoutID: wid, setID: s1, weight: nil, reps: nil)), now: t0)
    let plus = resting.applying(WatchCommand(.adjustRest(workoutID: wid, setID: s1, seconds: 15)), now: t0)
    #expect(plus.rest?.endsAt == t0.addingTimeInterval(105))
    #expect(plus.rest?.total == 105)
    let minus = resting.applying(WatchCommand(.adjustRest(workoutID: wid, setID: s1, seconds: -200)), now: t0.addingTimeInterval(10))
    #expect(minus.rest?.remaining(at: t0.addingTimeInterval(10)) == 0)
    #expect(resting.applying(WatchCommand(.skipRest(workoutID: wid, setID: s1))).rest == nil)
    #expect(snapshot().applying(WatchCommand(.adjustRest(workoutID: wid, setID: s1, seconds: 15))).rest == nil)
}

@Test func finishClearsWorkoutAndUnpredictableCommandsDoNothing() {
    let snap = snapshot().applying(WatchCommand(.completeSet(workoutID: wid, setID: s1, weight: nil, reps: nil)), now: t0)
    let done = snap.applying(WatchCommand(.finish(workoutID: wid, discardUnfinished: false)))
    #expect(done.active == nil && done.rest == nil && done.templates == snap.templates)
    #expect(snap.applying(WatchCommand(.startTemplate(id: tpl))) == snap)
    #expect(snap.applying(WatchCommand(.requestSnapshot)) == snap)
}

@Test func reconcileReplaysOnlyUnprocessedCommands() {
    let a = WatchCommand(.completeSet(workoutID: wid, setID: s1, weight: 95, reps: 8))
    let b = WatchCommand(.completeSet(workoutID: wid, setID: s2, weight: 95, reps: 6))
    // The phone has processed `a` (its snapshot already shows it) but not `b` yet.
    var phone = snapshot().applying(a, now: t0)
    phone.processedCommandIDs = [a.id]
    let shown = phone.reconciled(with: [a, b], now: t0)
    #expect(shown.active!.exercises[0].sets.map(\.isDone) == [true, true])
    #expect(shown.active!.exercises[0].sets[1].reps == 6)
    // Phone values win for processed commands, even if the watch's own guess differed.
    phone.active!.exercises[0].sets[0].reps = 12
    #expect(phone.reconciled(with: [a], now: t0).active!.exercises[0].sets[0].reps == 12)
}

@Test func commandLogDeduplicatesAndStaysBounded() {
    var log = WatchCommandLog()
    let id = UUID()
    let first = log.markProcessed(id)
    let again = log.markProcessed(id)
    #expect(first && !again)
    for _ in 0..<(WatchCommandLog.limit + 5) { _ = log.markProcessed(UUID()) }
    #expect(log.ids.count == WatchCommandLog.limit)
    #expect(!log.ids.contains(id))
}

@Test func staleStartIsDroppedButSetsAreNot() {
    let old = t0.addingTimeInterval(-20 * 60)
    #expect(WatchCommandLog.isStale(WatchCommand(.startTemplate(id: tpl), sentAt: old), now: t0))
    #expect(!WatchCommandLog.isStale(WatchCommand(.startTemplate(id: tpl), sentAt: t0.addingTimeInterval(-60)), now: t0))
    #expect(!WatchCommandLog.isStale(WatchCommand(.completeSet(workoutID: wid, setID: s1, weight: nil, reps: nil), sentAt: old), now: t0))
}

// Verifier finding 6: a queued command meant for another workout or an older rest timer must do nothing.
@Test func commandsForAnotherWorkoutOrTimerAreIgnored() {
    let other = UUID()
    let snap = snapshot()
    #expect(snap.applying(WatchCommand(.finish(workoutID: other, discardUnfinished: true)), now: t0) == snap)
    #expect(snap.applying(WatchCommand(.completeSet(workoutID: other, setID: s1, weight: 1, reps: 1)), now: t0) == snap)
    let resting = snap.applying(WatchCommand(.completeSet(workoutID: wid, setID: s1, weight: nil, reps: nil)), now: t0)
    #expect(resting.applying(WatchCommand(.skipRest(workoutID: wid, setID: s2)), now: t0) == resting)
    #expect(resting.applying(WatchCommand(.adjustRest(workoutID: wid, setID: s2, seconds: 15)), now: t0) == resting)
    #expect(resting.applying(WatchCommand(.skipRest(workoutID: other, setID: s1)), now: t0) == resting)
    // Matching ids still work.
    #expect(resting.applying(WatchCommand(.skipRest(workoutID: wid, setID: s1)), now: t0).rest == nil)
}

@Test func phoneSideMatchCheck() {
    let rest = RestTimerState.start(seconds: 90, now: t0, setID: s1, exerciseName: "Chest Press (Machine)", nextSetText: "",
                                    workoutName: "Chest", workoutStartedAt: t0)
    let finish = WatchCommand(.finish(workoutID: wid, discardUnfinished: false))
    #expect(finish.applies(toWorkout: wid, rest: nil))
    #expect(!finish.applies(toWorkout: UUID(), rest: nil))
    #expect(!finish.applies(toWorkout: nil, rest: nil))
    let skip = WatchCommand(.skipRest(workoutID: wid, setID: s1))
    #expect(skip.applies(toWorkout: wid, rest: rest))
    #expect(!skip.applies(toWorkout: wid, rest: nil))
    #expect(!WatchCommand(.adjustRest(workoutID: wid, setID: s2, seconds: 15)).applies(toWorkout: wid, rest: rest))
    #expect(WatchCommand(.completeSet(workoutID: wid, setID: s1, weight: nil, reps: nil)).applies(toWorkout: wid, rest: nil))
    #expect(WatchCommand(.startTemplate(id: tpl)).applies(toWorkout: nil, rest: nil))
    #expect(WatchCommand(.requestSnapshot).applies(toWorkout: wid, rest: rest))
}

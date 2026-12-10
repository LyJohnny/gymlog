import Foundation
import Testing
@testable import GymCore

@Suite struct KeypadEditorTests {
    @Test func firstKeyReplacesSelectedValueThenAppends() {
        var e = KeypadEditor(kind: .weight, weight: 90)
        #expect(e.text == "90")
        e.type(digit: 8)
        #expect(e.text == "8")
        e.type(digit: 5)
        #expect(e.weight == 85)
    }

    @Test func decimalPointOnlyForWeightAndOnlyOnce() {
        var w = KeypadEditor(kind: .weight)
        w.typeDot()
        #expect(w.text == "0.")
        #expect(w.value == 0)
        w.type(digit: 5); w.typeDot(); w.type(digit: 2); w.type(digit: 9)
        #expect(w.text == "0.52") // second dot ignored, max 2 decimals
        var r = KeypadEditor(kind: .reps, reps: 8)
        r.typeDot()
        #expect(r.text == "8") // no decimals for reps: the key does nothing
    }

    @Test func backspaceClearsSelectionThenDeletes() {
        var e = KeypadEditor(kind: .reps, reps: 12)
        e.backspace()
        #expect(e.text == "" && e.reps == nil)
        e.type(digit: 1); e.type(digit: 0); e.backspace()
        #expect(e.reps == 1)
        e.backspace(); e.backspace()
        #expect(e.text == "")
    }

    @Test func leadingZeroIsReplacedAndLengthCapped() {
        var e = KeypadEditor(kind: .reps)
        e.type(digit: 0); e.type(digit: 7)
        #expect(e.text == "7")
        for _ in 0..<10 { e.type(digit: 9) }
        #expect(e.text.count == KeypadEditor.maxLength)
    }

    @Test func stepperUsesValueThenPlaceholderAndNeverGoesNegative() {
        var e = KeypadEditor(kind: .weight)
        e.step(by: 5, fallback: 90)
        #expect(e.weight == 95)
        e.step(by: -2.5, fallback: 90)
        #expect(e.text == "92.5")
        var r = KeypadEditor(kind: .reps)
        r.step(by: -1, fallback: nil)
        #expect(r.reps == 0)
        r.type(digit: 4) // stepping ends the selection; a lone 0 is replaced
        #expect(r.text == "4")
        r.type(digit: 2)
        #expect(r.reps == 42)
    }
}

@Suite struct FieldNavigationTests {
    let a = UUID(), b = UUID(), c = UUID()

    @Test func nextGoesWeightRepsThenNextSet() {
        let order = [a, b, c]
        let f1 = SetField(setID: a, kind: .weight).next(in: order)
        #expect(f1 == SetField(setID: a, kind: .reps))
        #expect(f1?.next(in: order) == SetField(setID: b, kind: .weight))
    }

    @Test func lastRepsFieldIsDone() {
        #expect(SetField(setID: c, kind: .reps).next(in: [a, b, c]) == nil)
        #expect(SetField(setID: c, kind: .weight).next(in: [a, b, c]) == SetField(setID: c, kind: .reps))
        #expect(SetField(setID: UUID(), kind: .reps).next(in: [a, b, c]) == nil) // deleted set
    }
}

@Suite struct NextSetTests {
    @Test func picksNextUncheckedSetWithNumberAndCount() {
        let sets = [SetValues(weight: 80, reps: 10, isCompleted: true), SetValues(weight: 90, reps: 7, isCompleted: true),
                    SetValues(weight: 90, reps: 8), SetValues(weight: 90, reps: 8)]
        let n = WorkoutLogic.nextSet(after: 1, in: sets)
        #expect(n?.number == 3 && n?.count == 4)
        #expect(WorkoutLogic.nextSetText(weight: n?.values.weight, reps: n?.values.reps, number: 3, count: 4)
                == "90 lb x 8 (set 3 of 4)")
    }

    @Test func skipsAlreadyCheckedSetsAndEndsAtLast() {
        let sets = [SetValues(isCompleted: true), SetValues(isCompleted: true), SetValues(), SetValues(isCompleted: true)]
        #expect(WorkoutLogic.nextSet(after: 0, in: sets)?.number == 3)
        #expect(WorkoutLogic.nextSet(after: 2, in: sets) == nil)
        #expect(WorkoutLogic.nextSet(after: 3, in: sets) == nil)
    }
}

@Suite struct TemplateDiffTests {
    let base: [(String?, [SetValues])] = [("Chest Press (Machine)", [SetValues(weight: 80, reps: 10, restSeconds: 90),
                                                                      SetValues(weight: 90, reps: 8, restSeconds: 100)])]

    @Test func identicalValuesDoNotDiffer() {
        var done = base
        done[0].1 = done[0].1.map { var s = $0; s.isCompleted = true; return s } // completion state is ignored
        #expect(!WorkoutLogic.differs(done, from: base))
    }

    @Test func anyValueTypeRestCountOrExerciseChangeDiffers() {
        var w = base; w[0].1[1].reps = 7
        #expect(WorkoutLogic.differs(w, from: base))
        w = base; w[0].1[0].restSeconds = 95
        #expect(WorkoutLogic.differs(w, from: base))
        w = base; w[0].1[0].type = .warmup
        #expect(WorkoutLogic.differs(w, from: base))
        w = base; w[0].1.append(SetValues(weight: 90, reps: 8))
        #expect(WorkoutLogic.differs(w, from: base))
        w = base; w[0].0 = "Bench Press (Barbell)"
        #expect(WorkoutLogic.differs(w, from: base))
        #expect(WorkoutLogic.differs([], from: base))
    }
}

@Suite struct RestTimerResetTests {
    @Test func resetRestartsFullLengthAndUnpauses() {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        let s = RestTimerState.start(seconds: 100, now: t0, setID: nil, exerciseName: "X", nextSetText: "")
            .adjusted(by: 15, now: t0).paused(at: t0.addingTimeInterval(50))
        let r = s.reset(now: t0.addingTimeInterval(60))
        #expect(!r.isPaused)
        #expect(r.remaining(at: t0.addingTimeInterval(60)) == 115)
    }

    @Test func extraFieldsSurviveCodingAndOldDataStillDecodes() throws {
        let start = Date(timeIntervalSince1970: 2_000_000)
        let s = RestTimerState.start(seconds: 90, now: start, setID: UUID(), exerciseName: "Chest Press (Machine)",
                                     nextSetText: "90 lb x 8 (set 3 of 4)", nextSetNumber: 3, setCount: 4,
                                     workoutName: "Chest Press Machine", workoutStartedAt: start)
        let back = try JSONDecoder().decode(RestTimerState.self, from: JSONEncoder().encode(s))
        #expect(back == s)
        let old = #"{"endsAt":0,"total":90,"exerciseName":"X","nextSetText":""}"#.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(RestTimerState.self, from: old)
        #expect(decoded.workoutName == nil && decoded.nextSetNumber == nil)
    }
}

@Suite struct ScopedPRTests {
    private func flags(_ workouts: [Workout]) -> [[Bool]] {
        workouts.flatMap { $0.sortedEntries.flatMap { $0.sortedSets.map { [$0.isWeightPR, $0.isOneRMPR, $0.isVolumePR, $0.isRepPR] } } }
    }

    @Test func scopedPassMatchesFullPassAndLeavesOtherExercisesAlone() throws {
        let ctx = try makeContext()
        let press = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        let pull = Exercise(name: "Pull Up (Assisted)", category: .assistedBodyweight, bodyPart: .back)
        ctx.insert(press); ctx.insert(pull)
        var workouts: [Workout] = []
        var seed: UInt64 = 42
        func next(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) % n }
        for day in 0..<30 {
            let start = Date(timeIntervalSince1970: 1_700_000_000 + Double(day) * 86_400)
            let w = Workout(name: "W\(day)", startedAt: start, endedAt: start.addingTimeInterval(600))
            ctx.insert(w)
            for (order, ex) in (day % 3 == 0 ? [press, pull] : [day % 2 == 0 ? press : pull]).enumerated() {
                let e = WorkoutExercise(order: order, exercise: ex)
                w.entries.append(e)
                for i in 0..<(2 + next(3)) {
                    e.sets.append(SetEntry(order: i, type: next(6) == 0 ? .warmup : .normal, weight: Double(60 + 5 * next(8)),
                                           reps: 4 + next(10), completedAt: start))
                }
            }
            workouts.append(w)
        }
        try ctx.save()
        try Stats.recomputePRs(in: ctx)
        let full = flags(workouts)
        #expect(full.joined().contains(true) && full.joined().contains(false)) // the sample has both outcomes

        for set in workouts.flatMap({ $0.entries.flatMap(\.sets) }) {
            set.isWeightPR = true; set.isOneRMPR = true; set.isVolumePR = true; set.isRepPR = true
        }
        try Stats.recomputePRs(for: [press, press], in: ctx) // duplicates are harmless
        let pressOnly = workouts.flatMap { $0.sortedEntries.filter { $0.exercise === pull }.flatMap(\.sets) }
        #expect(pressOnly.allSatisfy { $0.isWeightPR && $0.isRepPR }) // pull untouched
        try Stats.recomputePRs(for: [pull], in: ctx)
        #expect(flags(workouts) == full)
    }
}

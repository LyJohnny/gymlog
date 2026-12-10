import Foundation
import SwiftData
import Testing
@testable import GymCore

private func at(_ s: String) -> Date { StrongColumns.dateFormatter(newYork).date(from: s)! }

@discardableResult
private func add(_ ctx: ModelContext, _ exercise: Exercise, _ start: String, _ sets: [(Double, Int)],
                 name: String? = nil, finished: Bool = true) -> Workout {
    let w = Workout(name: name ?? exercise.name, startedAt: at(start), endedAt: finished ? at(start).addingTimeInterval(600) : nil)
    ctx.insert(w)
    let e = WorkoutExercise(order: 0, exercise: exercise)
    w.entries.append(e)
    for (i, s) in sets.enumerated() { e.sets.append(SetEntry(order: i, weight: s.0, reps: s.1, completedAt: w.startedAt)) }
    return w
}

@Suite struct HistoryStatsTests {
    @Test func timesPerformedCountsFinishedWorkoutsOnly() throws {
        let ctx = try makeContext()
        let a = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        let b = Exercise(name: "Leg Curl (Machine)", category: .machine, bodyPart: .legs)
        let unused = Exercise(name: "Never Done", category: .machine, bodyPart: .other)
        [a, b, unused].forEach(ctx.insert)
        add(ctx, a, "2026-01-01 10:00:00", [(90, 8)])
        add(ctx, a, "2026-01-02 10:00:00", [(90, 8)])
        add(ctx, b, "2026-01-02 11:00:00", [(50, 10)])
        add(ctx, a, "2026-01-03 10:00:00", [(90, 8)], finished: false)
        try ctx.save()
        let counts = HistoryStats.timesPerformed(in: ctx)
        #expect(counts["Chest Press (Machine)"] == 2)
        #expect(counts["Leg Curl (Machine)"] == 1)
        #expect(counts["Never Done"] == nil)
    }

    @Test func sessionPointsOldestFirstAndNoOneRMOver12Reps() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        ctx.insert(ex)
        add(ctx, ex, "2026-02-01 10:00:00", [(50, 15), (50, 14)])
        add(ctx, ex, "2026-01-01 10:00:00", [(90, 10), (100, 5)])
        try ctx.save()
        let points = HistoryStats.sessionPoints(for: ex)
        #expect(points.count == 2)
        #expect(points[0].date == at("2026-01-01 10:00:00"))
        #expect(points[0].maxWeight == 100)
        #expect(points[0].volume == 900 + 500)
        #expect(points[0].bestOneRM == 90.0 * 36 / 27) // 90x10 (120) beats 100x5 (112.5)
        #expect(points[1].bestOneRM == nil)
        #expect(points[1].bestSetReps == 15)
    }

    @Test func repBestsActualAndPredicted() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        ctx.insert(ex)
        add(ctx, ex, "2026-01-01 10:00:00", [(90, 10), (95, 10), (100, 5), (40, 20)])
        try ctx.save()
        let rows = HistoryStats.repBests(for: ex)
        #expect(rows.count == 12)
        #expect(rows[9].actualWeight == 95)
        #expect(rows[4].actualWeight == 100)
        #expect(rows[0].actualWeight == nil)
        let oneRM = 95.0 * 36 / 27 // 126.67 beats 100x5 (112.5); 40x20 has no 1RM
        #expect(rows[0].predictedWeight == oneRM)
        #expect(abs(rows[11].predictedWeight! - oneRM * 25 / 36) < 0.0001)
    }

    @Test func emptyExerciseHasNoPointsAndEmptyRepRows() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Never Done", category: .machine, bodyPart: .other)
        ctx.insert(ex)
        try ctx.save()
        #expect(HistoryStats.sessionPoints(for: ex).isEmpty)
        #expect(HistoryStats.repBests(for: ex).allSatisfy { $0.actualWeight == nil && $0.predictedWeight == nil })
    }

    @Test func searchMatchesWorkoutAndExerciseNames() throws {
        let ctx = try makeContext()
        let a = Exercise(name: "Face Pull (Cable)", category: .cable, bodyPart: .shoulders)
        let b = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        [a, b].forEach(ctx.insert)
        let w1 = add(ctx, a, "2026-01-01 10:00:00", [(40, 11)], name: "Cable Face Pull (rear delts)")
        let w2 = add(ctx, b, "2026-01-01 11:00:00", [(90, 8)], name: "Chest Press Machine")
        add(ctx, a, "2026-01-02 10:00:00", [(40, 11)], name: "Rear delts", finished: false)
        try ctx.save()
        #expect(HistoryStats.workoutIDs(matching: "face pull", in: ctx) == [w1.persistentModelID])
        #expect(HistoryStats.workoutIDs(matching: "PRESS", in: ctx) == [w2.persistentModelID])
        #expect(HistoryStats.workoutIDs(matching: "  ", in: ctx).isEmpty)
    }
}

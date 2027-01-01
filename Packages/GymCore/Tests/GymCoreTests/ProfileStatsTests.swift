import Foundation
import SwiftData
import Testing
@testable import GymCore

private var cal: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.firstWeekday = 2
    c.timeZone = newYork
    return c
}

private func date(_ s: String) -> Date { StrongColumns.dateFormatter(newYork).date(from: s)! }

@discardableResult
private func workout(_ ctx: ModelContext, _ exercises: [Exercise], _ start: String, sets: Int = 3,
                     warmups: Int = 0, finished: Bool = true) -> Workout {
    let w = Workout(name: exercises[0].name, startedAt: date(start), endedAt: finished ? date(start).addingTimeInterval(600) : nil)
    ctx.insert(w)
    for (order, ex) in exercises.enumerated() {
        let e = WorkoutExercise(order: order, exercise: ex)
        w.entries.append(e)
        for i in 0..<warmups { e.sets.append(SetEntry(order: i, type: .warmup, weight: 20, reps: 10, completedAt: w.startedAt)) }
        for i in 0..<sets { e.sets.append(SetEntry(order: warmups + i, weight: 100, reps: 10, completedAt: w.startedAt)) }
    }
    return w
}

@Suite struct ProfileStatsTests {
    let now = date("2026-12-10 12:00:00") // Thursday; week starts Mon Dec 7

    @Test func totalsCountFinishedWorkoutsAndDistinctDays() throws {
        let ctx = try makeContext()
        let chest = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        ctx.insert(chest)
        workout(ctx, [chest], "2026-12-08 10:00:00", sets: 2)
        workout(ctx, [chest], "2026-12-08 10:15:00", sets: 1, warmups: 2)
        workout(ctx, [chest], "2026-12-09 10:00:00", sets: 1)
        workout(ctx, [chest], "2026-12-10 10:00:00", sets: 5, finished: false) // active: ignored
        let t = ProfileStats.totals(try ctx.fetch(FetchDescriptor<Workout>()), calendar: cal)
        #expect(t.workouts == 3)
        #expect(t.gymDays == 2)
        #expect(t.volume == 4 * 1000) // warm-ups excluded
        #expect(t.duration == 1800)
    }

    @Test func emptyStoreGivesZeros() throws {
        let d = ProfileStats.dashboard([], now: now, calendar: cal)
        #expect(d.totals == ProfileTotals())
        #expect(d.goalWeeks.count == 13 && d.firstWorkout == nil && d.liftTrends.isEmpty)
        #expect(d.topExercises.isEmpty && d.muscles.isEmpty)
        #expect(d.weeks.count == 12 && d.weeks.allSatisfy { $0.workouts == 0 })
    }

    @Test func topExercisesBySessionsThenName() throws {
        let ctx = try makeContext()
        let names = ["A", "B", "C", "D", "E", "F"]
        let ex = names.map { Exercise(name: $0, category: .machine, bodyPart: .other) }
        ex.forEach(ctx.insert)
        // F 3 sessions, B 2, the rest 1; one workout repeats A twice (counts once).
        for _ in 0..<3 { workout(ctx, [ex[5]], "2026-11-01 10:00:00") }
        workout(ctx, [ex[1]], "2026-11-02 10:00:00"); workout(ctx, [ex[1]], "2026-11-03 10:00:00")
        workout(ctx, [ex[0], ex[0]], "2026-11-04 10:00:00")
        workout(ctx, [ex[2]], "2026-11-05 10:00:00"); workout(ctx, [ex[3]], "2026-11-06 10:00:00")
        workout(ctx, [ex[4]], "2026-11-07 10:00:00")
        let top = ProfileStats.topExercises(try ctx.fetch(FetchDescriptor<Workout>()))
        #expect(top.map(\.name) == ["F", "B", "A", "C", "D"])
        #expect(top.map(\.sessions) == [3, 2, 1, 1, 1])
    }

    @Test func gymDaysInMonthUsesCalendarMonthBoundaries() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Row", category: .machine, bodyPart: .back)
        ctx.insert(ex)
        workout(ctx, [ex], "2026-11-30 23:30:00")
        workout(ctx, [ex], "2026-12-01 00:10:00")
        workout(ctx, [ex], "2026-12-01 18:00:00")
        workout(ctx, [ex], "2026-12-09 18:00:00")
        workout(ctx, [ex], "2027-01-01 08:00:00")
        #expect(ProfileStats.gymDaysInMonth(try ctx.fetch(FetchDescriptor<Workout>()), now: now, calendar: cal) == 2)
    }

    @Test func bodyPartSetsThisWeekVsFourWeekAverage() throws {
        let ctx = try makeContext()
        let chest = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        let legs = Exercise(name: "Leg Press", category: .machine, bodyPart: .legs)
        let back = Exercise(name: "Row", category: .machine, bodyPart: .back)
        [chest, legs, back].forEach(ctx.insert)
        workout(ctx, [chest], "2026-12-07 00:05:00", sets: 4, warmups: 1) // this week (Monday just after midnight)
        workout(ctx, [legs], "2026-12-10 09:00:00", sets: 3)              // this week
        workout(ctx, [chest], "2026-12-06 23:55:00", sets: 8)             // previous week (Sunday night)
        workout(ctx, [back], "2026-11-09 10:00:00", sets: 4)              // 4th week back: included
        workout(ctx, [back], "2026-11-08 10:00:00", sets: 40)             // 5th week back: excluded
        workout(ctx, [legs], "2026-12-11 09:00:00", sets: 3, finished: false) // active: excluded
        let rows = ProfileStats.bodyPartSets(try ctx.fetch(FetchDescriptor<Workout>()), now: now, calendar: cal)
        #expect(rows == [
            BodyPartSets(bodyPart: .chest, thisWeek: 4, average: 2),
            BodyPartSets(bodyPart: .legs, thisWeek: 3, average: 0),
            BodyPartSets(bodyPart: .back, thisWeek: 0, average: 1),
        ])
    }

    @Test func loadDashboardRunsOnBackgroundContext() async throws {
        let container = try GymStore.makeContainer(inMemory: true)
        let ctx = ModelContext(container)
        let ex = Exercise(name: "Row", category: .machine, bodyPart: .back)
        ctx.insert(ex)
        workout(ctx, [ex], "2026-12-08 10:00:00")
        workout(ctx, [ex], "2026-12-01 10:00:00")
        try ctx.save()
        let d = try await ProfileStats.loadDashboard(container: container, now: now, calendar: cal)
        #expect(d.totals.workouts == 2)
        #expect(d.weeks.last?.gymDays == 1)
        #expect(d.topExercises == [ExerciseUsage(name: "Row", sessions: 2)])
    }
}

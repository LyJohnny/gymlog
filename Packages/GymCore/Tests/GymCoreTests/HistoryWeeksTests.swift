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
private func workout(_ ctx: ModelContext, _ ex: Exercise, _ start: String, minutes: Double = 10, sets: Int = 3,
                     warmups: Int = 0, finished: Bool = true) -> Workout {
    let s = date(start)
    let w = Workout(name: ex.name, startedAt: s, endedAt: finished ? s.addingTimeInterval(minutes * 60) : nil)
    ctx.insert(w)
    let e = WorkoutExercise(order: 0, exercise: ex)
    w.entries.append(e)
    for i in 0..<warmups { e.sets.append(SetEntry(order: i, type: .warmup, weight: 20, reps: 10, completedAt: s)) }
    for i in 0..<sets { e.sets.append(SetEntry(order: warmups + i, weight: 100, reps: 10, completedAt: s)) }
    return w
}

@Suite struct HistoryWeeksTests {
    @Test func weeksNewestFirstIncludingEmptyOnes() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Row", category: .machine, bodyPart: .back)
        ctx.insert(ex)
        workout(ctx, ex, "2026-11-16 18:00:00", sets: 2, warmups: 1) // Mon
        workout(ctx, ex, "2026-11-16 18:20:00", sets: 3)
        workout(ctx, ex, "2026-11-22 23:50:00", sets: 1)             // Sun, same week
        workout(ctx, ex, "2026-12-07 00:01:00", sets: 4)             // Mon two weeks later
        workout(ctx, ex, "2026-12-09 10:00:00", sets: 9, finished: false)
        let weeks = HistoryWeeks.summaries(try ctx.fetch(FetchDescriptor<Workout>()), now: date("2026-12-10 12:00:00"), calendar: cal)
        #expect(weeks.map(\.weekStart) == ["2026-12-07", "2026-11-30", "2026-11-23", "2026-11-16"].map { date("\($0) 00:00:00") })
        #expect(weeks[0].totals == PeriodTotals(gymDays: 1, workouts: 1, sets: 4, volume: 4000))
        #expect(weeks[1].totals == PeriodTotals() && weeks[1].trainedDays == Array(repeating: false, count: 7))
        #expect(weeks[3].totals == PeriodTotals(gymDays: 2, workouts: 3, sets: 6, volume: 6000))
        #expect(weeks[3].trainedDays == [true, false, false, false, false, false, true])
    }

    @Test func emptyStoreHasNoWeeks() {
        #expect(HistoryWeeks.summaries([], now: Date(), calendar: cal).isEmpty)
    }

    @Test func dstWeeksAreNeitherSkippedNorDoubled() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Row", category: .machine, bodyPart: .back)
        ctx.insert(ex)
        workout(ctx, ex, "2026-10-19 10:00:00")
        workout(ctx, ex, "2026-11-01 23:30:00") // Sunday after fall-back: week of Oct 26
        workout(ctx, ex, "2026-11-02 00:30:00")
        let weeks = HistoryWeeks.summaries(try ctx.fetch(FetchDescriptor<Workout>()), now: date("2026-11-03 12:00:00"), calendar: cal)
        #expect(weeks.map(\.weekStart) == ["2026-11-02", "2026-10-26", "2026-10-19"].map { date("\($0) 00:00:00") })
        #expect(weeks[1].trainedDays.last == true && weeks[1].totals.workouts == 1)
    }

    @Test func daySummaryCountsWorkoutsSetsAndVisitLength() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Row", category: .machine, bodyPart: .back)
        ctx.insert(ex)
        let a = workout(ctx, ex, "2026-12-08 18:00:00", minutes: 12, sets: 4, warmups: 2)
        let b = workout(ctx, ex, "2026-12-08 18:40:00", minutes: 12, sets: 3)
        let s = HistoryWeeks.daySummary([a, b], calendar: cal)
        #expect(s.workouts == 2 && s.sets == 7 && s.duration == 24 * 60) // not the 52 min span
        // Paused time is left out: 10 min, paused 2 h, resumed, 5 more min = 15 min.
        let c = workout(ctx, ex, "2026-12-09 10:00:00", minutes: 135, sets: 1)
        c.pausedSeconds = 120 * 60
        #expect(HistoryWeeks.daySummary([c], calendar: cal).duration == 15 * 60)
    }

    @Test func editedTimesReplaceRecordedPausesOnlyWhenChanged() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Row", category: .machine, bodyPart: .back)
        ctx.insert(ex)
        let w = workout(ctx, ex, "2026-12-08 13:00:00", minutes: 150, sets: 1)
        w.pausedSeconds = 2 * 3600
        w.pauseSpans = [date("2026-12-08 13:10:00"), date("2026-12-08 15:10:00")]
        HistoryEdit.applyTimes(to: w, start: w.startedAt, end: w.endedAt!) // untouched: pauses kept
        #expect(w.duration() == 30 * 60)
        HistoryEdit.applyTimes(to: w, start: date("2026-12-08 13:00:00"), end: date("2026-12-08 14:30:00"))
        #expect(w.duration() == 90 * 60)
    }

    @Test func loadRunsOnBackgroundContext() async throws {
        let container = try GymStore.makeContainer(inMemory: true)
        let ctx = ModelContext(container)
        let ex = Exercise(name: "Row", category: .machine, bodyPart: .back)
        ctx.insert(ex)
        workout(ctx, ex, "2026-12-08 10:00:00")
        try ctx.save()
        let weeks = try await HistoryWeeks.load(container: container, now: date("2026-12-10 12:00:00"), calendar: cal)
        #expect(weeks.count == 1 && weeks[0].totals.sets == 3)
    }
}

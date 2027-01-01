import Foundation
import SwiftData
import Testing
@testable import GymCore

/// The precomputed / background versions behind History and Exercises show exactly what the old per-redraw code did,
/// on the real export (1,349 workouts).
@Suite @MainActor struct HistorySpeedTests {
    private func imported() throws -> ModelContext {
        let ctx = try makeContext()
        _ = try StrongCSVImporter.run(String(contentsOf: realCSVURL, encoding: .utf8), context: ctx, timeZone: .current)
        try ctx.save()
        return ctx
    }

    private func finished(_ ctx: ModelContext) throws -> [Workout] {
        try ctx.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil },
                                               sortBy: [SortDescriptor(\.startedAt, order: .reverse)]))
    }

    // The code HistoryView ran on every redraw before the cache.
    private func oldMonths(_ workouts: [Workout], _ sets: [Set<PersistentIdentifier>]) -> [[(Date, [UUID])]] {
        let cal = Stats.calendar
        var result: [(month: Date, days: [(Date, [UUID])])] = []
        for w in workouts where sets.allSatisfy({ $0.contains(w.persistentModelID) }) {
            let day = cal.startOfDay(for: w.startedAt), month = cal.dateInterval(of: .month, for: day)!.start
            if result.last?.month != month { result.append((month, [])) }
            let m = result.count - 1
            if result[m].days.last?.0 != day { result[m].days.append((day, [])) }
            result[m].days[result[m].days.count - 1].1.append(w.id)
        }
        return result.map(\.days)
    }

    private func oldDays(inWeek weekStart: Date, _ workouts: [Workout]) -> [(Date, [UUID])] {
        let cal = Stats.calendar
        let end = cal.date(byAdding: .weekOfYear, value: 1, to: weekStart)!
        let list = workouts.filter { $0.startedAt >= weekStart && $0.startedAt < end }
        return Dictionary(grouping: list) { cal.startOfDay(for: $0.startedAt) }
            .map { ($0.key, $0.value.sorted { $0.startedAt < $1.startedAt }.map(\.id)) }
            .sorted { $0.0 < $1.0 }
    }

    private func flat(_ days: [(Date, [UUID])]) -> [String] { days.map { "\($0.0) \($0.1)" } }
    private func flat(_ days: [HistoryGroups.Day]) -> [String] { days.map { "\($0.date) \($0.workouts.map(\.id))" } }

    @Test func groupsEqualTheOldComputation() throws {
        let ctx = try imported()
        let workouts = try finished(ctx)
        #expect(workouts.count > 1300)
        let groups = HistoryGroups()
        // Every week of the export, plus an empty one before it.
        let weeks = HistoryWeeks.summaries(workouts).map(\.weekStart)
        #expect(weeks.count > 50)
        var withDays = 0
        for week in weeks + [Stats.calendar.date(byAdding: .weekOfYear, value: -1, to: weeks.last!)!] {
            let days = groups.days(inWeek: week, of: workouts)
            #expect(flat(days) == flat(oldDays(inWeek: week, workouts)))
            if !days.isEmpty { withDays += 1 }
            for d in days { #expect(groups.workouts(on: d.date, of: workouts).map(\.id) == d.workouts.map(\.id)) }
        }
        #expect(withDays > 50)
        let ches = HistoryStats.workoutIDs(matching: "ches", in: ctx)
        let legs = HistoryStats.workoutIDs(.bodyPart(.legs), in: ctx)
        #expect(!ches.isEmpty && !legs.isEmpty && ches != legs)
        for sets in [[], [ches], [legs], [ches, legs], [[]], []] {
            #expect(groups.months(workouts, in: sets).flatMap { flat($0.days) } == oldMonths(workouts, sets).flatMap { flat($0) })
            #expect(groups.months(workouts, in: sets).count == oldMonths(workouts, sets).count)
        }
    }

    @Test func groupsFollowAddedRemovedAndMovedWorkouts() throws {
        let ctx = try imported()
        var workouts = try finished(ctx)
        let groups = HistoryGroups()
        func check() {
            #expect(groups.months(workouts).flatMap { flat($0.days) } == oldMonths(workouts, []).flatMap { flat($0) })
        }
        check()
        workouts.remove(at: 3)
        check()
        workouts.insert(Workout(name: "New", startedAt: workouts[0].startedAt.addingTimeInterval(3600), endedAt: .now), at: 0)
        check()
        // Same list, one start moved a day later: needs `invalidate` (HistoryView calls it after every save).
        workouts[0].startedAt.addTimeInterval(86400)
        groups.invalidate()
        check()
    }

    @Test func exerciseSessionsEqualTheOldRows() async throws {
        let ctx = try imported()
        var rows = 0, warmupsSeen = false
        for exercise in try ctx.fetch(FetchDescriptor<Exercise>()) {
            // What ExerciseHistoryList computed in its body.
            let old = Stats.history(for: exercise).map { entry -> String in
                let sets = entry.sortedSets
                let first = Stats.isFirstSession(entry) // no records shown on an exercise's first session
                let lines = sets.enumerated().map { i, set -> String in
                    if set.type == .warmup { warmupsSeen = true }
                    let one = Stats.oneRepMax(weight: set.weight ?? 0, reps: set.reps ?? 0)
                        .flatMap { $0 > 0 && set.type != .warmup ? "1RM \(Fmt.weight($0.rounded()))" : nil } ?? ""
                    let n = sets[..<i].filter { $0.type != .warmup }.count + 1
                    return "\(set.id) \(set.type) \(n) \(Fmt.set(weight: set.weight, reps: set.reps)) \(set.isPR && !first) \(one)"
                }
                return "\(entry.workout!.name) \(entry.workout!.startedAt) \(lines)"
            }
            let summary = await HistoryStats.summary(exerciseID: exercise.id, container: ctx.container)
            let new = summary.sessions.map { s in
                "\(s.workoutName) \(s.date) \(s.sets.map { "\($0.id) \($0.type) \($0.number) \($0.text) \($0.isPR) \($0.oneRM ?? "")" })"
            }
            #expect(new == old, "\(exercise.name)")
            #expect(summary.points == HistoryStats.sessionPoints(for: exercise))
            #expect(summary.repBests == HistoryStats.repBests(for: exercise))
            #expect(summary.records == Stats.records(for: exercise))
            rows += new.count
        }
        #expect(rows > 1300)
        if !warmupsSeen { print("no warm-ups in the export; numbering with warm-ups is covered below") }
    }

    @Test func warmupsDoNotCountInSetNumbers() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Row", category: .machine, bodyPart: .back)
        ctx.insert(ex)
        let w = Workout(name: "Row", startedAt: .now, endedAt: .now)
        ctx.insert(w)
        let e = WorkoutExercise(order: 0, exercise: ex)
        w.entries.append(e)
        for (i, t) in [SetType.warmup, .normal, .warmup, .drop, .normal].enumerated() {
            e.sets.append(SetEntry(order: i, type: t, weight: 90, reps: 9, completedAt: .now))
        }
        let lines = HistoryStats.sessions(for: ex)[0].sets
        #expect(lines.map(\.number) == [1, 1, 2, 2, 3])
        #expect(lines.map(\.oneRM) == [nil, "1RM 116", nil, "1RM 116", "1RM 116"])
    }

    // MARK: Search order

    /// Types like a person: each keystroke cancels the search before it, as `.task(id:)` does. Only the last query's
    /// results may arrive, whichever search is slower.
    @Test func fastTypingEndsOnTheLastQuery() async throws {
        let ctx = try imported()
        let container = ctx.container
        for gap in [0, 1, 5, 20, 60] {
            var shown: [(String, Set<PersistentIdentifier>)] = []
            var task: Task<Void, Never>?
            for q in ["c", "ch", "che", "ches", "chest", "chest p"] {
                task?.cancel()
                task = Task { @MainActor in
                    if let ids = try? await HistoryStats.search(.text(q), debounce: .milliseconds(10), container: container) {
                        shown.append((q, ids))
                    }
                }
                try await Task.sleep(for: .milliseconds(gap))
            }
            await task?.value
            try await Task.sleep(for: .milliseconds(150)) // a late, stale result would land here
            #expect(shown.last?.0 == "chest p")
            #expect(shown.last?.1 == HistoryStats.workoutIDs(matching: "chest p", in: ctx))
            #expect(shown.map(\.0) == shown.map(\.0).sorted { $0.count < $1.count })
        }
    }

    @Test func aSearchCancelledWhileRunningThrows() async throws {
        let container = try imported().container
        let running = Task { try await HistoryStats.search(.text("e"), container: container) }
        running.cancel()
        await #expect(throws: CancellationError.self) { try await running.value }
        let debouncing = Task { try await HistoryStats.search(.text("e"), debounce: .seconds(30), container: container) }
        debouncing.cancel()
        await #expect(throws: CancellationError.self) { try await debouncing.value }
    }

    @Test func filtersMatchTheOldLookup() throws {
        let ctx = try imported()
        for part in BodyPart.allCases {
            let old = try finished(ctx).filter { $0.entries.contains { $0.exercise?.bodyPart == part } }.map(\.persistentModelID)
            #expect(HistoryStats.workoutIDs(.bodyPart(part), in: ctx) == Set(old))
        }
        let name = "Chest Press (Machine)"
        let old = try finished(ctx).filter { $0.entries.contains { $0.exercise?.name == name } }.map(\.persistentModelID)
        #expect(!old.isEmpty && HistoryStats.workoutIDs(.exercise(name), in: ctx) == Set(old))
    }
}

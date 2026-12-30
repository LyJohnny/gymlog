import Foundation
import SwiftData
import Testing
@testable import GymCore

private var cal: Calendar {
    var c = Stats.calendar
    c.timeZone = newYork
    return c
}

private func date(_ s: String) -> Date { StrongColumns.dateFormatter(newYork).date(from: s)! }

private func period(_ kind: RecapKind, _ day: String) -> RecapPeriod {
    .containing(date("\(day) 12:00:00"), kind: kind, calendar: cal)
}

/// Recaps of the real export give the numbers counted straight from the CSV (docs/PLAN-RECAP-HEALTH.md).
@Suite(.serialized) struct RecapRealDataTests {
    let now = date("2026-12-29 12:00:00")

    private func imported() throws -> ModelContext {
        let ctx = try makeContext()
        _ = try StrongCSVImporter.run(String(contentsOf: realCSVURL, encoding: .utf8), context: ctx, timeZone: newYork)
        try ctx.save()
        return ctx
    }

    @Test func numbersMatchTheFile() throws {
        let workouts = try imported().fetch(FetchDescriptor<Workout>())
        func check(_ kind: RecapKind, _ day: String, _ totals: PeriodTotals, reps: Int, sourceLocation: SourceLocation = #_sourceLocation) {
            let s = RecapStats.summary(workouts, period: period(kind, day), calendar: cal)
            #expect(s.totals == totals, sourceLocation: sourceLocation)
            #expect(s.reps == reps, sourceLocation: sourceLocation)
            #expect(s.trainedDays.count == totals.gymDays, sourceLocation: sourceLocation)
            #expect(s.buckets.reduce(0) { $0 + $1.sets } == totals.sets, sourceLocation: sourceLocation)
            #expect(s.buckets.reduce(0) { $0 + $1.gymDays } == totals.gymDays, sourceLocation: sourceLocation)
        }
        check(.year, "2026-06-01", PeriodTotals(gymDays: 113, workouts: 498, sets: 2146, volume: 1_333_775), reps: 20_112)
        check(.year, "2025-06-01", PeriodTotals(gymDays: 119, workouts: 557, sets: 2382, volume: 1_344_350), reps: 23_507)
        check(.month, "2026-11-15", PeriodTotals(gymDays: 6, workouts: 24, sets: 100, volume: 71_145), reps: 984)
        check(.month, "2026-10-15", PeriodTotals(gymDays: 12, workouts: 50, sets: 209, volume: 137_680), reps: 2028)
        check(.week, "2026-11-23", PeriodTotals(gymDays: 2, workouts: 8, sets: 32, volume: 24_625), reps: 317)
    }

    @Test func theYear2026() throws {
        let workouts = try imported().fetch(FetchDescriptor<Workout>())
        let s = RecapStats.summary(workouts, period: period(.year, "2026-06-01"), calendar: cal)
        #expect(s.topExercises.first?.name == "Lateral Raise (Cable)" && s.topExercises.first?.sets == 274)
        #expect(s.busiestWeekday == 4) // Wednesday
        #expect(s.buckets.count == 12)
        // Real sets, checked by a script over the CSV.
        #expect(s.gains.prefix(3).map(\.name) == ["Seated Row (Cable)", "Hip Adductor (Machine)", "Triceps Extension"])
        #expect(s.gains.prefix(3).map(\.from) == [LiftSet(weight: 85, reps: 10), LiftSet(weight: 100, reps: 15), LiftSet(weight: 50, reps: 7)])
        #expect(s.gains.prefix(3).map(\.to) == [LiftSet(weight: 100, reps: 8), LiftSet(weight: 115, reps: 15), LiftSet(weight: 60, reps: 11)])
        #expect(s.gains.prefix(3).map(\.sessions) == [38, 38, 34])
        // One heavy day at the end does not count: 155 lb on Hack Squat was a single session.
        #expect(!s.gains.contains { $0.name == "Hack Squat" })
        let october = RecapStats.summary(workouts, period: period(.month, "2026-10-15"), calendar: cal).gains
        #expect(october.map(\.name) == ["Hip Adductor (Machine)", "Chest Press (Machine)", "Preacher Curl (Machine)"])
        #expect(october.last?.from == LiftSet(weight: 70, reps: 10) && october.last?.to == LiftSet(weight: 70, reps: 12))
        #expect(!s.gains.contains { $0.name.contains("Assisted") || $0.name == "Leg Press" }) // help, not load; 1 session
        #expect(!s.records.isEmpty && s.records.allSatisfy { !$0.kinds.isEmpty && Set($0.kinds).isSubset(of: ["1RM", "Weight"]) })
        #expect(s.activeTime > 0)
        print("2026: active \(Fmt.duration(s.activeTime)), hour \(s.usualStartHour ?? -1), run \(s.longestWeekRun), break \(s.longestBreakDays), records \(s.records.count), gains \(s.gains.map { "\($0.name) \($0.from.weight)x\($0.from.reps)>\($0.to.weight)x\($0.to.reps) \($0.sessions)" })")
        for kind in RecapKind.allCases {
            print(RecapStats.headline(RecapStats.recap(workouts, period: period(kind, "2026-12-29"), now: now, calendar: cal), now: now, calendar: cal))
        }
    }

    @Test func forgottenWorkoutsDoNotCountAsHours() throws {
        let workouts = try imported().fetch(FetchDescriptor<Workout>())
        let s = RecapStats.summary(workouts, period: period(.year, "2024-06-01"), calendar: cal)
        let raw = WorkoutPause.activeTime(of: workouts.filter { s.period.contains($0.startedAt) })
        #expect(s.activeTime < raw - 4 * 3600)
    }

    /// His case now: nothing since Dec 11.
    @Test func thisWeekIsEmptyAndPointsBack() throws {
        let workouts = try imported().fetch(FetchDescriptor<Workout>())
        let r = RecapStats.recap(workouts, period: period(.week, "2026-12-29"), now: now, calendar: cal)
        #expect(r.current.isEmpty && r.previous == nil)
        #expect(r.lastActive == period(.week, "2026-12-11"))
        #expect(RecapStats.headline(r, now: now, calendar: cal) == "No workouts this week. Last workout: Dec 11.")
    }

    /// `load` reads two periods, not everything: same answer as from all workouts, from a store file, for every kind.
    @Test func loadEqualsTheFullComputation() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "recap-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let container = try ModelContainer(for: GymStore.schema, configurations: GymStore.configuration(url: folder.appending(path: "a.store")))
        let ctx = ModelContext(container)
        _ = try StrongCSVImporter.run(String(contentsOf: realCSVURL, encoding: .utf8), context: ctx, timeZone: newYork)
        try ctx.save()
        let all = try ctx.fetch(FetchDescriptor<Workout>())
        for (kind, day) in [(RecapKind.week, "2026-11-23"), (.week, "2026-12-29"), (.month, "2026-11-15"), (.month, "2024-05-15"),
                            (.year, "2026-06-01"), (.year, "2020-06-01")] {
            let p = period(kind, day)
            let begin = ContinuousClock.now
            let loaded = try await RecapStats.load(container: container, period: p, now: now, calendar: cal) { MuscleCoverage.muscles(for: $0, media: nil) }
            print("load \(kind) \(day): \(ContinuousClock.now - begin)")
            #expect(loaded == RecapStats.recap(all, period: p, now: now, calendar: cal) { MuscleCoverage.muscles(for: $0, media: nil) })
        }

        // Everything is deleted while the recap is being read (`muscles` runs in the middle of it).
        let deleted = Deleted()
        let recap = try await RecapStats.load(container: container, period: period(.year, "2026-06-01"), now: now, calendar: cal) { _ in
            deleted.once {
                let other = ModelContext(container)
                for w in (try? other.fetch(FetchDescriptor<Workout>())) ?? [] { other.delete(w) }
                try? other.save()
            }
            return nil
        }
        #expect(recap.current.totals.workouts == 498)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<Workout>()) == 0)
    }

    @Test func aFullYearIsFast() throws {
        let ctx = try imported()
        let fresh = ModelContext(ctx.container) // nothing loaded yet
        let p = period(.year, "2026-06-01")
        let time = try ContinuousClock().measure {
            let s = RecapStats.summary(try fresh.fetch(FetchDescriptor<Workout>()), period: p, calendar: cal)
            #expect(s.totals.workouts == 498)
        }
        print("year summary: \(time)")
        #expect(time < .milliseconds(500))
    }
}

private final class Deleted: @unchecked Sendable {
    private var done = false
    func once(_ work: () -> Void) {
        guard !done else { return }
        done = true
        work()
    }
}

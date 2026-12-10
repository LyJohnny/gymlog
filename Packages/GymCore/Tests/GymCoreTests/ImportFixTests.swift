import Foundation
import SwiftData
import Testing
@testable import GymCore

/// Verifier findings 2026-12-10 (docs/VERIFIER_FINDINGS.md), rows 1, 4, 5, 7, 8: one test per scenario.
@Suite(.serialized) struct ImportFixTests {
    private func workouts(_ ctx: ModelContext) throws -> [Workout] {
        try ctx.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)]))
    }

    private func prFlags(_ ctx: ModelContext) throws -> [String] {
        try workouts(ctx).map { w in
            "\(w.startedAt.timeIntervalSince1970):" + w.sortedEntries.flatMap(\.sortedSets)
                .map { "\($0.isWeightPR ? 1 : 0)\($0.isOneRMPR ? 1 : 0)\($0.isVolumePR ? 1 : 0)\($0.isRepPR ? 1 : 0)" }
                .joined(separator: ",")
        }
    }

    // MARK: Row 4

    @Test func row4_hugeOrNonFiniteRepsDoNotCrash() throws {
        let csv = header + """
        2025-01-01 10:00:00,"A",1m,"B",1,50,1e20,0,0,,,
        2025-01-01 10:00:00,"A",1m,"B",2,50,inf,0,0,,,
        2025-01-01 10:00:00,"A",1m,"B",3,50,nan,0,0,,,
        2025-01-01 10:00:00,"A",1m,"B",Rest Timer,0,0,0,1e300,,,
        """
        let ctx = try makeContext()
        let s = try StrongCSVImporter.run(csv, context: ctx, timeZone: newYork)
        #expect(s.sets == 3)
        let sets = try workouts(ctx)[0].sortedEntries[0].sortedSets
        #expect(sets.map(\.reps) == [nil, nil, nil])
        #expect(sets.map(\.restSeconds) == [0, 0, 0])
    }

    // MARK: Row 7

    @Test func row7_implausibleValuesBecomeNilAndEmptyExerciseRowsAreSkipped() throws {
        let csv = header + """
        2025-11-03 10:00:00,"Neg",10m,"Leg Curls",1,-50,-10,-3,-4,,,-1
        2025-11-03 10:01:00,"Huge",10m,"Leg Curls",1,99999,100000,0,90000,,,
        2025-11-03 10:01:00,"Huge",10m,"Leg Curls",2,40,8,0,0,,,
        2025-11-03 10:02:00,"Rest",10m,"Leg Curls",1,50,10,0,0,,,
        2025-11-03 10:02:00,"Rest",10m,"Leg Curls",Rest Timer,0,0,0,-90,,,
        2025-11-03 10:02:00,"Rest",10m,"Leg Curls",2,50,10,0,0,,,
        2025-11-03 10:02:00,"Rest",10m,"Leg Curls",Rest Timer,0,0,0,4000,,,
        2025-11-03 10:03:00,"Bad dur",-5h,"Leg Curls",1,50,10,0,0,,,
        2025-11-03 10:04:00,"Long dur",30h,"Leg Curls",1,50,10,0,0,,,
        2025-11-03 10:05:00,"   ",10m,"",1,50,10,0,0,,,
        2025-11-03 10:05:00,"   ",10m,"",Rest Timer,0,0,0,60,,,
        """
        let ctx = try makeContext()
        let s = try StrongCSVImporter.run(csv, context: ctx, timeZone: newYork)
        #expect(s.workouts == 5)
        #expect(s.skippedRows == 2)
        let ws = try workouts(ctx)
        #expect(ws.map(\.name) == ["Neg", "Huge", "Rest", "Bad dur", "Long dur"])
        let neg = ws[0].sortedEntries[0].sortedSets[0]
        #expect(neg.weight == nil && neg.reps == nil && neg.distance == nil && neg.seconds == nil && neg.rpe == nil)
        let huge = ws[1].sortedEntries[0].sortedSets
        #expect(huge[0].weight == nil && huge[0].reps == nil && huge[0].seconds == nil)
        #expect(!huge[0].isPR)
        #expect(huge[1].isPR) // 40 x 8 is a real PR, not beaten by the garbage row
        #expect(ws[2].sortedEntries[0].sortedSets.map(\.restSeconds) == [0, 0])
        #expect(ws[3].duration() == 0)
        #expect(ws[4].duration() == 0)
    }

    @Test func row7_historyEditorRejectsNegativeAndAbsurdValues() {
        #expect(ValueLimits.editError(weight: "92.5", reps: "8") == nil)
        #expect(ValueLimits.editError(weight: "", reps: "") == nil)
        #expect(ValueLimits.editError(weight: "2000", reps: "1000") == nil)
        for (w, r) in [("-5", "8"), ("1e9", "8"), ("nan", "8"), ("abc", "8"), ("90", "-5"), ("90", "1e9"), ("90", "1001"), ("90", "8.5")] {
            #expect(ValueLimits.editError(weight: w, reps: r) != nil, "\(w) x \(r)")
        }
        #expect(ValueLimits.editError(weight: "-5", reps: "8") == "Weight must be 0 to 2,000 lb (got \"-5\").")
    }

    // MARK: Row 5

    @Test func row5_renamedWorkoutIsNotReimported() throws {
        let text = try String(contentsOf: realCSVURL, encoding: .utf8)
        let ctx = try makeContext()
        _ = try StrongCSVImporter.run(text, context: ctx, timeZone: newYork)
        let ws = try workouts(ctx)
        ws[10].name = "Renamed"
        ws[11].name = ""
        try ctx.save()
        let again = try StrongCSVImporter.run(text, context: ctx, timeZone: newYork)
        #expect(again.workouts == 0 && again.skipped == 1349 && again.templates == 0 && again.exercises == 0)
        #expect(try count(Workout.self, ctx) == 1349)
    }

    @Test func row5_ownExportOfAppWorkoutReimportsAsSkipped() throws {
        let ctx = try makeContext()
        let e = Exercise(name: "Bench Press (Barbell)", category: .barbell, bodyPart: .chest)
        ctx.insert(e)
        let start = Date(timeIntervalSince1970: 1_765_000_000.723456) // fractional seconds (older app builds)
        let w = Workout(name: "Evening Workout", startedAt: start, endedAt: start.addingTimeInterval(3725.7))
        ctx.insert(w)
        let entry = WorkoutExercise(order: 0, exercise: e)
        w.entries.append(entry)
        entry.sets.append(SetEntry(order: 0, weight: 100, reps: 5, completedAt: start))
        try ctx.save()
        let csv = StrongCSVExporter.export([w], timeZone: newYork)
        let again = try StrongCSVImporter.run(csv, context: ctx, timeZone: newYork)
        #expect(again.workouts == 0 && again.skipped == 1)
        #expect(again.templates == 0)
    }

    @Test func row5_wholeSecondHelper() {
        let d = Date(timeIntervalSince1970: 1_765_000_000.9)
        #expect(Workout.wholeSecond(d).timeIntervalSince1970 == 1_765_000_000)
        #expect(Workout.wholeSecond(Date(timeIntervalSince1970: 5)).timeIntervalSince1970 == 5)
    }

    @Test func row5_renamedExerciseAndDeletedTemplateStayThatWay() throws {
        let text = try String(contentsOf: realCSVURL, encoding: .utf8)
        let ctx = try makeContext()
        _ = try StrongCSVImporter.run(text, context: ctx, timeZone: newYork)
        let ex = try #require(try ctx.fetch(FetchDescriptor<Exercise>()).first { $0.name == "Leg Extension (Machine)" })
        ex.name = "Leg Extension"
        let t = try #require(try ctx.fetch(FetchDescriptor<WorkoutTemplate>())
            .first { $0.sortedExercises.first?.exercise?.name == "Hip Adductor (Machine)" })
        ctx.delete(t)
        try ctx.save()
        let s = try StrongCSVImporter.run(text, context: ctx, timeZone: newYork)
        #expect(s.workouts == 0 && s.exercises == 0 && s.templates == 0)
        #expect(try count(Exercise.self, ctx) == 21)
        #expect(try count(WorkoutTemplate.self, ctx) == 20)
    }

    @Test func row5_newWorkoutWithOldExerciseNameUsesRenamedExercise() throws {
        let first = header + """
        2026-01-05 18:00:00,"Legs",10m,"Leg Extension (Machine)",1,100,10,0,0,,,
        """
        let second = first + "\n" + """
        2026-01-07 18:00:00,"Legs",12m,"Leg Extension (Machine)",1,110,10,0,0,,,
        2026-01-08 18:00:00,"Arms",12m,"Bicep Curl (Dumbbell)",1,30,10,0,0,,,
        """
        let ctx = try makeContext()
        _ = try StrongCSVImporter.run(first, context: ctx, timeZone: newYork)
        let ex = try #require(try ctx.fetch(FetchDescriptor<Exercise>()).first)
        ex.name = "Leg Extension"
        try ctx.save()
        let s = try StrongCSVImporter.run(second, context: ctx, timeZone: newYork)
        #expect(s.workouts == 2 && s.skipped == 1)
        #expect(s.exercises == 1) // only the curl is new
        #expect(try workouts(ctx)[1].sortedEntries[0].exercise?.name == "Leg Extension")
        // "Arms" is a new name: it gets a template; "Legs" already had workouts, so no second template.
        #expect(s.templates == 1)
        #expect(try ctx.fetch(FetchDescriptor<WorkoutTemplate>()).map(\.name).sorted() == ["Arms", "Legs"])
    }

    // MARK: Row 8 (importer / exporter)

    @Test func row8_sameExerciseTwiceStaysTwoEntries() throws {
        let csv = header + """
        2026-01-05 18:00:00,"Mix",30m,"Bench Press (Barbell)",1,100,5,0,0,,,
        2026-01-05 18:00:00,"Mix",30m,"Bench Press (Barbell)",2,100,5,0,0,,,
        2026-01-05 18:00:00,"Mix",30m,"Lat Pulldown (Cable)",1,90,10,0,0,,,
        2026-01-05 18:00:00,"Mix",30m,"Bench Press (Barbell)",1,80,8,0,0,,,
        """
        let ctx = try makeContext()
        _ = try StrongCSVImporter.run(csv, context: ctx, timeZone: newYork)
        let w = try workouts(ctx)[0]
        #expect(w.sortedEntries.map { $0.exercise?.name ?? "" } == ["Bench Press (Barbell)", "Lat Pulldown (Cable)", "Bench Press (Barbell)"])
        #expect(w.sortedEntries.map { $0.sets.count } == [2, 1, 1])
        let t = try #require(try ctx.fetch(FetchDescriptor<WorkoutTemplate>()).first)
        #expect(t.sortedExercises.count == 3)

        // Adjacent repeat written by our own exporter: two entries after the round trip.
        let app = try makeContext()
        let e = Exercise(name: "Bench Press (Barbell)", category: .barbell, bodyPart: .chest)
        app.insert(e)
        let start = Date(timeIntervalSince1970: 1_765_000_000)
        let aw = Workout(name: "Evening Workout", startedAt: start, endedAt: start.addingTimeInterval(600))
        app.insert(aw)
        for (order, weights) in [[45.0, 100], [50]].enumerated() {
            let entry = WorkoutExercise(order: order, exercise: e)
            aw.entries.append(entry)
            for (i, wt) in weights.enumerated() {
                entry.sets.append(SetEntry(order: i, type: i == 0 && order == 0 ? .warmup : .normal, weight: wt, reps: 5, completedAt: start))
            }
        }
        try app.save()
        let exported = StrongCSVExporter.export([aw], timeZone: newYork)
        let fresh = try makeContext()
        _ = try StrongCSVImporter.run(exported, context: fresh, timeZone: newYork)
        let back = try workouts(fresh)[0]
        #expect(back.sortedEntries.map { $0.sortedSets.map(\.weight) } == [[45, 100], [50]])
        #expect(StrongCSVExporter.export([back], timeZone: newYork) == exported)
    }

    @Test func row8_dstGapTimestampResolvesToNextValidTime() throws {
        let csv = header + """
        2025-03-09 02:30:00,"Gap",10m,"Leg Curls",1,50,10,0,0,,,
        2025-03-10 10:00:00,"Next",10m,"Leg Curls",1,50,10,0,0,,,
        """
        let ctx = try makeContext()
        let s = try StrongCSVImporter.run(csv, context: ctx, timeZone: newYork)
        #expect(s.workouts == 2)
        let df = StrongColumns.dateFormatter(newYork)
        #expect(try workouts(ctx)[0].startedAt == df.date(from: "2025-03-09 03:00:00"))
        // Idempotent too.
        #expect(try StrongCSVImporter.run(csv, context: ctx, timeZone: newYork).skipped == 2)
    }

    // MARK: Row 1

    @Test func row1_interruptedFirstImportFinishesOnRelaunch() throws {
        let text = try String(contentsOf: realCSVURL, encoding: .utf8)
        let clean = try makeContext()
        _ = try StrongCSVImporter.run(text, context: clean, timeZone: newYork)

        let defaults = try #require(UserDefaults(suiteName: "row1-\(UUID())"))
        let ctx = try makeContext()
        #expect(throws: CancellationError.self) {
            try StrongCSVImporter.run(text, context: ctx, timeZone: newYork, interruptAfter: 600)
        }
        ctx.rollback() // the kill loses anything unsaved
        #expect(try count(Workout.self, ctx) == 600)
        #expect(!defaults.bool(forKey: BundledImport.doneKey))

        // Relaunch: the flag is missing, so the import runs again even though workouts exist.
        let summary = try BundledImport.runIfNeeded(text, context: ctx, defaults: defaults, timeZone: newYork)
        #expect(summary?.workouts == 749 && summary?.skipped == 600)
        #expect(defaults.bool(forKey: BundledImport.doneKey))
        #expect(try count(Workout.self, ctx) == 1349)
        #expect(try count(SetEntry.self, ctx) == 5802)
        #expect(try count(WorkoutTemplate.self, ctx) == 21)
        #expect(try prFlags(ctx) == prFlags(clean))

        // Next launch: flag set, nothing runs.
        #expect(try BundledImport.runIfNeeded(text, context: ctx, defaults: defaults, timeZone: newYork) == nil)
    }
}

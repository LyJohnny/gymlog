import Foundation
import SwiftData
import Testing
@testable import GymCore

/// A small synthetic Hevy export (their column layout, made-up workouts).
private let hevyHeader = "\"title\",\"start_time\",\"end_time\",\"description\",\"exercise_title\",\"superset_id\",\"exercise_notes\",\"set_index\",\"set_type\",\"weight_lbs\",\"reps\",\"distance_miles\",\"duration_seconds\",\"rpe\"\n"
private let hevySample = hevyHeader + """
"Push","21 May 2025, 20:44","21 May 2025, 22:03","Felt good","Bench Press (Barbell)",,"Pause reps",0,"warmup",95,10,,,
"Push","21 May 2025, 20:44","21 May 2025, 22:03","Felt good","Bench Press (Barbell)",,"",1,"normal",185,5,,,8
"Push","21 May 2025, 20:44","21 May 2025, 22:03","Felt good","Bench Press (Barbell)",,"",2,"failure",185,4,,,
"Push","21 May 2025, 20:44","21 May 2025, 22:03","Felt good","Triceps Extension (Cable)",,"",0,"normal",40,12,,,
"Push","21 May 2025, 20:44","21 May 2025, 22:03","Felt good","Triceps Extension (Cable)",,"",1,"dropset",30,10,,,
"Push","21 May 2025, 20:44","21 May 2025, 22:03","Felt good","Triceps Extension (Cable)",,"",0,"normal",40,8,,,
"Legs, heavy","23 May 2025, 7:05","23 May 2025, 8:00","","Squat (Barbell)",,"",0,"normal",225,5,,,
"Legs, heavy","23 May 2025, 7:05","23 May 2025, 8:00","","Plank",,"",0,"normal",,,,60,

"""

@Suite(.serialized) struct HevyImportTests {
    @Test func detectsHevyButNotStrong() throws {
        #expect(HevyCSV.isHevy(hevySample))
        #expect(HevyCSV.isHevy("\u{FEFF}" + hevySample))
        #expect(!HevyCSV.isHevy(header + "2024-03-25 18:21:35,\"A\",8m,\"B\",1,40.0,15.0,0,0.0,\"\",\"\",\n"))
        #expect(!HevyCSV.isHevy(""))
    }

    @Test func importsWorkoutsSetsAndTypes() throws {
        let context = try makeContext()
        let summary = try HevyCSV.run(hevySample, context: context, timeZone: newYork)
        #expect(summary.workouts == 2)
        #expect(summary.sets == 8)
        let workouts = try context.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)]))
        #expect(workouts.map(\.name) == ["Push", "Legs, heavy"])

        let df = StrongColumns.dateFormatter(newYork)
        let push = workouts[0]
        #expect(push.startedAt == df.date(from: "2025-05-21 20:44:00"))
        #expect(push.duration() == 79 * 60)
        #expect(push.notes == "Felt good")
        #expect(push.sortedEntries.map { $0.exercise?.name } == ["Bench Press (Barbell)", "Triceps Extension (Cable)", "Triceps Extension (Cable)"])
        let bench = push.sortedEntries[0]
        #expect(bench.notes == "Pause reps")
        #expect(bench.sortedSets.map(\.type) == [.warmup, .normal, .failure])
        #expect(bench.sortedSets.map(\.weight) == [95, 185, 185])
        #expect(bench.sortedSets.map(\.reps) == [10, 5, 4])
        #expect(bench.sortedSets[1].rpe == 8)
        #expect(push.sortedEntries[1].sortedSets.map(\.type) == [.normal, .drop])

        let legs = workouts[1]
        #expect(legs.startedAt == df.date(from: "2025-05-23 07:05:00"))
        let plank = legs.sortedEntries[1].sortedSets[0]
        #expect(plank.seconds == 60 && plank.weight == nil && plank.reps == nil)
    }

    @Test func sameFileTwiceAddsNothing() throws {
        let context = try makeContext()
        _ = try HevyCSV.run(hevySample, context: context, timeZone: newYork)
        let again = try HevyCSV.run(hevySample, context: context, timeZone: newYork)
        #expect(again.workouts == 0 && again.skipped == 2)
        #expect(try count(Workout.self, context) == 2)
        #expect(try count(SetEntry.self, context) == 8)
    }

    @Test func kilogramExportIsStoredInPounds() throws {
        let kg = hevySample.replacingOccurrences(of: "weight_lbs", with: "weight_kg")
            .replacingOccurrences(of: "distance_miles", with: "distance_km")
        let context = try makeContext()
        _ = try HevyCSV.run(kg, context: context, timeZone: newYork)
        let squat = try context.fetch(FetchDescriptor<SetEntry>()).first { $0.workoutExercise?.exercise?.name == "Squat (Barbell)" }
        #expect(abs((squat?.weight ?? 0) - 225 / 0.45359237) < 0.0001)
        // Also idempotent with converted weights.
        #expect(try HevyCSV.run(kg, context: context, timeZone: newYork).workouts == 0)
    }

    @Test func notAHevyFileSaysWhy() throws {
        let context = try makeContext()
        #expect(throws: HevyCSV.Failure.missingColumns(["start_time"])) {
            try HevyCSV.run(hevySample.replacingOccurrences(of: "\"start_time\"", with: "\"inicio\""), context: context)
        }
        #expect(throws: HevyCSV.Failure.self) {
            try HevyCSV.run(hevyHeader + "\"X\",\"yesterday\",\"\",\"\",\"Squat\",,\"\",0,\"normal\",1,1,,,\n", context: context)
        }
        #expect(try count(Workout.self, context) == 0)
    }
}

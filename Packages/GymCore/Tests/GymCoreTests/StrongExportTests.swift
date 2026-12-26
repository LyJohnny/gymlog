import Foundation
import SwiftData
import Testing
@testable import GymCore

@Suite(.serialized) struct StrongExportTests {
    private func write(_ container: ModelContainer, _ zone: TimeZone = newYork) async throws -> (text: String, workouts: Int) {
        let url = URL.temporaryDirectory.appending(path: "export-\(UUID()).csv")
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try await StrongCSVExporter.write(container, to: url, timeZone: zone)
        return (try String(contentsOf: url, encoding: .utf8), result.workouts)
    }

    /// Export -> empty store -> export is the same bytes, and importing the export where it came from adds nothing.
    private func checkRoundTrip(_ container: ModelContainer, _ zone: TimeZone = newYork) async throws -> String {
        let first = try await write(container, zone).text
        let fresh = try GymStore.makeContainer(inMemory: true)
        _ = try StrongCSVImporter.run(first, context: ModelContext(fresh), timeZone: zone)
        let second = try await write(fresh, zone).text
        #expect(Data(first.utf8) == Data(second.utf8))
        let before = try count(Workout.self, ModelContext(container))
        let same = try StrongCSVImporter.run(first, context: ModelContext(container), timeZone: zone)
        #expect(same.workouts == 0 && same.exercises == 0 && same.templates == 0)
        #expect(try count(Workout.self, ModelContext(container)) == before)
        return first
    }

    /// His own Strong export comes back byte for byte, except for the spaces he typed after some workout names.
    @Test func realHistoryIsWrittenLikeStrongDid() async throws {
        let container = try GymStore.makeContainer(inMemory: true)
        _ = try StrongCSVImporter.run(bundledCSV, context: ModelContext(container), timeZone: newYork)
        let text = try await checkRoundTrip(container)
        #expect(text == bundledCSV.replacingOccurrences(of: " +\",", with: "\",", options: .regularExpression))
        #expect(try await write(container).workouts == 1358)
        // Written on a phone that is now in another zone: other times, still the same workouts.
        _ = try await checkRoundTrip(container, losAngeles)
        #expect(try StrongCSVImporter.run(text, context: ModelContext(container), timeZone: losAngeles).workouts == 0)
    }

    @Test func emptyStoreIsJustTheHeader() async throws {
        let container = try GymStore.makeContainer(inMemory: true)
        let (text, workouts) = try await write(container)
        #expect(text == header && workouts == 0)
    }

    /// Everything the app can store that the format has trouble with.
    @Test func awkwardWorkoutsRoundTrip() async throws {
        let container = try GymStore.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let bench = Exercise(name: "Bench Press (Barbell)", category: .barbell, bodyPart: .chest)
        let plank = Exercise(name: "Plank, \"long\"", category: .machine, bodyPart: .core)
        context.insert(bench)
        context.insert(plank)
        func add(_ name: String, _ start: String, seconds: Double, notes: String = "", _ entries: [(Exercise?, String, [SetEntry])]) {
            let from = ISO8601DateFormatter().date(from: start)!.addingTimeInterval(0.75)
            let w = Workout(name: name, startedAt: from, endedAt: from.addingTimeInterval(seconds), notes: notes)
            context.insert(w)
            for (i, e) in entries.enumerated() {
                let entry = WorkoutExercise(order: i, exercise: e.0, notes: e.1)
                w.entries.append(entry)
                for (order, set) in e.2.enumerated() { set.order = order; set.completedAt = from.addingTimeInterval(60); entry.sets.append(set) }
            }
        }
        func set(_ type: SetType = .normal, _ weight: Double? = 100, _ reps: Int? = 5, rest: Int = 0) -> SetEntry {
            SetEntry(order: 0, type: type, weight: weight, reps: reps, restSeconds: rest)
        }
        add("  Spaces, \"quotes\"\nand lines ", "2026-06-01T10:00:00Z", seconds: 3725.7, notes: " First\r\nSecond\n", [
            (bench, "felt \"good\", yes\nreally", [set(.warmup, 45.5, 10, rest: 60), set(), set(.failure, 102.25, 3, rest: 135), set(.drop, 60, 9)]),
            (plank, "", [SetEntry(order: 0, distance: 1.5, seconds: 90, rpe: 8.5), SetEntry(order: 0, seconds: 61.5)]),
            (nil, "exercise was deleted", [set()]),
        ])
        // The same exercise twice in a row, the second one opening with a warm-up.
        add("", "2026-06-02T10:00:00Z", seconds: 45, [(bench, "one", [set(), set()]), (bench, "two", [set(.warmup, 20, 5), set()]), (bench, "three", [set(.warmup)])])
        add("Garbage", "2026-06-03T10:00:00Z", seconds: 40 * 3600, [(bench, "", [set(.normal, 99999, 5000), set(.normal, .nan, nil), set(.normal, nil, nil, rest: 9999)])])
        // The hour New York's clocks repeat: 01:50 EDT is before 01:10 EST.
        add("Before", "2026-11-01T05:50:00Z", seconds: 600, [(bench, "", [set(.normal, 71, 7)])])
        add("After", "2026-11-01T06:10:00Z", seconds: 600, [(bench, "", [set(.normal, 72, 7)])])
        try context.save()
        let text = try await checkRoundTrip(container)
        #expect(text.contains("\"First\\nSecond\\n\""))
        #expect(text.contains("\"Spaces, \"\"quotes\"\" and lines\",1h 2m,\"Bench Press (Barbell)\",W,45.5,10.0,0,0.0,\"felt \"\"good\"\", yes\\nreally\","))
        #expect(text.contains("1,,,1.5,90.0,\"\",,8.5\n"))
        for zone in [losAngeles, TimeZone(identifier: "Asia/Kolkata")!] { _ = try await checkRoundTrip(container, zone) }
    }

    @Test func unfinishedAndEmptyWorkoutsAreLeftOut() async throws {
        let container = try GymStore.makeContainer(inMemory: true)
        let context = ModelContext(container)
        context.insert(Workout(name: "Active", startedAt: Date()))
        context.insert(Workout(name: "No sets", startedAt: Date(), endedAt: Date()))
        try context.save()
        let (text, workouts) = try await write(container)
        #expect(text == header && workouts == 0)
    }

    @Test func failedWriteLeavesNoFile() async throws {
        let container = try GymStore.makeContainer(inMemory: true)
        let url = URL.temporaryDirectory.appending(path: "missing-\(UUID())/export.csv")
        await #expect(throws: (any Error).self) { try await StrongCSVExporter.write(container, to: url) }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}

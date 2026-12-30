import Foundation
import SwiftData
import XCTest
@testable import GymCore

/// The store on his phone was written by an older build's models. `Tests/Fixtures/shipped-<commit>.store` is such a file;
/// today's models must open it and find everything. Red here = the update would show "GymLog couldn't open your data" (or
/// lose something): fix the model change, never the fixture. New fixture per shipped model change: docs/HANDOFF.md,
/// "Safety 1".
final class ShippedStoreTests: XCTestCase {
    private static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Fixtures")
    private var tmp: URL!

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appending(path: "gymcore-shipped-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: tmp) }

    func testTodaysModelsOpenEveryShippedStore() throws {
        let files = try FileManager.default.contentsOfDirectory(at: Self.fixtures, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "store" }
        XCTAssertFalse(files.isEmpty)
        for file in files {
            let url = tmp.appending(path: file.lastPathComponent)
            try FileManager.default.copyItem(at: file, to: url)
            for round in ["first open (migrates)", "second open"] {
                let container = try ModelContainer(for: GymStore.schema, configurations: GymStore.configuration(url: url))
                try check(ModelContext(container), "\(file.lastPathComponent), \(round)")
            }
            // Still writable: the open workout can be finished.
            let context = ModelContext(try ModelContainer(for: GymStore.schema, configurations: GymStore.configuration(url: url)))
            let open = try XCTUnwrap(QuickSet.activeWorkout(in: context))
            _ = WorkoutFinish.close(open, at: Self.day.addingTimeInterval(90_000), template: nil, alwaysUpdateTemplate: false)
            XCTAssertTrue(context.saveOrReport())
            XCTAssertNil(QuickSet.activeWorkout(in: context))
        }
    }

    private static let day = Date(timeIntervalSince1970: 1_800_000_000)

    private func check(_ c: ModelContext, _ what: String) throws {
        XCTAssertEqual(try c.fetchCount(FetchDescriptor<Exercise>()), 2, what)
        XCTAssertEqual(try c.fetchCount(FetchDescriptor<WorkoutTemplate>()), 1, what)
        XCTAssertEqual(try c.fetchCount(FetchDescriptor<TemplateExercise>()), 1, what)
        XCTAssertEqual(try c.fetchCount(FetchDescriptor<TemplateSet>()), 2, what)
        XCTAssertEqual(try c.fetchCount(FetchDescriptor<Workout>()), 3, what)
        XCTAssertEqual(try c.fetchCount(FetchDescriptor<WorkoutExercise>()), 3, what)
        XCTAssertEqual(try c.fetchCount(FetchDescriptor<SetEntry>()), 6, what)
        XCTAssertEqual(try c.fetchCount(FetchDescriptor<BodyMeasurement>()), 1, what)

        let bench = try XCTUnwrap(c.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.name == "My Bench" })).first, what)
        XCTAssertEqual([bench.photoFileName, bench.pinnedNote, bench.videoURL], ["p1.jpg", "Seat 4, pin 7", "https://youtu.be/x"], what)
        XCTAssertEqual(bench.category, .barbell, what)
        XCTAssertEqual(bench.workoutEntries.count, 2, what)

        let done = try XCTUnwrap(c.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil })).first, what)
        XCTAssertEqual(done.name, "Done", what)
        XCTAssertEqual(done.startedAt, Self.day, what)
        XCTAssertEqual(done.duration(), 3000, "\(what): 60 min minus a 10 min pause")
        let sets = try XCTUnwrap(done.entries.first).sortedSets
        XCTAssertEqual(sets.map(\.weight), [100, 102.5], what)
        XCTAssertEqual(sets.map(\.reps), [10, 8], what)
        XCTAssertEqual(sets.map(\.type), [.warmup, .normal], what)
        XCTAssertEqual(sets.map(\.isWeightPR), [false, true], what)
        XCTAssertEqual(sets.last?.rpe, 8.5, what)
        XCTAssertEqual(sets.last?.restTakenSeconds, 77, what)
        let template = try XCTUnwrap(c.fetch(FetchDescriptor<WorkoutTemplate>()).first, what)
        XCTAssertEqual(done.templateID, template.id, what)
        XCTAssertEqual(sets.last?.templateSetID, template.exercises.first?.sortedSets.last?.uid, what)

        let open = try XCTUnwrap(QuickSet.activeWorkout(in: c), what)
        XCTAssertEqual(open.name, "Open", what)
        XCTAssertEqual(open.entries.first?.sortedSets.map(\.isCompleted), [true, false], what)
        XCTAssertEqual(WorkoutPause.pausedWorkouts(in: c).map(\.name), ["Paused"], what)
        XCTAssertEqual(try c.fetch(FetchDescriptor<BodyMeasurement>()).first?.value, 181.5, what)
    }

    /// Writes a fixture with the models of whatever commit this is run in (steps in docs/HANDOFF.md, "Safety 1"):
    /// `GYMLOG_WRITE_FIXTURE=/path/new.store swift test --filter ShippedStoreTests/testWriteFixture`
    func testWriteFixture() throws {
        guard let path = ProcessInfo.processInfo.environment["GYMLOG_WRITE_FIXTURE"] else { throw XCTSkip("only on request") }
        let url = tmp.appending(path: "new.store")
        let c = ModelContext(try ModelContainer(for: GymStore.schema, configurations: GymStore.configuration(url: url)))
        c.autosaveEnabled = false
        let day = Self.day
        func at(_ minutes: Double) -> Date { day.addingTimeInterval(minutes * 60) }

        let bench = Exercise(name: "My Bench", category: .barbell, bodyPart: .chest, notes: "elbows in", isCustom: true,
                             weightIncrement: 1.25, defaultRestSeconds: 95)
        bench.photoFileName = "p1.jpg"
        bench.pinnedNote = "Seat 4, pin 7"
        bench.videoURL = "https://youtu.be/x"
        let row = Exercise(name: "Row", category: .cable, bodyPart: .back)
        row.libraryKey = "Seated Row (Cable)"
        c.insert(bench); c.insert(row)

        let template = WorkoutTemplate(name: "Push", folderName: "A", notes: "n", sortOrder: 1, createdAt: day, lastPerformedAt: day)
        c.insert(template)
        let te = TemplateExercise(order: 0, exercise: bench, notes: "t")
        template.exercises.append(te)
        for i in 0..<2 { te.sets.append(TemplateSet(order: i, weight: 100, reps: 10, restSeconds: 90)) }

        let done = Workout(name: "Done", startedAt: day, endedAt: at(60), notes: "w", templateID: template.id)
        done.pauseSpans = [at(10), at(20)]
        done.pausedSeconds = 600
        done.resumedAt = at(20)
        c.insert(done)
        let de = WorkoutExercise(order: 0, exercise: bench, notes: "e")
        de.templateExerciseID = te.uid
        done.entries.append(de)
        for i in 0..<2 {
            let s = SetEntry(order: i, type: i == 0 ? .warmup : .normal, weight: [100, 102.5][i], reps: [10, 8][i], rpe: 8.5,
                             completedAt: at(Double(30 + i)), restSeconds: 90, restTakenSeconds: 77)
            s.templateSetID = te.sortedSets[i].uid
            s.isWeightPR = i == 1
            de.sets.append(s)
        }
        for (name, start) in [("Open", 1440.0), ("Paused", 720.0)] {
            let w = Workout(name: name, startedAt: at(start))
            if name == "Paused" { w.pausedAt = at(start + 5) }
            c.insert(w)
            let e = WorkoutExercise(order: 0, exercise: name == "Open" ? bench : row)
            w.entries.append(e)
            e.sets.append(SetEntry(order: 0, weight: 50, reps: 5, completedAt: at(start + 2)))
            e.sets.append(SetEntry(order: 1))
        }
        c.insert(BodyMeasurement(kind: .bodyWeight, value: 181.5, date: day))
        try c.save()
        // One file, without a -wal beside it.
        try BackupExport.copyStore(url, to: URL(fileURLWithPath: path))
    }
}

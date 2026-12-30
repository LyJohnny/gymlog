import Foundation
import SwiftData
import XCTest
@testable import GymCore

/// A workout left open: where Finish ends it and when it is backed up.
final class OpenWorkoutTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    /// Sets ticked at these minutes after the start, plus one never ticked.
    private func workout(ticks: [Double]) throws -> Workout {
        let context = ModelContext(try GymStore.makeContainer(inMemory: true))
        contexts.append(context)
        let w = Workout(name: "W", startedAt: start)
        context.insert(w)
        let entry = WorkoutExercise(order: 0, exercise: nil)
        w.entries.append(entry)
        for (i, t) in ticks.enumerated() { entry.sets.append(SetEntry(order: i, weight: 100, reps: 5, completedAt: at(t))) }
        entry.sets.append(SetEntry(order: ticks.count))
        return w
    }
    private var contexts: [ModelContext] = []

    private func end(_ w: Workout, planned: Date? = nil, lastEdit: Date? = nil, now: Date) -> ForgottenWorkout.End? {
        ForgottenWorkout.end(of: w, planned: planned, lastEdit: lastEdit, now: now)
    }

    // MARK: Finish

    func testLeftOpenForDaysEndsAtTheLastSet() throws {
        XCTAssertEqual(end(try workout(ticks: [5, 42, 20]), now: at(300 * 60)), .init(date: at(42), isSet: true))
    }

    func testBoundaryIsMoreThanThreeHours() throws {
        let w = try workout(ticks: [10])
        XCTAssertNil(end(w, now: at(10 + 180)))
        XCTAssertNil(end(w, now: at(10 + 180).addingTimeInterval(-1)))
        XCTAssertEqual(end(w, now: at(10 + 180).addingTimeInterval(1))?.date, at(10))
    }

    func testLongSessionWithARecentSetEndsNow() throws {
        XCTAssertNil(end(try workout(ticks: [5, 60, 200]), now: at(210)))
    }

    /// Touching a value days later is not training: the last set still counts.
    func testAnEditNeverOutweighsATickedSet() throws {
        XCTAssertEqual(end(try workout(ticks: [30]), lastEdit: at(5000), now: at(5001)), .init(date: at(30), isSet: true))
    }

    func testWithoutTicksTheLastEditCounts() throws {
        let w = try workout(ticks: [])
        XCTAssertEqual(end(w, lastEdit: at(25), now: at(600)), .init(date: at(25), isSet: false))
        XCTAssertNil(end(w, lastEdit: at(550), now: at(600)))
        XCTAssertEqual(end(w, now: at(600)), .init(date: start, isSet: false), "no edit known: its start")
        XCTAssertNil(end(w, now: at(60)))
    }

    func testAPausedWorkoutEndsAtItsPause() throws {
        let w = try workout(ticks: [10])
        WorkoutPause.pause(w, now: at(30))
        XCTAssertNil(end(w, now: at(9000)))
        XCTAssertEqual(WorkoutPause.finishEnd(for: w, planned: nil, now: at(9000)), at(30))
    }

    func testResumingCountsAsBeingThere() throws {
        let w = try workout(ticks: [10])
        WorkoutPause.pause(w, now: at(30))
        WorkoutPause.resume(w, now: at(4000))
        XCTAssertNil(end(w, now: at(4060)))
        // Resumed, then forgotten: back to the last set, and the pause is not counted.
        let late = try XCTUnwrap(end(w, now: at(9000)))
        XCTAssertEqual(late, .init(date: at(10), isSet: true))
        w.endedAt = late.date
        XCTAssertEqual(w.duration(), 600)
    }

    func testAPlannedEndIsHisChoice() throws {
        XCTAssertNil(end(try workout(ticks: [10]), planned: at(400), now: at(9000)))
    }

    func testClockMovedBackwards() throws {
        XCTAssertNil(end(try workout(ticks: [10]), now: at(-600)))
        XCTAssertNil(end(try workout(ticks: [500]), now: at(20)), "a set in the future is not old")
    }

    func testNeverBeforeTheStart() throws {
        let w = try workout(ticks: [10])
        w.startedAt = at(60) // start moved later in "Adjust Start/End Time"
        XCTAssertEqual(end(w, now: at(9000))?.date, at(60))
    }

    // MARK: Last edit

    func testLastEditIsPerWorkout() throws {
        let name = "last-edit-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { UserDefaults().removePersistentDomain(forName: name) }
        let a = UUID(), b = UUID()
        LastEditStore(defaults: defaults).save(at(1), for: a)
        XCTAssertEqual(LastEditStore(defaults: defaults).load(for: a), at(1))
        XCTAssertNil(LastEditStore(defaults: defaults).load(for: b))
        LastEditStore(defaults: defaults).save(at(2), for: b)
        XCTAssertNil(LastEditStore(defaults: defaults).load(for: a))
    }

    // MARK: Backups

    func testBackupWaitsForThirtyIdleMinutes() throws {
        XCTAssertTrue(OpenWorkoutBackup.mayRun(nil, lastEdit: nil, now: start))
        let w = try workout(ticks: [10])
        XCTAssertFalse(OpenWorkoutBackup.mayRun(w, lastEdit: nil, now: at(39)))
        XCTAssertTrue(OpenWorkoutBackup.mayRun(w, lastEdit: nil, now: at(40)))
        XCTAssertFalse(OpenWorkoutBackup.mayRun(w, lastEdit: at(35), now: at(40)), "typing without ticking is not idle")
        XCTAssertTrue(OpenWorkoutBackup.mayRun(w, lastEdit: at(35), now: at(65)))
        WorkoutPause.pause(w, now: at(41)); WorkoutPause.resume(w, now: at(100))
        XCTAssertFalse(OpenWorkoutBackup.mayRun(w, lastEdit: nil, now: at(110)), "just resumed")
    }

    /// A tick from "the future" (clock set back) must not block backups until that time comes.
    func testBackupIsNotBlockedByAClockSetBack() throws {
        XCTAssertTrue(OpenWorkoutBackup.mayRun(try workout(ticks: [5000]), lastEdit: nil, now: at(20)))
    }

    /// A backup made while a workout is open holds it with its ticked sets; restoring it (even twice, even after that
    /// workout went on or was finished) gives back exactly that one open workout, which can then be finished.
    func testBackupOfAnOpenWorkoutRestoresItOnce() throws {
        let tmp = FileManager.default.temporaryDirectory.appending(path: "gymcore-open-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let suite = "open-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(at: tmp); UserDefaults().removePersistentDomain(forName: suite) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let around = BackupSurroundings(photosDirectory: tmp.appending(path: "photos"), sharedDefaults: defaults, appDefaults: defaults)
        let container = try ModelContainer(for: GymStore.schema, configurations: GymStore.configuration(url: tmp.appending(path: "s.store")))
        let context = ModelContext(container)
        let bench = Exercise(name: "Bench", category: .barbell, bodyPart: .chest)
        context.insert(bench)
        for (name, ended) in [("Old", true), ("Open", false)] {
            let w = Workout(name: name, startedAt: ended ? at(-9000) : start, endedAt: ended ? at(-8950) : nil)
            context.insert(w)
            let e = WorkoutExercise(order: 0, exercise: bench)
            w.entries.append(e)
            e.sets.append(SetEntry(order: 0, weight: 90, reps: 8, completedAt: ended ? at(-8990) : at(5)))
            e.sets.append(SetEntry(order: 1, weight: 95))
        }
        try context.save()

        let file = try BackupFile.encode(BackupExport.payload(of: container, surroundings: around),
                                         origin: BackupOrigin(createdAt: at(40), appBuild: "9", deviceName: "x", installID: "a", sequence: 1))
        let backup = try BackupFile.decode(file)
        XCTAssertEqual(backup.manifest.counts.workouts, 1, "an open workout never counts towards the biggest backup")
        XCTAssertEqual(backup.manifest.counts.unfinishedWorkouts, 1)
        let saved = try XCTUnwrap(backup.payload.workouts.first { $0.endedAt == nil })
        XCTAssertEqual(saved.exercises.first?.sets.map(\.weight), [90, 95])

        // He went on and finished it, then restores the backup, twice.
        let open = try XCTUnwrap(QuickSet.activeWorkout(in: context))
        open.entries.first?.sortedSets.last?.completedAt = at(50)
        open.endedAt = at(55)
        try context.save()
        for _ in 0..<2 {
            try BackupRestore.apply(backup.payload, to: container, surroundings: around)
            let fresh = ModelContext(container)
            XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Workout>()), 2)
            XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<SetEntry>()), 4)
            let again = try XCTUnwrap(QuickSet.activeWorkout(in: fresh))
            XCTAssertEqual(again.id, saved.id)
            XCTAssertEqual(again.entries.first?.sortedSets.map(\.isCompleted), [true, false])
            XCTAssertEqual(again.entries.first?.sortedSets.map(\.id), saved.exercises.first?.sets.map(\.id))
            XCTAssertEqual(ForgottenWorkout.end(of: again, planned: nil, lastEdit: nil, now: at(9000))?.date, at(5))
        }
    }
}

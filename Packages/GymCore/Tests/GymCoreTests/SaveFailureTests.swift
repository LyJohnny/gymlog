import Foundation
import SwiftData
import XCTest
@testable import GymCore

/// What a save that really fails leaves behind: the system refuses the write (a real error out of Core Data, not a
/// stand-in), then the same store becomes writable again.
final class SaveFailureTests: XCTestCase {
    private var folder: URL!
    private var store: URL { folder.appending(path: "GymLog.store") }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "gymcore-savefail-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        refuseWrites(false)
        try? FileManager.default.removeItem(at: folder)
    }

    private func open() throws -> ModelContainer {
        try ModelContainer(for: GymStore.schema, configurations: GymStore.configuration(url: store))
    }

    /// The process may not write to any file (like a full disk): reads go on, every write is refused by the system.
    private func refuseWrites(_ on: Bool) {
        signal(SIGXFSZ, SIG_IGN)
        var limit = rlimit()
        getrlimit(RLIMIT_FSIZE, &limit)
        limit.rlim_cur = on ? 0 : limit.rlim_max
        XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &limit), 0)
    }

    /// The whole point of retrying: after a failed save the change is still in the context, and saving again writes it.
    func testAFailedFinishIsStillThereForTheNextSave() throws {
        let container = try open()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let workout = Workout(name: "A", startedAt: Date(timeIntervalSince1970: 1_000))
        context.insert(workout)
        let entry = WorkoutExercise(order: 0, exercise: nil)
        workout.entries.append(entry)
        entry.sets.append(SetEntry(order: 0, weight: 100, reps: 5, completedAt: Date(timeIntervalSince1970: 1_100)))
        try context.save()

        refuseWrites(true)
        workout.endedAt = Date(timeIntervalSince1970: 1_200)
        for _ in 0..<3 { XCTAssertFalse(context.saveOrReport()) }
        XCTAssertTrue(context.hasChanges)

        refuseWrites(false)
        // What a kill now would leave: the open workout with its set, nothing half written.
        let onDisk = try XCTUnwrap(ModelContext(try open()).fetch(FetchDescriptor<Workout>()).first)
        XCTAssertNil(onDisk.endedAt)
        XCTAssertEqual(onDisk.entries.first?.sets.first?.weight, 100)

        XCTAssertTrue(context.saveOrReport())
        let after = try ModelContext(try open()).fetch(FetchDescriptor<Workout>())
        XCTAssertEqual(after.map(\.endedAt), [Date(timeIntervalSince1970: 1_200)])
        XCTAssertEqual(after.first?.entries.first?.sets.count, 1)
    }
}

/// Every way the retry loop ends. `run` plays the loop exactly as the app does, with the disk answering from a list.
final class SaveRetryTests: XCTestCase {
    /// Returns how many saves were tried.
    private func run(_ retry: inout SaveRetry, disk: (Int) -> Bool) -> Int {
        var n = 0
        repeat { n += 1; precondition(n < 1000, "endless") } while retry.tried(saved: disk(n))
        return n
    }

    func testGivesUpAfterTwelveAndASecondRunDoesNothing() {
        var retry = SaveRetry()
        XCTAssertTrue(retry.saveFailed())
        XCTAssertEqual(retry.phase, .trying)
        XCTAssertEqual(run(&retry, disk: { _ in false }), 12)
        XCTAssertEqual(retry.phase, .gaveUp)
        // The same failing state again: no new loop, nothing changes.
        let before = retry
        XCTAssertFalse(retry.saveFailed())
        XCTAssertFalse(retry.tried(saved: false))
        XCTAssertEqual(retry, before)
    }

    func testSuccessInTheMiddleStops() {
        var retry = SaveRetry()
        XCTAssertTrue(retry.saveFailed())
        XCTAssertEqual(run(&retry, disk: { $0 == 4 }), 4)
        XCTAssertEqual(retry, SaveRetry())
        XCTAssertFalse(retry.tried(saved: false), "a try that was already on its way starts nothing")
        XCTAssertEqual(retry, SaveRetry())
    }

    func testNeverTwoLoops() {
        var retry = SaveRetry()
        XCTAssertTrue(retry.saveFailed())
        XCTAssertFalse(retry.saveFailed())
        XCTAssertFalse(retry.retryTapped())
        XCTAssertTrue(retry.tried(saved: false))
        XCTAssertFalse(retry.saveFailed())
        XCTAssertEqual(retry.tries, 1, "a failed change in between does not start the count again")
    }

    func testStoppedFromOutside() {
        var retry = SaveRetry()
        XCTAssertTrue(retry.saveFailed())
        retry.stop() // another save went through, or a restore replaced the store
        XCTAssertFalse(retry.tried(saved: false))
        XCTAssertEqual(retry, SaveRetry())
        XCTAssertTrue(retry.saveFailed(), "the next failure starts afresh")
    }

    func testRetryTappedStartsTwelveMore() {
        var retry = SaveRetry()
        XCTAssertFalse(retry.retryTapped(), "nothing to retry")
        XCTAssertTrue(retry.saveFailed())
        _ = run(&retry, disk: { _ in false })
        XCTAssertTrue(retry.retryTapped())
        XCTAssertEqual(retry.phase, .trying)
        XCTAssertEqual(run(&retry, disk: { _ in false }), 12)
        XCTAssertEqual(retry.phase, .gaveUp)
    }
}

final class LockScreenFailureTests: XCTestCase {
    func testNotedUntilTheSetIsTickedOrGone() throws {
        let name = "lock-failure-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { UserDefaults().removePersistentDomain(forName: name) }
        let store = LockScreenFailureStore(defaults: defaults)
        let context = ModelContext(try GymStore.makeContainer(inMemory: true))
        XCTAssertFalse(store.isNoted)
        XCTAssertNil(store.missing(in: context))

        let first = SetEntry(order: 0), second = SetEntry(order: 1)
        context.insert(first); context.insert(second)
        store.record(setID: first.id)
        store.record(setID: second.id)
        store.record(setID: second.id)
        XCTAssertTrue(LockScreenFailureStore(defaults: defaults).isNoted) // another process reads it
        XCTAssertEqual(store.missing(in: context), .set)
        first.completedAt = Date()
        XCTAssertEqual(store.missing(in: context), .set, "the other one is still missing")
        context.delete(second)
        XCTAssertNil(store.missing(in: context))

        store.record(setID: nil) // a skipped rest: nothing to look up
        XCTAssertEqual(store.missing(in: context), .rest)
        store.clear()
        XCTAssertFalse(store.isNoted)
    }

    /// A save in the app went through: notes whose set is now ticked (or gone) are settled, and the skipped rest it carried
    /// too. A set noted by an earlier run, still not ticked, is not (verifier P3, 2026-12-30: every note was cleared).
    func testASaveSettlesOnlyWhatItSaved() throws {
        let name = "test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { UserDefaults().removePersistentDomain(forName: name) }
        let store = LockScreenFailureStore(defaults: defaults)
        let context = ModelContext(try GymStore.makeContainer(inMemory: true))
        let ticked = SetEntry(order: 0), earlier = SetEntry(order: 1), gone = SetEntry(order: 2)
        context.insert(ticked); context.insert(earlier); context.insert(gone)
        for set in [ticked, earlier, gone] { store.record(setID: set.id) }
        store.record(setID: nil)
        ticked.completedAt = Date()
        context.delete(gone)
        store.settle(in: context)
        XCTAssertTrue(store.isNoted)
        XCTAssertEqual(store.missing(in: context), .set)
        earlier.completedAt = Date()
        store.settle(in: context)
        XCTAssertFalse(store.isNoted)
    }
}

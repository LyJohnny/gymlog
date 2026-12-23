import Foundation
import SwiftData
import UserNotifications
import XCTest
@testable import GymCore

/// Pass 4 shaky-area fixes (docs/DESIGN-PASS4.md section 2).
final class SafetyTests: XCTestCase {
    private var tmp: URL!

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appending(path: "gymcore-safety-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmp)
    }

    // MARK: S3 App Group missing

    func testStoreURLWithoutAppGroupThrows() {
        XCTAssertThrowsError(try GymStore.storeURL(groupFolder: nil)) { error in
            XCTAssertEqual(error as? GymStore.OpenError, .appGroupMissing)
        }
    }

    func testStoreURLInsideAppGroup() throws {
        XCTAssertEqual(try GymStore.storeURL(groupFolder: tmp), tmp.appending(path: "GymLog.store"))
    }

    /// The app's iCloud entitlement makes SwiftData try CloudKit unless told not to; the store then never opens.
    func testStoreNeverUsesCloudKit() {
        let config = GymStore.configuration(url: tmp.appending(path: "x.store"))
        XCTAssertNil(config.cloudKitContainerIdentifier)
        XCTAssertEqual(String(describing: config.cloudKitDatabase), String(describing: ModelConfiguration.CloudKitDatabase.none))
        XCTAssertNotEqual(String(describing: config.cloudKitDatabase), String(describing: ModelConfiguration.CloudKitDatabase.automatic))
    }

    // MARK: S1 backup before a new build opens the store

    private func writeStore(_ text: String) throws -> URL {
        let store = tmp.appending(path: "GymLog.store")
        try Data(text.utf8).write(to: store)
        try Data("wal-\(text)".utf8).write(to: URL(fileURLWithPath: store.path + "-wal"))
        try Data("shm".utf8).write(to: URL(fileURLWithPath: store.path + "-shm"))
        return store
    }

    func testBackupCopiesAllThreeFilesOncePerBuild() throws {
        let store = try writeStore("v1")
        let folder = try XCTUnwrap(StoreBackup.backupIfNeeded(store: store, build: "7"))
        XCTAssertEqual(try String(contentsOf: folder.appending(path: "GymLog.store"), encoding: .utf8), "v1")
        XCTAssertEqual(try String(contentsOf: folder.appending(path: "GymLog.store-wal"), encoding: .utf8), "wal-v1")
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appending(path: "GymLog.store-shm").path))
        // The original is untouched.
        XCTAssertEqual(try String(contentsOf: store, encoding: .utf8), "v1")
        // Same build again: no second copy, the first one is kept as it was.
        try Data("v2".utf8).write(to: store)
        XCTAssertNil(try StoreBackup.backupIfNeeded(store: store, build: "7"))
        XCTAssertEqual(try String(contentsOf: folder.appending(path: "GymLog.store"), encoding: .utf8), "v1")
    }

    func testBackupKeepsNewestThree() throws {
        let store = try writeStore("x")
        for build in ["1", "2", "3", "4", "5"] {
            XCTAssertNotNil(try StoreBackup.backupIfNeeded(store: store, build: build))
            Thread.sleep(forTimeInterval: 0.02) // distinct creation times
        }
        let left = try FileManager.default.contentsOfDirectory(atPath: StoreBackup.folder(for: store).path).sorted()
        XCTAssertEqual(left, ["3", "4", "5"])
    }

    func testNoStoreYetMeansNoBackup() throws {
        XCTAssertNil(try StoreBackup.backupIfNeeded(store: tmp.appending(path: "GymLog.store"), build: "1"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: StoreBackup.folder(for: tmp.appending(path: "GymLog.store")).path))
    }

    // MARK: S2 failed saves are reported

    func testFailedSaveIsReported() throws {
        let url = tmp.appending(path: "ReadOnly.store")
        _ = try ModelContainer(for: GymStore.schema, configurations: ModelConfiguration(schema: GymStore.schema, url: url))
        let config = ModelConfiguration(schema: GymStore.schema, url: url, allowsSave: false)
        let context = ModelContext(try ModelContainer(for: GymStore.schema, configurations: config))
        context.insert(Exercise(name: "Bench Press", category: .barbell, bodyPart: .chest))
        let reported = expectation(forNotification: .gymlogSaveFailed, object: nil)
        XCTAssertFalse(context.saveOrReport())
        wait(for: [reported], timeout: 1)
        XCTAssertNotNil(SaveReport.lastFailure)
    }

    func testGoodSaveIsNotReported() throws {
        let context = ModelContext(try GymStore.makeContainer(inMemory: true))
        context.insert(Exercise(name: "Bench Press", category: .barbell, bodyPart: .chest))
        let reported = expectation(forNotification: .gymlogSaveFailed, object: nil)
        reported.isInverted = true
        XCTAssertTrue(context.saveOrReport())
        wait(for: [reported], timeout: 0.2)
    }

    // MARK: S4 notification permission

    func testRestAlertChipOnlyWhenDenied() {
        XCTAssertTrue(RestAlertStatus(.denied).showsOffChip)
        XCTAssertFalse(RestAlertStatus(.authorized).showsOffChip)
        XCTAssertFalse(RestAlertStatus(.provisional).showsOffChip)
        XCTAssertFalse(RestAlertStatus(.notDetermined).showsOffChip)
        XCTAssertTrue(RestAlertStatus(.notDetermined).shouldAsk)
        XCTAssertFalse(RestAlertStatus(.denied).shouldAsk)
    }

    // MARK: S7 history editor and 1,000 lb sets

    func testEditorAcceptsGroupedWeights() {
        XCTAssertNil(ValueLimits.editError(weight: Fmt.weight(1000), reps: "5"))
        XCTAssertEqual(ValueLimits.parseWeight("1,000"), 1000)
        XCTAssertEqual(ValueLimits.parseWeight(Fmt.plain(92.5)), 92.5)
        XCTAssertEqual(ValueLimits.parseWeight(Fmt.plain(1000)), 1000)
        XCTAssertNil(ValueLimits.parseWeight(""))
        XCTAssertNotNil(ValueLimits.editError(weight: "2,500", reps: "5"))
        XCTAssertNotNil(ValueLimits.editError(weight: "abc", reps: "5"))
    }

    // MARK: S10 missing bundled CSV

    func testMissingBundledCSVIsAnError() {
        XCTAssertThrowsError(try BundledImport.bundledText(at: nil)) { error in
            XCTAssertEqual(error as? BundledImport.FileError, .missing)
        }
        XCTAssertThrowsError(try BundledImport.bundledText(at: tmp.appending(path: "nope.csv"))) { error in
            XCTAssertEqual(error as? BundledImport.FileError, .unreadable)
        }
    }
}

/// S8: "Set end time" survives a relaunch, only for the workout it was set on.
final class PlannedEndStoreTests: XCTestCase {
    func testPlannedEndRoundTripPerWorkout() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "planned-end-\(UUID().uuidString)"))
        let store = PlannedEndStore(defaults: defaults)
        let a = UUID(), b = UUID()
        let end = Date(timeIntervalSince1970: 1_800_000_000)
        store.save(end, for: a)
        XCTAssertEqual(PlannedEndStore(defaults: defaults).load(for: a), end) // a new session reads it back
        XCTAssertNil(store.load(for: b))
        store.save(nil, for: a)
        XCTAssertNil(store.load(for: a))
    }
}

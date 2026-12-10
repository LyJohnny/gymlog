import Foundation
import GymCore
import SwiftData
#if DEBUG
import SQLite3
#endif

/// Opens the app's store. Release builds always use the normal App Group store (`GymStore.makeContainer()`).
enum AppStore {
    static func makeContainer() throws -> ModelContainer {
        #if DEBUG
        if TestStore.isActive { return try TestStore.makeContainer() }
        #endif
        return try GymStore.makeContainer()
    }

    /// Where the bundled-import "done" flag lives for the open store.
    static var importDefaults: UserDefaults {
        #if DEBUG
        if TestStore.isActive { return TestStore.defaults }
        #endif
        return GymStore.sharedDefaults
    }
}

#if DEBUG
/// DEBUG launch argument `-gymlogTestStore fresh|keep` (UI tests and screenshots): a separate store in the App Group's
/// `UITestStore/` folder, so test runs never add workouts to the normal store.
/// - `fresh`: start from a clean copy of the snapshot saved right after the first bundled import (finished test
///   workouts, renamed templates etc. from earlier tests are gone). With no snapshot yet, the store starts empty, the
///   bundled import runs, and the snapshot is saved for the next run.
/// - `keep`: reopen the test store as the last launch left it (tests that relaunch mid-test).
enum TestStore {
    static var mode: String? { UserDefaults.standard.string(forKey: "gymlogTestStore") }
    static var isActive: Bool { mode == "fresh" || mode == "keep" }
    /// The app's own defaults (not the App Group's), so the normal store's import flag is never touched.
    static let defaults = UserDefaults.standard

    private static var folder: URL {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: GymStore.appGroupID)
            ?? URL.applicationSupportDirectory
        return base.appending(path: "UITestStore")
    }
    private static var storeURL: URL { folder.appending(path: "GymLog-UITest.store") }
    private static var snapshotURL: URL { folder.appending(path: "snapshot.store") }
    private static var didPrepare = false

    static func makeContainer() throws -> ModelContainer {
        prepareOnce()
        let config = ModelConfiguration(schema: GymStore.schema, url: storeURL)
        return try ModelContainer(for: GymStore.schema, configurations: config)
    }

    /// `fresh`: replace the working store with the snapshot (or nothing). Once per launch: debug windows open a second
    /// container on the same files.
    private static func prepareOnce() {
        guard !didPrepare else { return }
        didPrepare = true
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        guard mode == "fresh" else { return }
        for suffix in ["", "-wal", "-shm"] {
            try? fm.removeItem(at: URL(fileURLWithPath: storeURL.path + suffix))
        }
        if fm.fileExists(atPath: snapshotURL.path), (try? fm.copyItem(at: snapshotURL, to: storeURL)) != nil {
            defaults.set(true, forKey: BundledImport.doneKey)
        } else {
            defaults.removeObject(forKey: BundledImport.doneKey)
        }
    }

    /// After the bundled import and library seed: saves the snapshot once (`VACUUM INTO` gives a consistent
    /// single-file copy even while the app has the store open).
    static func saveSnapshotIfNeeded() {
        guard isActive, !FileManager.default.fileExists(atPath: snapshotURL.path) else { return }
        var db: OpaquePointer?
        guard sqlite3_open_v2(storeURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { sqlite3_close(db); return }
        defer { sqlite3_close(db) }
        let tmp = folder.appending(path: "snapshot-tmp.store")
        try? FileManager.default.removeItem(at: tmp)
        let sql = "VACUUM INTO '\(tmp.path.replacingOccurrences(of: "'", with: "''"))'"
        if sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK {
            try? FileManager.default.moveItem(at: tmp, to: snapshotURL)
        } else {
            NSLog("[testStore] snapshot failed: \(String(cString: sqlite3_errmsg(db)))")
        }
    }
}
#endif

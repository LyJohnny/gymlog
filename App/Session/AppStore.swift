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

    /// Before the store is opened by a new build (the one moment a model upgrade can go wrong): a copy of the store
    /// files in `Backups/<build>/` next to it, newest 3 kept (`StoreBackup`). A failed copy never blocks the launch.
    static func backupBeforeOpen() {
        #if DEBUG
        if TestStore.isActive { return }
        #endif
        guard let store = try? GymStore.storeURL(),
              let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String else { return }
        do {
            if let copy = try StoreBackup.backupIfNeeded(store: store, build: build) { NSLog("[store] backup: \(copy.path)") }
        } catch {
            NSLog("[store] backup failed: \(error)")
        }
    }

    /// The live store files (store, -wal, -shm) that exist, for sharing a copy from the error screen.
    static var storeFiles: [URL] {
        #if DEBUG
        if TestStore.isActive { return TestStore.files }
        #endif
        guard let store = try? GymStore.storeURL() else { return [] }
        return ["", "-wal", "-shm"].map { URL(fileURLWithPath: store.path + $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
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
    /// Named after the bundled history it was made from, so a build with a longer one makes its own.
    private static let snapshotURL: URL = {
        let bytes = Bundle.main.url(forResource: "strong_workouts", withExtension: "csv").flatMap { try? Data(contentsOf: $0) }?.count ?? 0
        return folder.appending(path: "snapshot-\(bytes).store")
    }()

    /// `-gymlogOldBundle YES` (UI test): the bundled history as an earlier build had it, without the last days.
    static var playsOldBuild: Bool { isActive && UserDefaults.standard.bool(forKey: "gymlogOldBundle") }
    static func oldBundle(_ text: String) -> String {
        text.split(separator: "\n").filter { $0.hasPrefix("Date") || $0 < "2026-12-10" }.joined(separator: "\n")
    }
    private static var didPrepare = false

    static func makeContainer() throws -> ModelContainer {
        prepareOnce()
        // `-gymlogReadOnlyStore YES` (UI test): every save fails, to check failed saves are shown.
        let readOnly = UserDefaults.standard.bool(forKey: "gymlogReadOnlyStore")
        let config = GymStore.configuration(url: storeURL, allowsSave: !readOnly)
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
        // `-gymlogFirstRun YES`: an empty store that has never been set up.
        if UserDefaults.standard.bool(forKey: "gymlogFirstRun") {
            BundledImport.forget(defaults)
        } else if fm.fileExists(atPath: snapshotURL.path), (try? fm.copyItem(at: snapshotURL, to: storeURL)) != nil {
            BundledImport.markDone(defaults)
        } else {
            BundledImport.forget(defaults)
        }
        // `-gymlogCorruptStore YES` (UI test): garbage over the TEST store only, to check the app shows the store
        // error screen instead of crashing. The next `fresh` launch restores the snapshot.
        if UserDefaults.standard.bool(forKey: "gymlogCorruptStore") {
            for suffix in ["-wal", "-shm"] { try? fm.removeItem(at: URL(fileURLWithPath: storeURL.path + suffix)) }
            try? Data(repeating: 0x5A, count: 64 * 1024).write(to: storeURL)
        }
    }

    static var files: [URL] {
        ["", "-wal", "-shm"].map { URL(fileURLWithPath: storeURL.path + $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// After the bundled import and library seed: saves the snapshot once (`VACUUM INTO` gives a consistent
    /// single-file copy even while the app has the store open).
    static func saveSnapshotIfNeeded() {
        guard isActive, !playsOldBuild, !FileManager.default.fileExists(atPath: snapshotURL.path) else { return }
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

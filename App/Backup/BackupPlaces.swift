import Foundation
import GymCore
import SwiftData

/// Where backups go: the app's iCloud Drive folder (Files > iCloud Drive > GymLog), or the app's own Documents folder
/// while iCloud is off.
enum BackupPlaces {
    static let containerID = "iCloud.com.johnnyly.gymlog"

    /// Whether this build may use iCloud at all: off until `project-icloud.yml` is included in project.yml, which adds
    /// this Info.plist key together with the entitlement. Without it nothing in the app talks about iCloud.
    static let buildHasCloud: Bool = {
        #if DEBUG
        if let mode = BackupDebug.mode { return mode != "none" }
        #endif
        return Bundle.main.object(forInfoDictionaryKey: "NSUbiquitousContainers") != nil
    }()

    /// The iCloud folder, nil when iCloud Drive is off, signed out, or this build has no iCloud permission. The lookup
    /// can take seconds the first time, so it never runs on the main thread.
    static func cloudFolder() async -> URL? {
        #if DEBUG
        if BackupDebug.mode == "slow" { await Task.detached { try? await Task.sleep(for: .seconds(60)) }.value } // like the real lookup: not cancellable
        if let fake = BackupDebug.fakeCloud { return fake }
        if TestStore.isActive { return nil }
        #endif
        guard buildHasCloud else { return nil }
        return await Task.detached(priority: .userInitiated) {
            guard FileManager.default.ubiquityIdentityToken != nil else { return nil }
            return FileManager.default.url(forUbiquityContainerIdentifier: containerID)?.appending(path: "Documents")
        }.value
    }

    static var localFolder: URL {
        #if DEBUG
        if TestStore.isActive { return BackupDebug.folder("LocalBackups") }
        #endif
        return URL.documentsDirectory.appending(path: "Backups")
    }
}

/// Finds the backups in the iCloud folder. Right after an install iCloud needs a moment before it even knows which
/// files exist, so an empty answer is only believed after `patience`; files seen are given a second to be joined by others.
@MainActor
enum CloudListing {
    static func find(in folder: URL, patience: Duration) async -> [BackupEntry] {
        let query = NSMetadataQuery()
        query.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        query.predicate = NSPredicate(format: "%K LIKE %@", NSMetadataItemFSNameKey, "*.\(BackupName.fileExtension)")
        query.start()
        defer { query.stop() }
        let clock = ContinuousClock()
        let start = clock.now
        var found: [BackupName: BackupEntry] = [:]
        var lastNew = start
        while !Task.isCancelled {
            query.disableUpdates()
            let known = (0..<query.resultCount).compactMap {
                ((query.result(at: $0) as? NSMetadataItem)?.value(forAttribute: NSMetadataItemURLKey) as? URL).flatMap(BackupEntry.init(url:))
            }
            query.enableUpdates()
            let listed = await Task.detached { entries(in: folder) }.value
            for entry in known + listed where found[entry.name] == nil {
                found[entry.name] = entry
                lastNew = clock.now
            }
            if !found.isEmpty, clock.now - lastNew > .seconds(1) { break }
            if clock.now - start > patience { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return BackupFolder.sorted(Array(found.values))
    }

    nonisolated private static func entries(in folder: URL) -> [BackupEntry] {
        #if DEBUG
        guard BackupDebug.cloudHasAnswered else { return [] }
        #endif
        return BackupFolder(folder).entries()
    }
}

#if DEBUG
/// DEBUG launch arguments for UI tests, only with `-gymlogTestStore` (a simulator has no iCloud account):
/// - `-gymlogCloud none`: a build without iCloud, backing up on the phone.
/// - `-gymlogCloud on|off|broken|slow`: a folder in `UITestStore/` plays iCloud / iCloud is off / every iCloud write
///   fails / iCloud takes a minute to say whether it is on. Without
///   it the test store never backs up by itself and never asks the first-launch question.
/// - `-gymlogCloudClear YES`: start with no backups. `-gymlogCloudDelay 5`: files show up after 5 s.
/// - `-gymlogFirstRun YES` (AppStore): empty store, nothing imported yet.
enum BackupDebug {
    static let mode: String? = TestStore.isActive ? UserDefaults.standard.string(forKey: "gymlogCloud") : nil
    private static let launchedAt = Date()

    static func folder(_ name: String) -> URL {
        (FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: GymStore.appGroupID) ?? URL.applicationSupportDirectory)
            .appending(path: "UITestStore/\(name)")
    }

    static var fakeCloud: URL? {
        switch mode {
        case "on": folder("FakeCloud")
        case "broken": folder("GymLog-UITest.store/not-a-folder")
        default: nil
        }
    }

    static var cloudHasAnswered: Bool {
        Date().timeIntervalSince(launchedAt) >= UserDefaults.standard.double(forKey: "gymlogCloudDelay")
    }

    /// `-gymlogDieAfterRestore YES`: killed right after the restored data was saved, before anything else is noted.
    static func dieAfterRestoreIfAsked() {
        if TestStore.isActive, UserDefaults.standard.bool(forKey: "gymlogDieAfterRestore") { kill(getpid(), SIGKILL) }
    }

    /// `-gymlogPokeDuringRestore YES`: in the moment between the restored data being saved and the store being
    /// reopened, a lock-screen Done for the first set of the restored workout (must do nothing) and a watch Done for
    /// its second set (must wait, then count in the new store).
    @MainActor static func pokeIfAsked(_ container: ModelContainer) async {
        guard TestStore.isActive, UserDefaults.standard.bool(forKey: "gymlogPokeDuringRestore"),
              let workout = QuickSet.activeWorkout(in: ModelContext(container)),
              let sets = workout.sortedEntries.first?.sortedSets, sets.count > 1 else { return }
        await LockScreenActions.completeSet(id: sets[0].id)
        await LockScreenActions.skipRest()
        _ = PhoneWatchBridge.shared.handle(WatchCommand(.completeSet(workoutID: workout.id, setID: sets[1].id, weight: nil, reps: nil)))
    }

    static func prepare() {
        _ = launchedAt
        guard TestStore.isActive else { return }
        if TestStore.mode == "fresh" { UserDefaults.standard.removeObject(forKey: "backupStatus") }
        if UserDefaults.standard.bool(forKey: "gymlogCloudClear") {
            for name in ["FakeCloud", "LocalBackups"] { try? FileManager.default.removeItem(at: folder(name)) }
        }
    }
}
#endif

import GymCore
import SwiftData
import UIKit

/// Automatic backups and restoring one. A backup runs after every finished workout, import, restore and "Delete all
/// data", and for other changes at most every 10 minutes and when he leaves the app; one at a time. What is still due
/// after a kill or a failure runs at the next launch. "Delete all data" and a restore first save a pinned backup.
@MainActor @Observable
final class BackupCenter {
    static let shared = BackupCenter()

    struct Item: Identifiable, Hashable {
        enum Place { case cloud, phone }
        let entry: BackupEntry
        let place: Place
        var id: URL { entry.url }
    }

    struct Banner: Equatable {
        let title: String
        let detail: String
        let isFailure: Bool
    }

    private(set) var status: BackupStatus
    /// Nil until looked up. Always false in a build without iCloud (`BackupPlaces.buildHasCloud`).
    private(set) var cloudIsOn: Bool?
    private(set) var isBackingUp = false
    /// Whether the newest iCloud backup has left the phone; nil when unknown or not in iCloud.
    private(set) var isUploaded: Bool?
    private(set) var banner: Banner?
    /// A backup being checked and copied, before anything is replaced.
    private(set) var preparingID: Item.ID?
    /// 0...1 while the data is being replaced: the whole app shows `RestoringView` instead of its screens.
    private(set) var replaceProgress: Double?

    @ObservationIgnored private var container: ModelContainer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var throttle = ChangeBackupThrottle()
    @ObservationIgnored private var changeTask: Task<Void, Never>?
    @ObservationIgnored private var requests = 0
    @ObservationIgnored private lazy var runner = BackupRunner { await BackupCenter.shared.backUp() }
    private let defaults = UserDefaults.standard

    private init() {
        #if DEBUG
        BackupDebug.prepare()
        #endif
        status = BackupStatus.load(UserDefaults.standard)
    }

    /// Off for UI tests that don't ask for it.
    private var isAutomatic: Bool {
        #if DEBUG
        if TestStore.isActive { return BackupDebug.mode != nil }
        #endif
        return true
    }

    // MARK: Backing up

    /// Call each time a store was opened (`Boot.open`).
    func start(container: ModelContainer) {
        self.container = container
        guard observers.isEmpty else { return }
        let notifications = NotificationCenter.default
        observers = [
            notifications.addObserver(forName: .gymlogWorkoutFinished, object: nil, queue: .main) { _ in
                // A little later, so the work stays out of the finish animation.
                MainActor.assumeIsolated { BackupCenter.shared.request(after: .seconds(3)) }
            },
            // Every edit ends in a save of the app's main context (imports and restores use their own and ask themselves).
            notifications.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { note in
                guard Thread.isMainThread, let context = note.object as? ModelContext, Self.hasChanges(note) else { return }
                MainActor.assumeIsolated {
                    guard context === BackupCenter.shared.container?.mainContext else { return }
                    BackupCenter.shared.dataChanged()
                }
            },
            notifications.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { BackupCenter.shared.leftApp() }
            },
        ]
        Task {
            try? await Task.sleep(for: .seconds(5))
            await refreshCloudState()
            if BundledImport.isDone(AppStore.importDefaults), status.needsBackupAtLaunch(cloudAvailable: cloudIsOn == true) { request() }
        }
    }

    nonisolated private static func hasChanges(_ note: Notification) -> Bool {
        [ModelContext.NotificationKey.insertedIdentifiers, .updatedIdentifiers, .deletedIdentifiers].contains {
            (note.userInfo?[$0.rawValue] as? [PersistentIdentifier])?.isEmpty == false
        }
    }

    /// Not while he trains (every tick is a save, and finishing makes a backup anyway), but a workout left open for
    /// 30 minutes holds nothing up (`OpenWorkoutBackup`). It is in the backup with its sets.
    private var mayRunNow: Bool {
        guard let container else { return true }
        let open = QuickSet.activeWorkout(in: container.mainContext)
        return OpenWorkoutBackup.mayRun(open, lastEdit: open.flatMap { LastEditStore().load(for: $0.id) })
    }

    /// History, templates, exercises, measurements, photos, and the open workout once it is idle.
    private func dataChanged() {
        guard isAutomatic, BundledImport.isDone(AppStore.importDefaults), let when = throttle.changed() else { return }
        update { $0.markDue() }
        changeTask?.cancel()
        changeTask = Task {
            try? await Task.sleep(for: .seconds(max(0, when.timeIntervalSinceNow)))
            // Until the workout is finished (its own backup cancels this), cancelled, paused or idle.
            while !Task.isCancelled, !mayRunNow { try? await Task.sleep(for: .seconds(60)) }
            guard !Task.isCancelled, throttle.isPending else { return }
            request()
        }
    }

    private func leftApp() {
        guard throttle.isPending, mayRunNow else { return }
        request()
    }

    func request(after delay: Duration = .zero) {
        guard isAutomatic else { return }
        run(after: delay)
    }

    /// "Back Up Now".
    func backUpNow() { run(after: .zero) }

    private func run(after delay: Duration) {
        requests += 1
        update { $0.markDue() }
        withBackgroundTime {
            if delay > .zero { try? await Task.sleep(for: delay) }
            await self.runner.request()
        }
    }

    /// Keeps the app running for the work if he leaves it (iOS gives about 30 s; what isn't finished stays due).
    private func withBackgroundTime(_ work: @escaping @MainActor () async -> Void) {
        var id = UIBackgroundTaskIdentifier.invalid
        let end = { @MainActor in
            guard id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
        id = UIApplication.shared.beginBackgroundTask(withName: "Backup") { MainActor.assumeIsolated { end() } }
        Task {
            await work()
            end()
        }
    }

    private func backUp() async {
        // During a restore: stays due, the restore asks again when it is done.
        guard let container, replaceProgress == nil else { return }
        isBackingUp = true
        defer { isBackingUp = false }
        let covered = requests
        changeTask?.cancel()
        throttle.started()
        if case .success = await write(container, kind: .regular), requests != covered { update { $0.markDue() } } // another run follows
        await refreshCloudState()
    }

    /// One backup, to iCloud or (iCloud off, or refusing the file) to this phone, noted in `status`. Fails only when
    /// neither worked.
    private func write(_ container: ModelContainer, kind: BackupKind) async -> Result<Void, Error> {
        let cloud = await BackupPlaces.cloudFolder()
        cloudIsOn = cloud != nil
        var sequence = 0
        update { sequence = $0.takeSequence() }
        let origin = BackupOrigin(appBuild: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?",
                                  deviceName: UIDevice.current.name, installID: status.installID, sequence: sequence, kind: kind)
        let outcome = await Self.write(container, cloud: cloud, origin: origin)
        var showBanner = false
        update {
            if let success = outcome.success { $0.succeeded(success) }
            if let failure = outcome.failure { showBanner = $0.failed(failure.localizedDescription, savedOnPhone: outcome.success != nil) }
        }
        if let success = outcome.success { NSLog("[backup] \(success.fileName), \(success.bytes) bytes, iCloud: \(success.inCloud)") }
        guard let failure = outcome.failure else { return .success(()) }
        NSLog("[backup] failed (saved on phone: \(outcome.success != nil)): \(failure)")
        if showBanner {
            banner = outcome.success != nil
                ? Banner(title: "Couldn't back up to iCloud", detail: "The backup is only on this iPhone for now. GymLog tries again later.", isFailure: true)
                : Banner(title: "Couldn't back up", detail: "Your workouts are safe in GymLog. It tries again after your next workout.", isFailure: true)
        }
        return outcome.success != nil ? .success(()) : .failure(failure)
    }

    /// The pinned backup made before everything is deleted or replaced; nothing to do when there is nothing to lose.
    private func writePinned(_ kind: BackupKind, _ container: ModelContainer) async throws {
        let context = container.mainContext
        try context.save()
        let rows = try context.fetchCount(FetchDescriptor<Workout>()) + context.fetchCount(FetchDescriptor<WorkoutTemplate>())
            + context.fetchCount(FetchDescriptor<BodyMeasurement>())
            + context.fetchCount(FetchDescriptor<Exercise>(predicate: #Predicate { $0.isCustom || $0.photoFileName != nil || $0.pinnedNote != nil }))
        if rows > 0 { try await write(container, kind: kind).get() }
    }

    /// Before "Delete all data". Returns why it failed (then nothing may be deleted).
    func backUpBeforeDelete() async -> String? {
        guard let container else { return "GymLog's data isn't open." }
        guard !isAddingWorkouts else { return Self.addingMessage }
        do { try await writePinned(.beforeDelete, container); return nil } catch { return error.localizedDescription }
    }

    /// New workouts from an app update are being added (`FirstLaunchImport`): no restore or "Delete all data" until done.
    @ObservationIgnored private(set) var isAddingWorkouts = false
    private static let addingMessage = "GymLog is still adding new workouts. Try again in a moment."

    /// Saves a pinned backup, then runs `add`, with time to finish if he leaves the app. False when the backup failed or
    /// a restore is under way: then `add` did not run.
    func addWorkouts(_ add: @escaping @MainActor () async -> Void) async -> Bool {
        guard let container, !isAddingWorkouts, preparingID == nil, replaceProgress == nil else { return false }
        isAddingWorkouts = true
        defer { isAddingWorkouts = false }
        return await withCheckedContinuation { done in
            withBackgroundTime {
                do {
                    try await self.writePinned(.beforeImport, container)
                    await add()
                    done.resume(returning: true)
                } catch {
                    done.resume(returning: false)
                }
            }
        }
    }

    nonisolated private static var surroundings: BackupSurroundings { BackupSurroundings(photosDirectory: MediaLibrary.photosDirectory) }

    nonisolated private static func write(_ container: ModelContainer, cloud: URL?,
                                          origin: BackupOrigin) async -> (success: BackupStatus.Success?, failure: Error?) {
        await Task.detached(priority: .utility) {
            do {
                let payload = try BackupExport.payload(of: container, surroundings: surroundings)
                let data = try BackupFile.encode(payload, origin: origin)
                let name = BackupName(origin: origin, workouts: payload.counts.workouts)
                func save(_ folder: URL, inCloud: Bool) throws -> BackupStatus.Success {
                    #if DEBUG
                    try SafetyDebug.failBackupIfAsked()
                    #endif
                    try BackupFolder(folder).write(data, name: name)
                    return .init(date: origin.createdAt, bytes: data.count, workouts: name.workouts, inCloud: inCloud, fileName: name.fileName)
                }
                guard let cloud else { return (try save(BackupPlaces.localFolder, inCloud: false), nil) }
                do {
                    return (try save(cloud, inCloud: true), nil)
                } catch {
                    return (try? save(BackupPlaces.localFolder, inCloud: false), error)
                }
            } catch {
                return (nil, error)
            }
        }.value
    }

    private func update(_ change: (inout BackupStatus) -> Void) {
        change(&status)
        status.save(defaults)
    }

    func dismissFailure() { update { $0.dismissFailure() } }
    func dismissBanner() { banner = nil }

    /// iCloud on or off, and whether the last backup is uploaded (Settings asks when it opens).
    func refreshCloudState() async {
        let cloud = await BackupPlaces.cloudFolder()
        cloudIsOn = cloud != nil
        guard let cloud, let last = status.lastSuccess, last.inCloud else { isUploaded = nil; return }
        let url = cloud.appending(path: last.fileName)
        isUploaded = await Task.detached {
            (try? url.resourceValues(forKeys: [.ubiquitousItemIsUploadedKey]))?.ubiquitousItemIsUploaded
        }.value
    }

    // MARK: Listing

    /// All backups, iCloud first, newest first in each place.
    func items(patience: Duration) async -> [Item] {
        let cloud = await BackupPlaces.cloudFolder()
        cloudIsOn = cloud != nil
        let phone = await Task.detached {
            BackupFolder(BackupPlaces.localFolder).entries().map { Item(entry: $0, place: .phone) }
        }.value
        guard let cloud else { return phone }
        return await CloudListing.find(in: cloud, patience: patience).map { Item(entry: $0, place: .cloud) } + phone
    }

    nonisolated static func manifest(of item: Item) async -> BackupManifest? {
        await Task.detached(priority: .utility) { try? BackupFolder(item.entry.url.deletingLastPathComponent()).manifest(item.entry) }.value
    }

    // MARK: Restoring

    /// Replaces everything with a backup. The file is downloaded and checked completely, and a pinned backup of the
    /// current data saved, before anything changes; the replacement itself is one save. Then the store is opened afresh, so no
    /// screen keeps a deleted workout. Returns why it was refused, nil when it went through.
    func restore(_ item: Item) async -> String? {
        guard preparingID == nil, replaceProgress == nil else { return "Another restore is still running." }
        guard let container else { return "GymLog's data isn't open." }
        guard !isAddingWorkouts else { return Self.addingMessage }
        guard QuickSet.activeWorkout(in: container.mainContext) == nil else { return "Finish or cancel your current workout first." }
        preparingID = item.id
        defer { preparingID = nil }

        let payload: BackupPayload
        do {
            payload = try await Task.detached(priority: .userInitiated) {
                try BackupFile.decode(BackupFolder(item.entry.url.deletingLastPathComponent()).read(item.entry)).payload
            }.value
            try await writePinned(.beforeRestore, container)
        } catch {
            return error.localizedDescription + " Nothing was changed."
        }
        // The watch may have started one while the file was downloading.
        guard QuickSet.activeWorkout(in: container.mainContext) == nil else { return "Finish or cancel your current workout first." }

        BundledImport.checkFileAgain(AppStore.importDefaults)
        // From here until `Boot.open`: nothing from the lock screen, a notification or the watch touches the store.
        SharedStoreAccess.isReplacing = true
        PhoneWatchBridge.shared.storeWillBeReplaced()
        replaceProgress = 0
        try? await Task.sleep(for: .milliseconds(700)) // every screen (and the Settings sheet) is gone before models are deleted
        let result: Result<Void, Error> = await withCheckedContinuation { done in
            withBackgroundTime {
                done.resume(returning: await Task.detached(priority: .userInitiated) {
                    Result {
                        try BackupRestore.apply(payload, to: container, surroundings: Self.surroundings) { value in
                            Task { @MainActor in
                                if let now = self.replaceProgress { self.replaceProgress = max(now, value) }
                            }
                        }
                    }
                }.value)
            }
        }
        #if DEBUG
        if case .success = result {
            BackupDebug.dieAfterRestoreIfAsked()
            await BackupDebug.pokeIfAsked(container)
        }
        #endif
        switch result {
        case .success:
            BundledImport.markDone(AppStore.importDefaults)
            ProfileDashboardModel.shared.reset()
            let n = payload.counts.workouts
            banner = Banner(title: "Backup restored", detail: "\(Fmt.weight(Double(n))) \(n == 1 ? "workout" : "workouts") from \(item.entry.name.createdAt.formatted(date: .abbreviated, time: .shortened)).", isFailure: false)
        case .failure(let error):
            NSLog("[backup] restore failed: \(error)")
            banner = Banner(title: "Couldn't restore the backup", detail: "Nothing was changed. \(error.localizedDescription)", isFailure: true)
        }
        AppBoot.shared.reopen()
        replaceProgress = nil
        if case .success = result { request(after: .seconds(2)) }
        return nil
    }
}

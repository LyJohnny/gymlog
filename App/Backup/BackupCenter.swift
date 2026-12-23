import GymCore
import SwiftData
import UIKit

/// Automatic backups and restoring one. A backup runs after every finished workout, import, restore and "Delete all
/// data", one at a time; what is still due after a kill or a failure runs at the next launch.
@MainActor @Observable
final class BackupCenter {
    static let shared = BackupCenter()

    struct Item: Identifiable, Hashable {
        enum Place { case cloud, phone, beforeRestore }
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
    /// Nil until looked up.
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
    @ObservationIgnored private var observer: NSObjectProtocol?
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

    /// Call each time a store was opened.
    func start(container: ModelContainer) {
        self.container = container
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: .gymlogWorkoutFinished, object: nil, queue: .main) { _ in
            // A little later, so the work stays out of the finish animation.
            MainActor.assumeIsolated { BackupCenter.shared.request(after: .seconds(3)) }
        }
        Task {
            try? await Task.sleep(for: .seconds(5))
            await refreshCloudState()
            if BundledImport.isDone(AppStore.importDefaults), status.needsBackupAtLaunch(cloudAvailable: cloudIsOn == true) { request() }
        }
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
        let cloud = await BackupPlaces.cloudFolder()
        cloudIsOn = cloud != nil
        let result = await Self.write(container, to: cloud ?? BackupPlaces.localFolder, origin: origin, inCloud: cloud != nil)
        switch result {
        case .success(let success):
            update {
                $0.succeeded(success)
                if requests != covered { $0.markDue() } // changed meanwhile: another run follows
            }
            NSLog("[backup] \(success.fileName), \(success.bytes) bytes, iCloud: \(success.inCloud)")
        case .failure(let error):
            NSLog("[backup] failed: \(error)")
            var showBanner = false
            update { showBanner = $0.failed(error.localizedDescription) }
            if showBanner {
                banner = Banner(title: "Couldn't back up", detail: "Your workouts are safe on this iPhone. GymLog tries again after your next workout.", isFailure: true)
            }
        }
        await refreshCloudState()
    }

    private var origin: BackupOrigin {
        BackupOrigin(appBuild: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?",
                     deviceName: UIDevice.current.name, installID: status.installID)
    }

    nonisolated private static var surroundings: BackupSurroundings { BackupSurroundings(photosDirectory: MediaLibrary.photosDirectory) }

    nonisolated private static func write(_ container: ModelContainer, to folder: URL, origin: BackupOrigin, inCloud: Bool,
                                          keep: Int = BackupRetention.newest, skipIfEmpty: Bool = false) async -> Result<BackupStatus.Success, Error> {
        await Task.detached(priority: .utility) {
            Result {
                let payload = try BackupExport.payload(of: container, surroundings: surroundings)
                let counts = payload.counts
                let name = BackupName(createdAt: origin.createdAt, workouts: counts.workouts, installID: origin.installID)
                let isEmpty = counts.workouts + counts.unfinishedWorkouts + counts.templates + counts.measurements == 0
                var bytes = 0
                if !(skipIfEmpty && isEmpty) {
                    let data = try BackupFile.encode(payload, origin: origin)
                    try BackupFolder(folder).write(data, name: name, keep: keep)
                    bytes = data.count
                }
                return BackupStatus.Success(date: origin.createdAt, bytes: bytes, workouts: counts.workouts, inCloud: inCloud, fileName: name.fileName)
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
                + BackupFolder(BackupPlaces.safetyFolder).entries().map { Item(entry: $0, place: .beforeRestore) }
        }.value
        guard let cloud else { return phone }
        return await CloudListing.find(in: cloud, patience: patience).map { Item(entry: $0, place: .cloud) } + phone
    }

    nonisolated static func manifest(of item: Item) async -> BackupManifest? {
        await Task.detached(priority: .utility) { try? BackupFolder(item.entry.url.deletingLastPathComponent()).manifest(item.entry) }.value
    }

    // MARK: Restoring

    /// Replaces everything with a backup. The file is downloaded and checked completely, and the current data copied to
    /// this phone, before anything changes; the replacement itself is one save. Then the store is opened afresh, so no
    /// screen keeps a deleted workout. Returns why it was refused, nil when it went through.
    func restore(_ item: Item) async -> String? {
        guard preparingID == nil, replaceProgress == nil else { return "Another restore is still running." }
        guard let container else { return "GymLog's data isn't open." }
        guard QuickSet.activeWorkout(in: container.mainContext) == nil else { return "Finish or cancel your current workout first." }
        preparingID = item.id
        defer { preparingID = nil }

        let payload: BackupPayload
        do {
            payload = try await Task.detached(priority: .userInitiated) {
                try BackupFile.decode(BackupFolder(item.entry.url.deletingLastPathComponent()).read(item.entry)).payload
            }.value
            try container.mainContext.save()
            _ = try await Self.write(container, to: BackupPlaces.safetyFolder, origin: origin, inCloud: false, keep: 3, skipIfEmpty: true).get()
        } catch {
            return error.localizedDescription + " Nothing was changed."
        }
        // The watch may have started one while the file was downloading.
        guard QuickSet.activeWorkout(in: container.mainContext) == nil else { return "Finish or cancel your current workout first." }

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

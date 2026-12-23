import GymCore
import SwiftData
import SwiftUI

/// First launch: look for a backup in iCloud and offer it first (`FirstLaunchView`), else import the bundled Strong CSV and seed the exercise library (the importer already ran the PR pass).
/// `BundledImport` sets its flag only once the import finished, and re-runs the idempotent import on every launch
/// until then, so a kill mid-import is completed next launch (without asking again: `BundledImport.isStarted`). Once
/// set (also by a restore or "Continue Without Importing"), "Delete all data" does not bring it back.
@MainActor @Observable
final class FirstLaunchImport {
    private(set) var isRunning = false
    private(set) var progress: Double = 0
    private(set) var summary: ImportSummary?
    private(set) var error: String?
    /// The error is about the bundled file itself (retrying can't help): the app can be used without the import.
    private(set) var canSkip = false

    /// Looking for backups.
    private(set) var isChecking: Bool
    /// The choice is on screen.
    private(set) var isChoosing = false
    /// "Don't Wait" was tapped.
    private(set) var stoppedEarly = false
    private(set) var items: [BackupCenter.Item] = []
    /// The backups offered: the newest, and the largest when it holds many more workouts.
    var offer: (newest: BackupCenter.Item, largest: BackupCenter.Item?)? {
        guard let offer = BackupFolder.offer(items.map(\.entry)), let newest = item(offer.newest) else { return nil }
        return (newest, offer.largest.flatMap(item))
    }
    private func item(_ entry: BackupEntry) -> BackupCenter.Item? { items.first { $0.entry == entry } }
    private var checking: Task<Void, Never>?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = AppStore.importDefaults) {
        self.defaults = defaults
        // From the first frame, so the tabs never flash up before the question.
        isChecking = Self.asks(defaults)
    }

    private static func asks(_ defaults: UserDefaults) -> Bool {
        #if DEBUG
        if TestStore.isActive, BackupDebug.mode == nil { return false }
        #endif
        return !BundledImport.isDone(defaults) && !BundledImport.isStarted(defaults)
    }

    /// Asks iCloud for backups; gives up after 15 s ("Check Again" starts over).
    func check() {
        checking?.cancel()
        isChecking = true
        isChoosing = false
        stoppedEarly = false
        checking = Task {
            let found = await BackupCenter.shared.items(patience: .seconds(15))
            guard !Task.isCancelled else { return }
            items = found
            isChecking = false
            isChoosing = true
        }
    }

    func stopChecking() {
        checking?.cancel()
        stoppedEarly = true
        isChecking = false
        isChoosing = true
    }

    /// "Continue Without Importing": the app opens with the exercise list only, now and on every later launch.
    func skip(container: ModelContainer) {
        _ = try? ExerciseLibrary.seed(into: container.mainContext)
        BundledImport.markDone(defaults)
        error = nil
        isChoosing = false
    }

    func runIfNeeded(container: ModelContainer) async {
        guard !isRunning else { return }
        guard !BundledImport.isDone(defaults) else {
            _ = try? ExerciseLibrary.seed(into: container.mainContext)
            return
        }
        guard Self.asks(defaults) else { return await importHistory(container: container) }
        if BundledImport.needsChoice(defaults, context: container.mainContext) {
            // A build without iCloud has nothing to wait for: import right away unless this phone has a backup.
            if !BackupPlaces.buildHasCloud, await BackupCenter.shared.items(patience: .zero).isEmpty {
                isChecking = false
                return await importHistory(container: container)
            }
            check()
        } else {
            // A restore was saved and the app killed right after it: settled.
            isChecking = false
            _ = try? ExerciseLibrary.seed(into: container.mainContext)
            BackupCenter.shared.request()
        }
    }

    func importHistory(container: ModelContainer) async {
        guard !isRunning else { return }
        let context = container.mainContext
        isChoosing = false
        // A missing or unreadable bundled file is said out loud (it used to look like an empty app).
        let text: String
        do {
            text = try BundledImport.bundledText(at: Bundle.main.url(forResource: "strong_workouts", withExtension: "csv"))
        } catch {
            _ = try? ExerciseLibrary.seed(into: context)
            self.error = error.localizedDescription
            canSkip = true
            return
        }
        BundledImport.markStarted(defaults)
        isRunning = true
        error = nil
        defer { isRunning = false }
        do {
            summary = try await BundledImport.runIfNeeded(text, container: container, defaults: defaults) { value in
                Task { @MainActor in self.progress = max(self.progress, value) }
            }
            try ExerciseLibrary.seed(into: context)
            BackupCenter.shared.request()
            #if DEBUG
            try? context.save()
            TestStore.saveSnapshotIfNeeded()
            #endif
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// The first import failed: say why and offer Retry (the import is idempotent, so retrying never duplicates).
struct ImportFailedView: View {
    let message: String
    let retry: () -> Void
    var skip: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 40)).foregroundStyle(Theme.danger)
            Text("Couldn't import your workouts").font(.title2.bold()).multilineTextAlignment(.center)
            Text(message).appFont(15).foregroundStyle(Theme.textDim).multilineTextAlignment(.center)
            Button("Retry", action: retry)
                .buttonStyle(.primary(.accent, fullWidth: false))
                .accessibilityIdentifier("importRetry")
            if let skip {
                Button("Continue Without Importing", action: skip)
                    .buttonStyle(.primary(.tint, fullWidth: false))
                    .accessibilityIdentifier("importSkip")
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg)
    }
}

struct ImportProgressView: View {
    let progress: Double

    var body: some View {
        VStack(spacing: 16) {
            Text("Importing your workouts").font(.title2.bold())
            ProgressView(value: progress).tint(Theme.accent).frame(maxWidth: 260)
            Text("\(Int(progress * 100))%").foregroundStyle(Theme.textDim).monospacedDigit()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg)
    }
}

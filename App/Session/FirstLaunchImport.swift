import GymCore
import SwiftData
import SwiftUI

/// First launch: look for a backup in iCloud and offer it first (`FirstLaunchView`), else start empty (the exercise
/// library only) and show the welcome (`WelcomeView`). The bundled Strong CSV (the owner's history) is imported only in
/// UI-test stores (`offersBundledHistory`); a Release build does not even carry the file.
/// `BundledImport` sets its flag only once the import finished, and re-runs the idempotent import on every launch
/// until then, so a kill mid-import is completed next launch (without asking again: `BundledImport.isStarted`). Once
/// set (also by a restore or "Continue Without Importing"), "Delete all data" does not bring it back.
/// An app update with a longer bundled file adds its new workouts quietly in the background (`addNewWorkouts`).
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
    /// The welcome is up: a new install was settled empty and its three questions were not answered or skipped yet.
    private(set) var showsWelcome: Bool
    static let welcomeKey = "welcomePending"

    /// Whether the bundled history may be imported or offered: only in UI-test stores (`-gymlogTestStore`), which are
    /// built on it. Everyone else starts empty, and an app update never adds it.
    static var offersBundledHistory: Bool {
        #if DEBUG
        return TestStore.isActive
        #else
        return false
        #endif
    }

    init(defaults: UserDefaults = AppStore.importDefaults) {
        self.defaults = defaults
        // From the first frame, so the tabs never flash up before the question.
        isChecking = Self.asks(defaults)
        showsWelcome = defaults.bool(forKey: Self.welcomeKey)
        #if DEBUG
        // `-gymlogWelcome YES`: the welcome over whatever store is open (screenshots, UI tests).
        if UserDefaults.standard.bool(forKey: "gymlogWelcome") { showsWelcome = true }
        #endif
    }

    private static func asks(_ defaults: UserDefaults) -> Bool {
        #if DEBUG
        if TestStore.isActive, BackupDebug.mode == nil { return false }
        #endif
        return !BundledImport.isDone(defaults) && !BundledImport.isStarted(defaults)
    }

    /// Asks iCloud for backups; gives up after 15 s ("Check Again" starts over).
    func check(container: ModelContainer) {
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
            settleIfNothingToOffer(container: container)
        }
    }

    func stopChecking(container: ModelContainer) {
        checking?.cancel()
        stoppedEarly = true
        isChecking = false
        isChoosing = true
        settleIfNothingToOffer(container: container)
    }

    /// No backup to restore and no bundled history to offer: nothing to ask, so start empty with the welcome.
    private func settleIfNothingToOffer(container: ModelContainer) {
        guard !Self.offersBundledHistory, offer == nil else { return }
        skip(container: container)
    }

    /// "Continue Without Importing": the app opens with the exercise list only, now and on every later launch. Outside
    /// UI-test stores the welcome comes next (once).
    func skip(container: ModelContainer) {
        _ = try? ExerciseLibrary.seed(into: container.mainContext)
        if !Self.offersBundledHistory {
            defaults.set(true, forKey: Self.welcomeKey)
            showsWelcome = true
        }
        BundledImport.markDone(defaults)
        error = nil
        isChoosing = false
    }

    /// The welcome was finished or skipped: never shown again.
    func finishWelcome() {
        defaults.removeObject(forKey: Self.welcomeKey)
        showsWelcome = false
    }

    func runIfNeeded(container: ModelContainer) async {
        guard !isRunning else { return }
        guard !BundledImport.isDone(defaults) else {
            _ = try? ExerciseLibrary.seed(into: container.mainContext)
            // Only where the bundled history belongs: it must never reach a tester's phone with an update.
            if Self.offersBundledHistory { Task { await addNewWorkouts(container: container) } }
            return
        }
        guard Self.asks(defaults) else { return await importHistory(container: container) }
        if BundledImport.needsChoice(defaults, context: container.mainContext) {
            // A build without iCloud has nothing to wait for: import right away unless this phone has a backup.
            if !BackupPlaces.buildHasCloud, await BackupCenter.shared.items(patience: .zero).isEmpty {
                isChecking = false
                guard Self.offersBundledHistory else { return skip(container: container) }
                return await importHistory(container: container)
            }
            check(container: container)
        } else {
            // A restore was saved and the app killed right after it: settled.
            isChecking = false
            _ = try? ExerciseLibrary.seed(into: container.mainContext)
            BackupCenter.shared.request()
        }
    }

    nonisolated private static func bundledText() throws -> String {
        let text = try BundledImport.bundledText(at: Bundle.main.url(forResource: "strong_workouts", withExtension: "csv"))
        #if DEBUG
        if TestStore.playsOldBuild { return TestStore.oldBundle(text) }
        #endif
        return text
    }

    /// The bundled file changed with an app update: adds what is new in it, once, after a pinned backup. Nothing on
    /// screen waits for it, and what goes wrong is only logged: the next launch tries again.
    private func addNewWorkouts(container: ModelContainer) async {
        let defaults = defaults
        try? await Task.sleep(for: .seconds(2)) // after the launch
        do {
            let new = try await Task.detached(priority: .utility) {
                try BundledImport.newWorkouts(Self.bundledText(), container: container, defaults: defaults)
            }.value
            guard new > 0 else { return }
            // Not while he is training: the import saves flags all over the history.
            while SharedStoreAccess.appContainer === container, QuickSet.activeWorkout(in: container.mainContext) != nil {
                try await Task.sleep(for: .seconds(30))
            }
            // A restored backup opened another store meanwhile: its own launch step does this.
            guard SharedStoreAccess.appContainer === container else { return }
            let saved = await BackupCenter.shared.addWorkouts {
                do {
                    let text = try await Task.detached { try Self.bundledText() }.value
                    let summary = try await BundledImport.addNew(text, container: container, defaults: defaults)
                    NSLog("[import] update: \(summary?.workouts ?? 0) added, \(summary?.covered ?? 0) already logged in GymLog")
                } catch {
                    NSLog("[import] update failed: \(error)")
                }
            }
            guard saved else { return NSLog("[import] update: no backup, nothing added") }
            BackupCenter.shared.request()
        } catch {
            NSLog("[import] update failed: \(error)")
        }
    }

    func importHistory(container: ModelContainer) async {
        guard !isRunning else { return }
        let context = container.mainContext
        isChoosing = false
        // A missing or unreadable bundled file is said out loud (it used to look like an empty app).
        let text: String
        do {
            text = try Self.bundledText()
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

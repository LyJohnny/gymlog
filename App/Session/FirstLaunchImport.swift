import GymCore
import SwiftData
import SwiftUI

/// First launch: import the bundled Strong CSV and seed the exercise library (the importer already ran the PR pass).
/// `BundledImport` sets its flag only once the import finished, and re-runs the idempotent import on every launch
/// until then, so a kill mid-import is completed next launch. Once set, "Delete all data" does not bring it back.
@MainActor @Observable
final class FirstLaunchImport {
    private(set) var isRunning = false
    private(set) var progress: Double = 0
    private(set) var summary: ImportSummary?
    private(set) var error: String?
    /// The error is about the bundled file itself (retrying can't help): the app can be used without the import.
    private(set) var canSkip = false

    /// "Continue Without Importing" (missing/unreadable bundled file): the app opens with the exercise list only.
    func skip(container: ModelContainer) {
        _ = try? ExerciseLibrary.seed(into: container.mainContext)
        error = nil
    }

    func runIfNeeded(container: ModelContainer, defaults: UserDefaults = AppStore.importDefaults) async {
        let context = container.mainContext
        guard !isRunning else { return }
        guard !BundledImport.isDone(defaults) else {
            _ = try? ExerciseLibrary.seed(into: context)
            return
        }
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
        isRunning = true
        error = nil
        defer { isRunning = false }
        do {
            summary = try await BundledImport.runIfNeeded(text, container: container, defaults: defaults) { value in
                Task { @MainActor in self.progress = max(self.progress, value) }
            }
            try ExerciseLibrary.seed(into: context)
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

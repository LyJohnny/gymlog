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

    func runIfNeeded(container: ModelContainer, defaults: UserDefaults = AppStore.importDefaults) async {
        let context = container.mainContext
        guard !isRunning else { return }
        guard !BundledImport.isDone(defaults),
              let url = Bundle.main.url(forResource: "strong_workouts", withExtension: "csv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            _ = try? ExerciseLibrary.seed(into: context)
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

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 40)).foregroundStyle(Theme.danger)
            Text("Couldn't import your workouts").font(.title2.bold()).multilineTextAlignment(.center)
            Text(message).appFont(15).foregroundStyle(Theme.textDim).multilineTextAlignment(.center)
            Button("Retry", action: retry)
                .buttonStyle(.primary(.accent, fullWidth: false))
                .accessibilityIdentifier("importRetry")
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

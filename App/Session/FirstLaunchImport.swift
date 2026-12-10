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

    func runIfNeeded(container: ModelContainer, defaults: UserDefaults = GymStore.sharedDefaults) async {
        let context = container.mainContext
        guard !isRunning else { return }
        guard !BundledImport.isDone(defaults),
              let url = Bundle.main.url(forResource: "strong_workouts", withExtension: "csv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            _ = try? ExerciseLibrary.seed(into: context)
            return
        }
        isRunning = true
        defer { isRunning = false }
        do {
            summary = try await BundledImport.runIfNeeded(text, container: container, defaults: defaults) { value in
                Task { @MainActor in self.progress = max(self.progress, value) }
            }
            try ExerciseLibrary.seed(into: context)
        } catch {
            self.error = error.localizedDescription
        }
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

import GymCore
import SwiftData
import SwiftUI

/// First launch: if the store has no workouts, import the bundled Strong CSV, seed the exercise library (the importer
/// already ran the PR pass).
@MainActor @Observable
final class FirstLaunchImport {
    private(set) var isRunning = false
    private(set) var progress: Double = 0
    private(set) var summary: ImportSummary?
    private(set) var error: String?

    func runIfNeeded(container: ModelContainer) async {
        let context = container.mainContext
        guard !isRunning, (try? context.fetchCount(FetchDescriptor<Workout>())) == 0,
              let url = Bundle.main.url(forResource: "strong_workouts", withExtension: "csv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            _ = try? ExerciseLibrary.seed(into: context)
            return
        }
        isRunning = true
        defer { isRunning = false }
        do {
            summary = try await StrongCSVImporter.importCSV(text, into: container) { value in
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

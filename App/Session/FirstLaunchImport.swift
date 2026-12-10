import GymCore
import SwiftData
import SwiftUI

/// First launch ever: import the bundled Strong CSV and seed the exercise library (the importer already ran the PR
/// pass). Runs once: a flag in app-group defaults stops "Delete all data" from bringing the file back next launch.
@MainActor @Observable
final class FirstLaunchImport {
    private(set) var isRunning = false
    private(set) var progress: Double = 0
    private(set) var summary: ImportSummary?
    private(set) var error: String?

    static let doneKey = "bundledImportDone"

    func runIfNeeded(container: ModelContainer, defaults: UserDefaults = GymStore.sharedDefaults) async {
        let context = container.mainContext
        guard !isRunning else { return }
        if !defaults.bool(forKey: Self.doneKey), ((try? context.fetchCount(FetchDescriptor<Workout>())) ?? 0) > 0 {
            defaults.set(true, forKey: Self.doneKey) // installed before the flag existed
        }
        guard !defaults.bool(forKey: Self.doneKey),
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
            defaults.set(true, forKey: Self.doneKey)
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

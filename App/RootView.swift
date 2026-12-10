import GymCore
import SwiftData
import SwiftUI

enum AppTab: Hashable { case profile, history, start, exercises, measure }

struct RootView: View {
    @Environment(\.modelContext) private var context
    @State private var tab: AppTab = .start
    @State private var importer = FirstLaunchImport()

    var body: some View {
        Group {
            if importer.isRunning {
                ImportProgressView(progress: importer.progress)
            } else {
                TabView(selection: $tab) {
                    Tab("Profile", systemImage: "person.crop.circle", value: .profile) { ProfileView() }
                    Tab("History", systemImage: "clock.arrow.circlepath", value: .history) { HistoryView() }
                    Tab("Start Workout", systemImage: "plus", value: .start) { StartView() }
                    Tab("Exercises", systemImage: "dumbbell", value: .exercises) { ExercisesView() }
                    Tab("Measure", systemImage: "ruler", value: .measure) { MeasureView() }
                }
            }
        }
        .background(Theme.bg)
        .task { await importer.runIfNeeded(container: context.container) }
    }
}

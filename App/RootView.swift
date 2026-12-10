import GymCore
import SwiftData
import SwiftUI

enum AppTab: Hashable { case profile, history, start, exercises, measure }

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(WorkoutSession.self) private var session
    @State private var tab: AppTab = .start
    @State private var importer = FirstLaunchImport()

    var body: some View {
        @Bindable var session = session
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
                .modifier(WorkoutMiniBarAccessory(isEnabled: session.activeWorkout != nil && session.presentedSummary == nil) {
                    WorkoutMiniBar()
                })
                .sheet(isPresented: sheetBinding) {
                    WorkoutSheet()
                }
                .overlay(alignment: .top) { ToastOverlay() }
            }
        }
        .background(Theme.bg)
        .task {
            await importer.runIfNeeded(container: context.container)
            #if DEBUG
            WorkoutDebug.apply(session: session, context: context, tab: $tab)
            #endif
        }
    }

    /// The workout sheet is up while a workout is active and expanded, or while its summary shows. Swiping it down
    /// minimises the workout (or closes the summary).
    private var sheetBinding: Binding<Bool> {
        Binding {
            (session.activeWorkout != nil && session.isExpanded) || session.presentedSummary != nil
        } set: { shown in
            guard !shown else { return }
            if session.presentedSummary != nil { session.dismissSummary() } else { session.isExpanded = false }
        }
    }
}

/// `tabViewBottomAccessory` that can be hidden (iOS 26.1+ API; on 26.0 it is always attached but empty when disabled).
private struct WorkoutMiniBarAccessory<Bar: View>: ViewModifier {
    let isEnabled: Bool
    @ViewBuilder let bar: () -> Bar

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: isEnabled) { bar() }
        } else {
            content.tabViewBottomAccessory { if isEnabled { bar() } }
        }
    }
}

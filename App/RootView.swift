import GymCore
import SwiftData
import SwiftUI

enum AppTab: Hashable { case profile, history, start, exercises }

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(WorkoutSession.self) private var session
    @State private var tab: AppTab = .start
    @State private var importer = FirstLaunchImport()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var session = session
        Group {
            if importer.isRunning {
                ImportProgressView(progress: importer.progress)
            } else if let error = importer.error {
                ImportFailedView(message: error, retry: {
                    Task { await importer.runIfNeeded(container: context.container) }
                }, skip: importer.canSkip ? { importer.skip(container: context.container) } : nil)
            } else {
                RootTabs(tab: $tab, showsMiniBar: session.activeWorkout != nil && session.presentedSummary == nil)
                .sheet(isPresented: sheetBinding) {
                    WorkoutSheet()
                }
                .overlay { ToastOverlay() }
            }
        }
        .background(Theme.bg)
        .overlay(alignment: .top) { SaveErrorBanner() }
        .task {
            #if DEBUG
            MediaDebug.apply(context: context)
            #endif
            await importer.runIfNeeded(container: context.container)
            // Decode the exercise how-to JSON off the main thread before the first thumbnail needs it.
            Task.detached(priority: .utility) { _ = MediaLibrary.media }
            #if DEBUG
            switch WorkoutDebug.screen {
            case "profile", "measure", "measureDetail", "muscles", "profilePRs", "profileParts", "profileTop", "profileBottom",
                 "settings", "settingsData", "settingsVideo": tab = .profile
            case "history": tab = .history
            case "start": tab = .start
            case "exercises": tab = .exercises
            default: break
            }
            WorkoutDebug.resetTemplate(context: context)
            WorkoutDebug.apply(session: session, context: context, tab: $tab)
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { session.reloadRestTimerFromStore() }
            // Keypad digits are kept in memory until focus moves (`setWeight(commit: false)`): leaving the app saves them.
            if phase != .active { session.commitPendingEdits() }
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

/// The four root screens in the system TabView: its iOS 26 Liquid Glass bar floats over the content, minimises to a
/// small pill while scrolling down and comes back on scrolling up. The "now playing" workout bar is the TabView's bottom
/// accessory (it folds in beside the minimised bar). Each tab keeps its own scroll position and navigation path.
private struct RootTabs: View {
    @Binding var tab: AppTab
    let showsMiniBar: Bool

    /// Sideways offset of the visible screen while a tab swipe is under the finger or sliding in.
    @State private var dragX: CGFloat = 0
    @State private var width: CGFloat = 390
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TabView(selection: $tab) {
            ForEach(AppTab.allCases, id: \.self) { t in
                Tab(t.title, systemImage: t.symbol, value: t) {
                    // Only the visible screen moves; the bar stays put.
                    screen(t).offset(x: t == tab ? dragX : 0)
                }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .workoutAccessory(showsMiniBar)
        .tint(Theme.accent)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max($0, 1) }
        .gesture(TabSwipeGesture(onChanged: dragChanged, onEnded: dragEnded))
        .onChange(of: tab) { Haptics.selection() }
    }

    // MARK: Swipe between tabs

    private static let slideBack = Animation.spring(response: 0.3, dampingFraction: 0.85)

    /// The screen follows the finger; past either end it moves a third as far (rubber band). Reduce Motion: no follow.
    private func dragChanged(_ t: CGFloat) {
        guard !reduceMotion else { return }
        dragX = tab.neighbour(t < 0 ? 1 : -1) == nil ? t / 3 : t
    }

    /// A quarter of the width, or a flick, moves to the neighbour: the old screen slides out, the new one slides in
    /// from the same side. Otherwise the screen springs back.
    private func dragEnded(_ t: CGFloat, _ v: CGFloat) {
        let step = t < 0 ? 1 : -1
        let flick = abs(v) > 500 && (v < 0) == (t < 0)
        guard t != 0, abs(t) > width * 0.25 || flick, let next = tab.neighbour(step) else {
            withAnimation(Self.slideBack) { dragX = 0 }
            return
        }
        guard !reduceMotion else { dragX = 0; tab = next; return }
        withAnimation(.easeIn(duration: 0.12)) {
            dragX = -CGFloat(step) * width
        } completion: {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                tab = next
                dragX = CGFloat(step) * width
            }
            withAnimation(Self.slideBack) { dragX = 0 }
        }
    }

    @ViewBuilder private func screen(_ t: AppTab) -> some View {
        switch t {
        case .profile: ProfileView()
        case .history: HistoryView()
        case .start: StartView()
        case .exercises: ExercisesView()
        }
    }
}

private extension View {
    /// The mini workout bar as the tab bar's bottom accessory while a workout is minimised. iOS 26.0 has no way to
    /// hide an accessory without rebuilding the TabView (which would lose every tab's state), so there it floats just
    /// above the bar instead.
    @ViewBuilder func workoutAccessory(_ shown: Bool) -> some View {
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: shown) { WorkoutMiniBar() }
        } else {
            overlay(alignment: .bottom) {
                if shown {
                    WorkoutMiniBar()
                        .padding(.horizontal, 20)
                        .padding(.bottom, 64)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: shown)
        }
    }
}

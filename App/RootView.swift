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
            if importer.isChecking || importer.isChoosing {
                FirstLaunchView(importer: importer,
                                importHistory: { Task { await importer.importHistory(container: context.container) } },
                                startEmpty: { importer.skip(container: context.container) })
            } else if importer.isRunning {
                ImportProgressView(progress: importer.progress)
            } else if let error = importer.error {
                ImportFailedView(message: error, retry: {
                    Task { await importer.importHistory(container: context.container) }
                }, skip: importer.canSkip ? { importer.skip(container: context.container) } : nil)
            } else if importer.showsWelcome {
                WelcomeView(done: importer.finishWelcome)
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
                 _ where WorkoutDebug.screen?.hasPrefix("settings") == true || RecapDebug.kind != nil: tab = .profile
            case "history": tab = .history
            case "start": tab = .start
            case "exercises": tab = .exercises
            default: break
            }
            WorkoutDebug.resetTemplate(context: context)
            WorkoutDebug.apply(session: session, context: context, tab: $tab)
            #endif
        }
        .onReceive(NotificationCenter.default.publisher(for: .gymlogOpenStart)) { _ in tab = .start }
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

/// The four root screens as side-by-side pages (`TabPager`: each keeps its scroll position and navigation path,
/// swipe sideways to move between them) under the app's floating glass bar (`GymTabBar`, after Instagram's iOS 26
/// bar), with the "now playing" workout row as a glass capsule just above it while a workout is minimised. Content
/// scrolls under both and dims out behind them (`BottomFade`); the pages' extra bottom safe area ends above them, so
/// every tab's last row can be reached. The app's first frame is only the title and the bar (`LaunchFrame`); the pages
/// come right after it.
private struct RootTabs: View {
    @Binding var tab: AppTab
    let showsMiniBar: Bool

    @State private var pager = TabPagerModel()
    @State private var showsPages = false
    /// Height of the bars from the screen's bottom edge to just above the topmost one.
    @State private var barsHeight: CGFloat = GymTabBar.barHeight + GymTabBar.bottomGap + 8
    @State private var pageWidth: CGFloat = 402
    @State private var sheets = RootSheets()
    @Environment(\.modelContext) private var context
    @Environment(WorkoutSession.self) private var session

    var body: some View {
        Group {
            if showsPages {
                TabPager(selection: $tab, model: pager, bottomInset: barsHeight) { t in
                    AnyView(screen(t)
                        .environment(session)
                        .environment(sheets)
                        .modelContext(context)
                        .accentPalette(t.palette))
                }
                .ignoresSafeArea()
            } else {
                LaunchFrame(showsTitle: tab == .start)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = max($0, 1) }
        .overlay(alignment: .bottom) { BottomFade(model: pager, barsHeight: barsHeight) }
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                // Down here (counted in `barsHeight`) it covers no header button and no last row.
                BackupBanner()
                if showsMiniBar {
                    MiniBarSlot(model: pager)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                GymTabBar(selection: tab, model: pager, pageWidth: pageWidth, onSelect: select)
            }
            .padding(.bottom, GymTabBar.bottomGap)
            // Measured from the screen's bottom edge, plus 8 pt of air above the topmost capsule.
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barsHeight = $0 + 8 }
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: showsMiniBar)
            // Placed from the screen's bottom edge; the keyboard covers the bars instead of lifting them.
            .ignoresSafeArea(.all, edges: .bottom)
        }
        .sheet(item: $sheets.shown) { sheet in
            switch sheet {
            // Settings takes the colour of the tab it was opened from (the sheet covers the tab bar, so the tab can't
            // change while it is up); Recap is always the Profile colour.
            case .settings: ProfileSettingsView().accentPalette(tab.palette)
            case .recap: RecapView().accentPalette(.pink)
            }
        }
        .onChange(of: tab) {
            Haptics.selection()
            pager.setBarShrunk(false)
            // A field focused on the page that left (History or Exercises search) must not keep the keyboard up.
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
        .task {
            #if DEBUG
            LaunchTrace.mark("first frame")
            #endif
            // One frame: the launch frame is on screen before the pages take the main thread.
            try? await Task.sleep(for: .milliseconds(16))
            showsPages = true
        }
        #if DEBUG
        .task { await FrameStats.playTabTaps(select) }
        .task {
            // `-gymlogTab <id>` (screenshots): switch to that tab 2 s after launch; with `-gymlogOpenSettings YES`, then
            // open Settings over it (shows that Settings takes the colour of the tab it was opened from).
            let defaults = UserDefaults.standard
            guard let id = defaults.string(forKey: "gymlogTab"), let t = AppTab.allCases.first(where: { $0.id == id }) else { return }
            try? await Task.sleep(for: .seconds(2))
            select(t)
            guard defaults.bool(forKey: "gymlogOpenSettings") else { return }
            try? await Task.sleep(for: .seconds(1.5))
            sheets.shown = .settings
        }
        #endif
    }

    /// Tapping the current tab: back to its first screen, or to the top (`PagerController.goHome`).
    private func select(_ t: AppTab) {
        pager.jump()
        if t == tab { pager.onReselect?() } else { tab = t }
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

/// The app's first frame: Start's title where Start draws it, on the app background (the bar is already real).
private struct LaunchFrame: View {
    let showsTitle: Bool

    var body: some View {
        ZStack(alignment: .top) {
            Theme.bg.ignoresSafeArea()
            if showsTitle {
                TopBar(title: "Start Workout") {
                    TopBarButton(symbol: "magnifyingglass", label: "Search templates") {}
                    TopBarButton(symbol: "plus", label: "New template") {}
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Dims what scrolls behind the floating bar and the workout row into the background colour, like Instagram's: starts
/// above the topmost capsule, nearly solid between the capsules and below them. Follows the bar when it shrinks; never
/// takes a touch. Reduce Transparency: solid from the topmost capsule down.
private struct BottomFade: View {
    let model: TabPagerModel
    let barsHeight: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// How far above the capsules the dimming starts.
    private static let reach: CGFloat = 40

    var body: some View {
        let height = barsHeight + Self.reach
        LinearGradient(stops: [
            .init(color: Theme.bg.opacity(0), location: 0),
            .init(color: Theme.bg.opacity(reduceTransparency ? 1 : 0.7), location: Self.reach / height),
            .init(color: Theme.bg.opacity(reduceTransparency ? 1 : 0.94), location: min(1, (Self.reach + 50) / height)),
            .init(color: Theme.bg.opacity(reduceTransparency ? 1 : 0.96), location: 1),
        ], startPoint: .top, endPoint: .bottom)
        .frame(height: height)
        .offset(y: model.barShrunk ? GymTabBar.shrinkDrop : 0)
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86), value: model.barShrunk)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85), value: barsHeight)
        .ignoresSafeArea(.all, edges: .bottom)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The workout row above the bar, as wide as the bar. When the bar shrinks it follows the bar's top down.
private struct MiniBarSlot: View {
    let model: TabPagerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        WorkoutMiniBar()
            .frame(width: GymTabBar.width)
            .offset(y: model.barShrunk ? GymTabBar.shrinkDrop : 0)
            .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86), value: model.barShrunk)
    }
}

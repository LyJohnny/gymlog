#if DEBUG
import ActivityKit
import GymCore
import SwiftData
import SwiftUI
import UIKit
import UserNotifications

/// DEBUG launch arguments for the system area (simulator checks without tapping):
/// - `-gymlogDebugRest 20`: cancels any active workout, starts the most recently done template and checks its first
///   set with a 20 s rest, all through `WorkoutSession` and this controller (the real code path).
/// - `-gymlogDebugIntent skip|done` (with `-gymlogDebugRest`): 3 s later runs the lock-screen Skip intent, or the Done
///   intent twice for the next set (idempotency), exactly as the system would, and logs the result.
/// - `-gymlogScreen systemGallery`: shows the Live Activity and widget faces with real data over the app;
///   `systemWidgets` starts at the widgets (no scrolling needed for simctl screenshots).
@MainActor
enum SystemDebug {
    private static var galleryWindow: UIWindow?
    private static var sceneObserver: NSObjectProtocol?

    static func handleLaunchArguments(controller: PersistingRestTimerController) {
        let defaults = UserDefaults.standard
        let rest = defaults.integer(forKey: "gymlogDebugRest")
        if rest > 0 { startRest(seconds: rest, controller: controller) }
        switch defaults.string(forKey: "gymlogScreen") {
        case "systemGallery": showGalleryWhenSceneActivates(widgetsOnly: false)
        case "systemWidgets": showGalleryWhenSceneActivates(widgetsOnly: true)
        default: break
        }
    }

    /// Runs inside `WorkoutSession.init` of the app's session (the controller is created first), so the app's session
    /// then picks up this workout and timer from the store like after an app relaunch.
    private static func startRest(seconds: Int, controller: PersistingRestTimerController) {
        guard let container = try? AppStore.makeContainer() else { return NSLog("[system] no store") }
        let context = ModelContext(container) // not a main context: the controller must not adopt this container
        let session = WorkoutSession(context: context, timer: controller)
        if session.activeWorkout != nil { session.cancel() }
        var d = FetchDescriptor<WorkoutTemplate>(sortBy: [SortDescriptor(\.lastPerformedAt, order: .reverse)])
        d.fetchLimit = 1
        guard let template = try? context.fetch(d).first else { return NSLog("[system] no templates yet (first launch imports them)") }
        let workout = session.start(template: template)
        guard let first = workout.sortedEntries.first?.sortedSets.first else { return NSLog("[system] template has no sets") }
        session.setRest(seconds, for: first)
        session.toggleSetDone(first)
        // Idempotency check: scheduling again for the same end date must leave exactly one pending request.
        RestNotifications.update(for: RestTimerStore().load())
        RestNotifications.update(for: RestTimerStore().load())
        Task {
            try? await Task.sleep(for: .seconds(1))
            let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
                .filter { $0.identifier == RestNotice.identifier }
            NSLog("[system] started \(template.name), rest \(seconds)s, pending rest notifications: \(pending.count), body: \(pending.first?.content.body ?? "-")")
            try? await Task.sleep(for: .seconds(2))
            await runIntent(UserDefaults.standard.string(forKey: "gymlogDebugIntent"))
        }
    }

    private static func runIntent(_ name: String?) async {
        guard let name else { return }
        let store = RestTimerStore()
        if name == "skip" {
            _ = try? await SkipRestIntent().perform()
        } else if name == "done", let context = try? SharedStoreAccess.readContext(),
                  let workout = QuickSet.activeWorkout(in: context), let next = QuickSet.nextUnchecked(in: workout) {
            _ = try? await CompleteSetIntent(setID: next.id).perform()
            _ = try? await CompleteSetIntent(setID: next.id).perform() // replay: must change nothing
        }
        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests().filter { $0.identifier == RestNotice.identifier }
        let context = try? SharedStoreAccess.readContext()
        let progress = context.flatMap { c in QuickSet.activeWorkout(in: c).map { QuickSet.progress(of: $0, in: c) } }
        NSLog("[system] after \(name) intent: timer \(store.load().map { "ends in \(Int($0.remaining()))s, next \($0.nextSetText)" } ?? "none"), pending \(pending.count), sets \(progress?.setsDone ?? -1)/\(progress?.setsTotal ?? -1), activities \(Activity<WorkoutActivityAttributes>.activities.map { $0.content.state.rest == nil ? "not resting" : "resting" })")
    }

    private static func showGalleryWhenSceneActivates(widgetsOnly: Bool) {
        // didBecomeActive (not UIScene.didActivate, which a first launch after install sometimes posts too early).
        sceneObserver = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                guard galleryWindow == nil,
                      let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
                let window = UIWindow(windowScene: scene)
                window.windowLevel = .alert + 1
                window.rootViewController = UIHostingController(rootView: SystemGalleryView(widgetsOnly: widgetsOnly) { galleryWindow?.isHidden = true; galleryWindow = nil })
                window.makeKeyAndVisible()
                galleryWindow = window
            }
        }
    }
}

/// Every widget / Live Activity face, drawn with the same views the extension uses.
private struct SystemGalleryView: View {
    let widgetsOnly: Bool
    let close: () -> Void
    @State private var snapshot = WidgetSnapshot.empty()
    @State private var progress: WorkoutProgress?
    @State private var storeNote = ""

    private var resting: WorkoutActivityState {
        var s = notResting
        let now = Date()
        s.rest = .init(endsAt: now.addingTimeInterval(91), total: 100, pausedRemaining: nil, nextSetText: "90 lb x 8 (set 3 of 4)")
        return s
    }

    private var paused: WorkoutActivityState {
        var s = resting
        s.rest?.pausedRemaining = 64
        return s
    }

    private var notResting: WorkoutActivityState {
        let p = progress ?? WorkoutProgress(workoutID: UUID(), name: "Chest Press Machine", startedAt: Date().addingTimeInterval(-313),
                                            setsDone: 2, setsTotal: 4, nextSetID: UUID(), nextExercise: "Chest Press (Machine)",
                                            nextSetText: "90 lb x 8 (set 3 of 4)", currentExercise: "Chest Press (Machine)")
        return WorkoutActivityState(progress: p, timer: nil)
    }

    /// Truncation check: a long exercise name must not push Skip or the countdown.
    private var longName: WorkoutActivityState {
        var s = resting
        s.exercise = "Single Arm Lat Pulldown With A Very Long Custom Name (Cable)"
        return s
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("System gallery").font(.title2.bold())
                    Spacer()
                    Button("Close", action: close)
                }
                Text(storeNote).font(.caption).foregroundStyle(WidgetColors.textDim)

                if !widgetsOnly {
                section("Live Activity: lock screen")
                lockCard(WorkoutLockScreenView(state: resting))
                lockCard(WorkoutLockScreenView(state: paused))
                lockCard(WorkoutLockScreenView(state: notResting))

                section("Dynamic Island: compact, minimal, expanded")
                HStack(spacing: 12) {
                    HStack {
                        IslandIcon()
                        Spacer(minLength: 90)
                        IslandCompactTrailing(state: resting)
                    }
                    .padding(.horizontal, 14).frame(height: 36).background(.black, in: Capsule())
                    IslandCompactTrailing(state: resting, width: 36).font(.caption2)
                        .frame(width: 44, height: 36).background(.black, in: Circle())
                }
                VStack(spacing: 10) {
                    HStack {
                        Label("GymLog", systemImage: "figure.strengthtraining.traditional").font(.headline).foregroundStyle(WidgetColors.good)
                        Spacer()
                        ActivityButton(state: resting)
                    }
                    IslandExpandedBottom(state: resting)
                }
                .padding(18).background(.black, in: RoundedRectangle(cornerRadius: 40))
                lockCard(WorkoutLockScreenView(state: longName))

                }
                section("Home screen widgets")
                HStack(spacing: 16) {
                    widget(ThisWeekView(snapshot: snapshot), width: 170)
                    widget(MonthCalendarView(snapshot: snapshot), width: 170)
                }
                widget(LastDayView(snapshot: snapshot), width: 364)
                widget(MonthCalendarView(snapshot: snapshot, showsSummary: true), width: 364)

                section("Lock screen widgets")
                HStack(spacing: 16) {
                    LockDaysView(snapshot: snapshot).frame(width: 72, height: 72)
                    LockLastWorkoutView(snapshot: snapshot).frame(width: 170, height: 72)
                }
                .foregroundStyle(.white)
                .padding(12)
                .background(Color(white: 0.25), in: RoundedRectangle(cornerRadius: 16))
            }
            .padding(16)
        }
        .background(Color(white: 0.16).ignoresSafeArea())
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .task { load() }
    }

    private func load() {
        do {
            let container = try GymStore.makeReadOnlyContainer() // what the widget extension opens
            snapshot = WidgetData.load(container: container, weeklyGoal: AppSettings().weeklyGoal)
            let context = ModelContext(container)
            progress = QuickSet.activeWorkout(in: context).map { QuickSet.progress(of: $0, in: context, timer: RestTimerStore().load()) }
            storeNote = "Read-only store: last workout \(snapshot.lastWorkoutName ?? "-"), active workout \(progress?.name ?? "none (sample)")"
        } catch {
            storeNote = "Read-only store failed: \(error.localizedDescription)"
        }
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.headline).foregroundStyle(WidgetColors.textDim).padding(.top, 6)
    }

    private func lockCard(_ view: some View) -> some View {
        view.background(WidgetColors.bg.opacity(0.92), in: RoundedRectangle(cornerRadius: 22))
    }

    private func widget(_ view: some View, width: CGFloat) -> some View {
        view.padding(14).frame(width: width, height: 170)
            .background(WidgetColors.bg, in: RoundedRectangle(cornerRadius: 22))
    }
}
#endif

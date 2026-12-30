import ActivityKit
import Foundation
import GymCore
import SwiftData
import UserNotifications

// Compiled into BOTH the app and the widget extension (project.yml): the Live Activity's data, the lock-screen
// intents and the side effects they share with the app's rest-timer controller.

/// One Live Activity per active workout.
struct WorkoutActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        struct Rest: Codable, Hashable {
            var endsAt: Date
            var total: TimeInterval
            /// Seconds left while paused; nil while running.
            var pausedRemaining: TimeInterval?
            /// "90 lb x 8 (set 3 of 4)", next exercise name, or "Last set done".
            var nextSetText: String

            var startedAt: Date { endsAt.addingTimeInterval(-total) }
        }

        var workoutName: String
        var workoutStartedAt: Date
        var setsDone: Int
        var setsTotal: Int
        /// The set the lock-screen "Done" button completes.
        var nextSetID: UUID?
        var nextExercise: String
        var nextSetText: String
        /// The exercise being done (`WorkoutProgress.currentExercise`), shown on the lock screen and the expanded
        /// island. Optional so a state saved by an older build still decodes (pass 8).
        var exercise: String?
        /// nil when not resting.
        var rest: Rest?
    }

    var workoutID: UUID
}

extension WorkoutActivityAttributes.ContentState {
    init(progress: WorkoutProgress, timer: RestTimerState?, now: Date = Date()) {
        workoutName = progress.name
        workoutStartedAt = progress.startedAt
        setsDone = progress.setsDone
        setsTotal = progress.setsTotal
        nextSetID = progress.nextSetID
        nextExercise = progress.nextExercise
        nextSetText = progress.nextSetText
        exercise = progress.currentExercise.isEmpty ? nil : progress.currentExercise
        if let timer, !timer.isFinished(at: now) {
            rest = Rest(endsAt: timer.endsAt, total: timer.total, pausedRemaining: timer.pausedRemaining,
                        nextSetText: timer.nextSetText)
        }
    }

    /// A running rest goes stale when it ends, so the view falls back to the workout layout without the app. iOS does
    /// that at the earliest 120 s after the last update, so a shorter rest sits at 0:00 until then (`LiveActivityCard`).
    var staleDate: Date? {
        guard let rest, rest.pausedRemaining == nil else { return nil }
        return rest.endsAt
    }
}

extension Notification.Name {
    /// Posted in the app process after a lock-screen intent changed the rest timer or the workout behind the app's back.
    static let gymlogExternalChange = Notification.Name("gymlogExternalChange")
}

/// Which SwiftData container lock-screen intents use. The app's controller registers the app's own container (so
/// writes land in the same context `WorkoutSession` reads); otherwise a private one is opened.
@MainActor
enum SharedStoreAccess {
    static var appContainer: ModelContainer?
    /// A restored backup is replacing the store: lock-screen and notification buttons do nothing until it is reopened.
    static var isReplacing = false
    private static var own: ModelContainer?

    static func container() throws -> ModelContainer {
        if isReplacing { throw CocoaError(.fileLocking) }
        if let appContainer { return appContainer }
        if let own { return own }
        let c = try GymStore.makeContainer()
        own = c
        return c
    }

    /// Writes go through the app's main context when registered, so the open workout screen sees them at once.
    static func writeContext() throws -> ModelContext {
        let container = try container()
        return container === appContainer ? container.mainContext : ModelContext(container)
    }

    /// Reads use a fresh context (always the saved state, no stale objects).
    static func readContext() throws -> ModelContext { ModelContext(try container()) }
}

/// The "Rest complete" local notification.
enum RestNotifications {
    /// UNUserNotificationCenter calls are synchronous XPC: on the main thread during launch (WorkoutSession.init) they
    /// deadlocked the app in the simulator. A serial queue keeps them off the main thread and in order.
    private static let queue = DispatchQueue(label: "gymlog.rest-notifications")

    /// The buttons on the notification (`RestNotice.categories`); once per launch.
    static func registerActions() {
        queue.async { UNUserNotificationCenter.current().setNotificationCategories(RestNotice.categories) }
    }

    /// Schedules (same identifier, so it replaces) the notification for `timer` (`RestNotice.apply`). Safe to repeat.
    static func update(for timer: RestTimerState?, progress: WorkoutProgress?) {
        queue.async { RestNotice.apply(timer, progress: progress, to: UNUserNotificationCenter.current()) }
    }

    /// The rest ended before its time (Skip, Done, cancelled).
    static func cancel() {
        queue.async { RestNotice.cancel(in: UNUserNotificationCenter.current()) }
    }

    /// Asks once (workout start or first rest timer); later calls are no-ops. iOS drops what was scheduled before the
    /// answer, so a rest already running is scheduled again after it.
    static func requestPermissionIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }
        var options: UNAuthorizationOptions = [.alert, .sound]
        #if DEBUG
        // Simulator checks driven by simctl cannot tap the system prompt: quiet (provisional) permission instead.
        if UserDefaults.standard.bool(forKey: "gymlogProvisionalNotifications") { options.insert(.provisional) }
        #endif
        guard (try? await center.requestAuthorization(options: options)) == true else { return }
        await LiveActivitySync.refresh()
    }
}

/// Starts, updates and ends the workout Live Activity to match the store, and with it the "Rest complete" notification
/// (both name the next set, so both follow every save).
@MainActor
enum LiveActivitySync {
    /// From what is stored now.
    static func refresh() async {
        guard let context = try? SharedStoreAccess.readContext() else { return }
        await sync(context: context, timer: RestTimerStore().load())
    }

    static func sync(context: ModelContext, timer: RestTimerState?, now: Date = Date()) async {
        let progress = QuickSet.activeWorkout(in: context).map { QuickSet.progress(of: $0, in: context, timer: timer, now: now) }
        await sync(progress: progress, timer: timer, now: now)
    }

    static func sync(progress: WorkoutProgress?, timer: RestTimerState?, now: Date = Date()) async {
        RestNotifications.update(for: timer, progress: progress)
        let activities = Activity<WorkoutActivityAttributes>.activities
        guard let progress else {
            for a in activities { await a.end(nil, dismissalPolicy: .immediate) }
            return
        }
        let state = WorkoutActivityAttributes.ContentState(progress: progress, timer: timer, now: now)
        let content = ActivityContent(state: state, staleDate: state.staleDate)
        let current = activities.first { $0.attributes.workoutID == progress.workoutID }
        if current == nil, ActivityAuthorizationInfo().areActivitiesEnabled {
            // Only succeeds while the app is in the foreground (workouts are started there).
            _ = try? Activity.request(attributes: WorkoutActivityAttributes(workoutID: progress.workoutID), content: content)
        }
        for a in activities where a.attributes.workoutID != progress.workoutID {
            await a.end(nil, dismissalPolicy: .immediate)
        }
        if let current, current.content.state != state || current.content.staleDate != content.staleDate {
            await current.update(content)
        }
    }
}

/// What the lock-screen buttons do. Runs in the app process (LiveActivityIntent), app in the background or not.
@MainActor
enum LockScreenActions {
    static func skipRest(now: Date = Date()) async {
        guard !SharedStoreAccess.isReplacing else { return }
        let store = RestTimerStore()
        let old = store.load()
        var used: ModelContext?
        do {
            let context = try SharedStoreAccess.writeContext()
            used = context
            QuickSet.recordRestTaken(old, in: context, now: now)
            try context.save()
        } catch {
            saveFailed(error, setID: nil, in: used)
        }
        store.save(nil)
        RestNotifications.cancel()
        await finish(timer: nil, now: now)
    }

    static func completeSet(id: UUID, now: Date = Date()) async {
        guard !SharedStoreAccess.isReplacing else { return }
        let store = RestTimerStore()
        let timer: RestTimerState?
        var used: ModelContext?
        do {
            let context = try SharedStoreAccess.writeContext()
            used = context
            guard case .completed(let next) = try QuickSet.completeFromLockScreen(setID: id, in: context, currentTimer: store.load(), now: now)
            else { return } // already done / not found: replays are harmless
            timer = next
        } catch {
            return saveFailed(error, setID: id, in: used)
        }
        store.save(timer)
        if timer == nil { RestNotifications.cancel() }
        await finish(timer: timer, now: now)
    }

    /// A button on the "Rest complete" notification, on the phone or on the watch it is mirrored to.
    static func respond(to action: String, userInfo: [AnyHashable: Any], now: Date = Date()) async {
        guard !SharedStoreAccess.isReplacing else { return }
        let store = RestTimerStore()
        var used: ModelContext?
        do {
            let context = try SharedStoreAccess.writeContext()
            used = context
            guard try RestNotice.perform(action, userInfo: userInfo, in: context, store: store, now: now) else { return }
        } catch {
            return saveFailed(error, setID: RestNotice.nextSetID(in: userInfo), in: used)
        }
        await finish(timer: store.load(), now: now)
    }

    /// The change stays in memory (the app's context) and the app tries again (`SaveFailures`); the note in the App Group
    /// is for when iOS ends the process first, or this ran outside the app.
    private static func saveFailed(_ error: Error, setID: UUID?, in context: ModelContext?) {
        LockScreenFailureStore().record(setID: setID)
        SaveReport.report(error, in: context)
    }

    private static func finish(timer: RestTimerState?, now: Date) async {
        if let context = try? SharedStoreAccess.readContext() {
            await LiveActivitySync.sync(context: context, timer: timer, now: now)
        }
        NotificationCenter.default.post(name: .gymlogExternalChange, object: nil)
    }
}

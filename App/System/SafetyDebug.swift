#if DEBUG
import GymCore
import SwiftData
import UIKit

/// DEBUG launch arguments for the data-safety UI tests (`SafetyFixTests`), only with `-gymlogTestStore`:
/// - `-gymlogAgeWorkout 259200`: the open workout and everything in it happened that many seconds earlier.
/// - `-gymlogControl <folder>`: the test steers the running app with files in that folder (the simulator reads the Mac's):
///   `fail-saves` (while it exists the system refuses every file write, so saves really fail), `fail-backups` (while it
///   exists no backup can be written), `done` (runs the lock-screen Done for the next set, once), `retire` (reopens the
///   store as after a restore and writes to `retire-result` whether the old session stayed silent).
@MainActor
enum SafetyDebug {
    nonisolated private static let folder = TestStore.isActive ? UserDefaults.standard.string(forKey: "gymlogControl").map { URL(fileURLWithPath: $0) } : nil
    private static var started = false

    nonisolated private static func exists(_ folder: URL, _ name: String) -> Bool {
        FileManager.default.fileExists(atPath: folder.appending(path: name).path)
    }

    nonisolated static func failBackupIfAsked() throws {
        if let folder, exists(folder, "fail-backups") { throw CocoaError(.fileWriteOutOfSpace) }
    }

    static func ageWorkoutIfAsked(_ workout: Workout?, in context: ModelContext) {
        let seconds = UserDefaults.standard.double(forKey: "gymlogAgeWorkout")
        guard TestStore.isActive, seconds > 0, !started, let workout else { return }
        let age = { (d: Date) in d.addingTimeInterval(-seconds) }
        workout.startedAt = age(workout.startedAt)
        workout.resumedAt = workout.resumedAt.map(age)
        for set in workout.entries.flatMap(\.sets) { set.completedAt = set.completedAt.map(age) }
        LastEditStore().load(for: workout.id).map { LastEditStore().save(age($0), for: workout.id) }
        try? context.save()
    }

    static func start() {
        defer { started = true }
        guard let folder, !started else { return }
        Task {
            while true {
                refuseWrites(exists(folder, "fail-saves"))
                if take("done", in: folder) { await lockScreenDone() }
                if take("retire", in: folder) { await probeRetire(folder) }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private static func take(_ name: String, in folder: URL) -> Bool {
        exists(folder, name) && (try? FileManager.default.removeItem(at: folder.appending(path: name))) != nil
    }

    /// Like a full disk: reads go on, writes fail with a real I/O error.
    private static func refuseWrites(_ on: Bool) {
        signal(SIGXFSZ, SIG_IGN)
        var limit = rlimit()
        getrlimit(RLIMIT_FSIZE, &limit)
        limit.rlim_cur = on ? 0 : limit.rlim_max
        setrlimit(RLIMIT_FSIZE, &limit)
    }

    private static func lockScreenDone() async {
        guard let context = SharedStoreAccess.appContainer?.mainContext, let workout = QuickSet.activeWorkout(in: context),
              let next = QuickSet.nextUnchecked(in: workout) else { return NSLog("[safety] nothing to tick") }
        _ = try? await CompleteSetIntent(setID: next.id).perform()
    }

    /// Waits for a rest to start (`-gymlogScreen restToast`: 4 s). The old session must not end it, show its toast or follow the store.
    private static func probeRetire(_ folder: URL) async {
        guard case let .ready(_, old) = AppBoot.shared.state else { return }
        for _ in 0..<100 where old.restTimer == nil { try? await Task.sleep(for: .milliseconds(100)) }
        AppBoot.shared.reopen()
        guard case let .ready(_, new) = AppBoot.shared.state, new !== old else { return }
        let timer = old.restTimer
        var oldToast = false, newToast = false
        for _ in 0..<150 where !newToast {
            oldToast = oldToast || old.toast != nil
            newToast = new.toast != nil
            try? await Task.sleep(for: .milliseconds(100))
        }
        NotificationCenter.default.post(name: .gymlogExternalChange, object: nil)
        let text = "newEnded=\(newToast && new.restTimer == nil) oldSilent=\(!oldToast && old.restTimer == timer)"
        try? text.write(to: folder.appending(path: "retire-result"), atomically: true, encoding: .utf8)
    }
}
#endif

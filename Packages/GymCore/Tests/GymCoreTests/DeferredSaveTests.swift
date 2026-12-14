import Foundation
import Testing
@testable import GymCore

@Suite struct DeferredSaveTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)

    /// Ticking several sets less than 0.35 s apart must not postpone the save: one fixed deadline.
    @Test func deadlineIsFixedAndNeverPushedBack() {
        var s = DeferredSave()
        let first = s.requestSave(now: t0)
        #expect(first == t0.addingTimeInterval(DeferredSave.maxDelay))
        for i in 1...10 {
            let again = s.requestSave(now: t0.addingTimeInterval(Double(i) * 0.1))
            #expect(again == nil, "call \(i) re-armed the save")
        }
        #expect(s.deadline == first)
        _ = s.didSave()
        #expect(!s.isPending)
        // After a save the next change arms a new one.
        let next = s.requestSave(now: t0.addingTimeInterval(2))
        #expect(next == t0.addingTimeInterval(2 + DeferredSave.maxDelay))
    }

    /// A rest that starts while the tick is unsaved is held until that save (never persisted ahead of the tick), and
    /// any save, e.g. the one run when the app leaves the foreground, releases it at once.
    @Test func timerChangeIsHeldUntilTheSaveAndFlushedByAnySave() {
        var s = DeferredSave()
        let idle = s.timerChanged()
        #expect(idle, "nothing pending: report at once")
        _ = s.requestSave(now: t0)
        let whilePending = s.timerChanged()
        #expect(!whilePending, "a save is pending: the timer must wait for it")
        #expect(s.timerHeld)
        let released = s.didSave()
        #expect(released, "the save (deadline or leaving the foreground) releases the held timer")
        #expect(!s.timerHeld)
        let again = s.didSave()
        #expect(!again, "released once only")
    }

    /// Leaving the foreground while a tick's save (and its held rest timer / Live Activity update) is pending must
    /// save at once, even when the context reports no unsaved model changes.
    @Test func leavingTheForegroundFlushesAPendingUpdate() {
        var s = DeferredSave()
        #expect(!s.mustSaveOnLeavingForeground(hasChanges: false))
        #expect(s.mustSaveOnLeavingForeground(hasChanges: true))
        _ = s.requestSave(now: t0)
        _ = s.timerChanged()
        #expect(s.mustSaveOnLeavingForeground(hasChanges: false), "held timer would never reach the lock screen")
    }

    @Test func restoredRestOfAnUncheckedSetIsDropped() {
        let rest = RestTimerState.start(seconds: 90, now: t0, setID: UUID(), exerciseName: "Bench", nextSetText: "")
        #expect(!RestRestore.keep(rest, ownerCompleted: false))
        #expect(RestRestore.keep(rest, ownerCompleted: true))
        let free = RestTimerState.start(seconds: 90, now: t0, setID: nil, exerciseName: "", nextSetText: "")
        #expect(RestRestore.keep(free, ownerCompleted: nil))
    }
}

import Foundation

public enum HistoryEdit {
    /// Applies start/end times from History's editor. Changed times replace what was recorded, pauses included
    /// (1:00-2:30 is 90 min even over a 2 h pause); unchanged times leave the recorded pauses alone.
    public static func applyTimes(to workout: Workout, start: Date, end: Date) {
        guard start != workout.startedAt || end != workout.endedAt else { return }
        workout.resetPausedTime(forEditedStart: start, end: end)
    }
}

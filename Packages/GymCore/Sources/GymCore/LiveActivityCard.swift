import Foundation

/// What the workout Live Activity shows, kept free of ActivityKit so it can be tested.
///
/// iOS redraws a card when its content is updated or when it goes stale, and it marks a card stale no sooner than
/// 120 s after the last update, whatever `staleDate` says (seen in liveactivitiesd's log: a 50 s rest was marked at
/// 120 s). So after a short rest with the app suspended, the resting card stays up at 0:00 for a while: it has to
/// offer the next set itself.
public enum LiveActivityCard {
    /// Whether the rest is still drawn: paused, or running with its end ahead.
    public static func showsRest(endsAt: Date, isPaused: Bool, isStale: Bool, now: Date = Date()) -> Bool {
        isPaused || (!isStale && now < endsAt)
    }

    /// The line above the next set: names the exercise only when it is not the one the card is titled with.
    public static func nextCaption(shownExercise: String?, nextExercise: String) -> String {
        nextExercise.isEmpty || nextExercise == shownExercise ? "Next set" : "Next: \(nextExercise)"
    }

    /// The workout's name, or nil when it only repeats the exercise ("Hip Adduction" / "Hip Adductor (Machine)"):
    /// every word is in the exercise's name or shares its first 5 letters with a word there.
    public static func distinctWorkoutName(_ workout: String, exercise: String?) -> String? {
        func words(_ s: String) -> [String] {
            s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        let own = words(workout), known = words(exercise ?? "")
        let repeats = own.allSatisfy { w in
            known.contains { $0 == w || (w.count >= 5 && $0.count >= 5 && $0.prefix(5) == w.prefix(5)) }
        }
        return repeats ? nil : workout
    }
}

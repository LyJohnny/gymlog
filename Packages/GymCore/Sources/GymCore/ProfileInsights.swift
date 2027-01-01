import Foundation

/// "3 of 3 this week · 9 of the last 12 weeks on goal".
public struct GoalConsistency: Equatable, Sendable {
    public let thisWeek: Int
    public let goal: Int
    /// Full weeks before this one with at least `goal` gym days, out of `weeks`.
    public let weeksOnGoal: Int
    /// Full weeks looked at: at most 12, fewer when the first workout is more recent.
    public let weeks: Int

    public var text: String {
        let week = "\(thisWeek) of \(goal) this week"
        switch weeks {
        case 0: return week
        case 1: return week + (weeksOnGoal == 1 ? " · last week on goal" : " · last week under goal")
        default: return week + " · \(weeksOnGoal) of the last \(weeks) weeks on goal"
        }
    }
}

/// Which way a lift is going, told in real sets: "85 x 10 -> 100 x 8 since Oct 2".
public struct LiftTrend: Identifiable, Equatable, Sendable {
    public enum Direction: String, Equatable, Sendable { case up, flat, slipping }
    public let name: String
    /// Best set of the first and of the last fifth of its sessions (at least one each).
    public let from: LiftSet
    public let to: LiftSet
    /// Day of its first session in the range.
    public let since: Date
    public let sessions: Int
    public let direction: Direction
    /// Sessions in a row, newest back, with the same top set (heaviest weight, then most reps), when 4 or more.
    public let stuck: Int?
    public var id: String { name }
}

public enum ProfileInsights {
    /// `weeks`: `Stats.perWeek`, oldest first, the current week last. Only full weeks from the first workout's week on
    /// count, so a new user is not told "0 of the last 12".
    public static func consistency(_ weeks: [Stats.WeekCount], firstWorkout: Date?, goal: Int,
                                   calendar: Calendar = Stats.calendar) -> GoalConsistency {
        let firstWeek = firstWorkout.flatMap { calendar.dateInterval(of: .weekOfYear, for: $0)?.start } ?? .distantFuture
        let full = weeks.dropLast().filter { $0.weekStart >= firstWeek }
        return GoalConsistency(thisWeek: weeks.last?.gymDays ?? 0, goal: goal,
                               weeksOnGoal: full.filter { $0.gymDays >= goal }.count, weeks: full.count)
    }

    /// The `limit` lifts with the most sessions since `start` (3 or more), each compared first fifth vs last fifth by
    /// estimated strength (Epley, so high-rep sets count too): within 2% is flat. A session is a gym day. Assisted lifts
    /// (the weight is help) and sets without weight are left out.
    public static func liftTrends(_ workouts: [Workout], since start: Date, now: Date = Date(), limit: Int = 5,
                                  calendar: Calendar = Stats.calendar) -> [LiftTrend] {
        func strength(_ s: LiftSet) -> Double { s.weight * (1 + Double(s.reps) / 30) }
        func strongest(_ sets: [LiftSet]) -> LiftSet? { sets.max { strength($0) < strength($1) } }
        func top(_ sets: [LiftSet]) -> LiftSet? { sets.max { ($0.weight, $0.reps) < ($1.weight, $1.reps) } }
        var byLift: [String: [Date: [LiftSet]]] = [:]
        for w in workouts where w.endedAt != nil && w.startedAt >= start && w.startedAt <= now {
            let day = calendar.startOfDay(for: w.startedAt)
            for entry in w.entries {
                guard let exercise = entry.exercise, exercise.category != .assistedBodyweight else { continue }
                for set in entry.sets where Stats.counts(set) {
                    guard let weight = set.weight, weight > 0, let reps = set.reps else { continue }
                    byLift[exercise.name, default: [:]][day, default: []].append(LiftSet(weight: weight, reps: reps))
                }
            }
        }
        return byLift.compactMap { name, days -> LiftTrend? in
            let sessions = days.sorted { $0.key < $1.key }
            guard sessions.count >= 3 else { return nil }
            let fifth = max(1, sessions.count / 5)
            guard let from = strongest(sessions.prefix(fifth).flatMap(\.value)),
                  let to = strongest(sessions.suffix(fifth).flatMap(\.value)) else { return nil }
            let ratio = strength(to) / strength(from)
            let direction: LiftTrend.Direction = ratio > 1.02 ? .up : ratio < 0.98 ? .slipping : .flat
            let tops = sessions.map { top($0.value) }
            let repeats = tops.reversed().prefix { $0 == tops.last! }.count
            let stuck = repeats >= 4 ? repeats : nil
            // Stuck shows the set that repeated ("100 x 8 each time"), not a lighter set that scores higher.
            return LiftTrend(name: name, from: from, to: stuck == nil ? to : (tops.last ?? nil) ?? to, since: sessions[0].key,
                             sessions: sessions.count, direction: direction, stuck: stuck)
        }
        .sorted { $0.sessions != $1.sessions ? $0.sessions > $1.sessions : $0.name < $1.name }
        .prefix(limit)
        .map { $0 }
    }

    /// Main body parts this user trains (a counted set in the `usualDays` before the window) with no counted set in the
    /// last `days` days (today included), in `ProfileStats.mainBodyParts` order. A part never in their routine (his:
    /// core) is not listed, or the line would show every day. Empty until the first workout is at least `days` days
    /// old, so a new user is not nagged.
    public static func notTrained(_ workouts: [Workout], firstWorkout: Date?, days: Int = 10, usualDays: Int = 84,
                                  now: Date = Date(), calendar: Calendar = Stats.calendar) -> [BodyPart] {
        guard let windowStart = calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: now)),
              let usualStart = calendar.date(byAdding: .day, value: -usualDays, to: windowStart),
              let firstWorkout, firstWorkout < windowStart else { return [] }
        var trained = Set<BodyPart>(), usual = Set<BodyPart>()
        for w in workouts where w.endedAt != nil && w.startedAt >= usualStart {
            for entry in w.entries where entry.sets.contains(where: Stats.counts) {
                let part = entry.exercise?.bodyPart ?? .other
                if w.startedAt >= windowStart { trained.insert(part) } else { usual.insert(part) }
            }
        }
        return ProfileStats.mainBodyParts.filter { usual.contains($0) && !trained.contains($0) }
    }

    /// "Not trained in 10+ days: chest, back", "Nothing trained in 10+ days" for all of them; nil when there is nothing
    /// to say.
    public static func notTrainedText(_ parts: [BodyPart], days: Int = 10) -> String? {
        if parts.isEmpty { return nil }
        if parts == ProfileStats.mainBodyParts { return "Nothing trained in \(days)+ days" }
        return "Not trained in \(days)+ days: " + parts.map { $0.displayName.lowercased() }.joined(separator: ", ")
    }
}

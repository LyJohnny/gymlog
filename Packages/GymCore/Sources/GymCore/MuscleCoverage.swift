import Foundation

/// The diagram regions an exercise works.
public struct ExerciseMuscles: Equatable, Sendable {
    public var primary: Set<MuscleRegion>
    public var secondary: Set<MuscleRegion>
    public init(primary: Set<MuscleRegion>, secondary: Set<MuscleRegion>) {
        self.primary = primary
        self.secondary = secondary
    }
}

extension MuscleRegion {
    public var displayName: String {
        switch self {
        case .deltoids: "Shoulders"
        case .forearm: "Forearms"
        case .trapezius: "Traps"
        case .rhomboids: "Middle back"
        case .gluteal: "Glutes"
        case .quadriceps: "Quads"
        case .hamstring: "Hamstrings"
        case .upperBack: "Lats"
        case .lowerBack: "Lower back"
        default: rawValue.capitalized
        }
    }

    /// Every region top to bottom, front then back (checklists sort by this).
    public static let bodyOrder: [MuscleRegion] = [.neck, .chest, .deltoids, .biceps, .triceps, .forearm, .abs, .obliques,
                                                   .trapezius, .upperBack, .rhomboids, .lowerBack, .gluteal, .quadriceps,
                                                   .adductors, .hamstring, .calves]

    /// The groups "not hit yet" names (neck, obliques, middle back and adductors are left out: rarely a goal of their own).
    public static let mainGroups: [MuscleRegion] = [.chest, .deltoids, .biceps, .triceps, .forearm, .abs, .trapezius,
                                                    .upperBack, .lowerBack, .gluteal, .quadriceps, .hamstring, .calves]
}

/// What the body diagrams colour: this week's trained muscles (Profile) and today's workout (active workout strip).
public enum MuscleCoverage {
    /// A secondary muscle gets this share of a set.
    public static let secondaryWeight = 0.5

    /// Library muscles for a built-in exercise; custom ones (no library entry) fall back to their body part.
    public static func muscles(for exercise: Exercise, media: ExerciseMedia?) -> ExerciseMuscles {
        if let entry = media?.entry(for: exercise), !entry.primaryMuscles.isEmpty {
            let h = MuscleRegions.highlight(primary: entry.primaryMuscles, secondary: entry.secondaryMuscles)
            return ExerciseMuscles(primary: h.primary, secondary: h.secondary)
        }
        let primary: Set<MuscleRegion> = switch exercise.bodyPart {
        case .chest: [.chest]
        case .back: [.upperBack]
        case .shoulders: [.deltoids]
        case .arms: [.biceps, .triceps]
        case .legs: [.quadriceps, .hamstring, .gluteal]
        case .core: [.abs]
        case .fullBody, .cardio, .other: []
        }
        return ExerciseMuscles(primary: primary, secondary: [])
    }

    /// Working sets (completed, not warm-up) per region in finished workouts of the week containing `now` (the same
    /// week as Profile's "This week"): a set counts 1 for each primary muscle and `secondaryWeight` for each secondary.
    public static func weekScores(_ workouts: [Workout], muscles: (Exercise) -> ExerciseMuscles?, now: Date = Date(),
                                  calendar: Calendar = Stats.calendar) -> [MuscleRegion: Double] {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: now) else { return [:] }
        var scores: [MuscleRegion: Double] = [:]
        for w in workouts where w.endedAt != nil && week.contains(w.startedAt) {
            addScores(of: w, into: &scores, muscles: muscles)
        }
        return scores
    }

    /// Colour tier: 0 = untouched, 1 = under 5 sets, 2 = 5 to under 10, 3 = 10 or more.
    public static func tier(_ score: Double) -> Int {
        switch score {
        case ...0: 0
        case ..<5: 1
        case ..<10: 2
        default: 3
        }
    }

    /// Main groups with nothing this week, in body order.
    public static func notHit(_ scores: [MuscleRegion: Double]) -> [MuscleRegion] {
        MuscleRegion.mainGroups.filter { (scores[$0] ?? 0) <= 0 }
    }

    /// Today's workout: primary muscles of exercises with at least one ticked set are done; primary muscles of the
    /// other exercises are still to do (unless another exercise already did them).
    public struct WorkoutStatus: Equatable, Sendable {
        public var done: Set<MuscleRegion> = []
        public var toDo: Set<MuscleRegion> = []
        public var total: Int { done.count + toDo.count }
        public init(done: Set<MuscleRegion> = [], toDo: Set<MuscleRegion> = []) {
            self.done = done
            self.toDo = toDo
        }
    }

    public static func workoutStatus(_ workout: Workout, muscles: (Exercise) -> ExerciseMuscles?) -> WorkoutStatus {
        var done = Set<MuscleRegion>(), all = Set<MuscleRegion>()
        for entry in workout.entries {
            guard let exercise = entry.exercise, let m = muscles(exercise) else { continue }
            all.formUnion(m.primary)
            if entry.sets.contains(where: \.isCompleted) { done.formUnion(m.primary) }
        }
        return WorkoutStatus(done: done, toDo: all.subtracting(done))
    }
}

extension MuscleCoverage {
    /// A ticked set that is not a warm-up (reps not required, so timed sets count too).
    static func isWorking(_ set: SetEntry) -> Bool { set.isCompleted && set.type != .warmup }

    /// Adds one workout's working sets to `scores` (primary 1 per set, secondary `secondaryWeight`), as `weekScores`.
    static func addScores(of workout: Workout, into scores: inout [MuscleRegion: Double],
                          muscles: (Exercise) -> ExerciseMuscles?) {
        for entry in workout.entries {
            guard let exercise = entry.exercise, let m = muscles(exercise) else { continue }
            let n = Double(entry.sets.filter(Stats.counts).count)
            guard n > 0 else { continue }
            for r in m.primary { scores[r, default: 0] += n }
            for r in m.secondary.subtracting(m.primary) { scores[r, default: 0] += n * secondaryWeight }
        }
    }

    /// The whole day around the active workout (his workouts are one exercise each, several a day).
    /// `earlier`: primary muscles of other FINISHED workouts started the same local day with a working set, and not
    /// ticked in this one; `doneNow`: primary muscles of this workout's exercises with a working set ticked;
    /// `toDo`: this workout's other primary muscles not already trained today. Warm-ups never count.
    public struct DayStatus: Equatable, Sendable {
        public var earlier: Set<MuscleRegion> = []
        public var doneNow: Set<MuscleRegion> = []
        public var toDo: Set<MuscleRegion> = []
        public var done: Set<MuscleRegion> { earlier.union(doneNow) }
        public init(earlier: Set<MuscleRegion> = [], doneNow: Set<MuscleRegion> = [], toDo: Set<MuscleRegion> = []) {
            self.earlier = earlier
            self.doneNow = doneNow
            self.toDo = toDo
        }
    }

    /// The day is the calendar day (in `calendar`'s time zone) the current workout started on, as History groups it.
    public static func dayStatus(current: Workout, others: [Workout], muscles: (Exercise) -> ExerciseMuscles?,
                                 calendar: Calendar = Stats.calendar) -> DayStatus {
        var doneNow = Set<MuscleRegion>(), planned = Set<MuscleRegion>()
        for entry in current.entries {
            guard let exercise = entry.exercise, let m = muscles(exercise) else { continue }
            planned.formUnion(m.primary)
            if entry.sets.contains(where: isWorking) { doneNow.formUnion(m.primary) }
        }
        let earlierWorkouts = others.filter {
            $0 !== current && $0.endedAt != nil && calendar.isDate($0.startedAt, inSameDayAs: current.startedAt)
        }
        let earlier = worked(earlierWorkouts, muscles: muscles).primary.subtracting(doneNow)
        return DayStatus(earlier: earlier, doneNow: doneNow, toDo: planned.subtracting(doneNow).subtracting(earlier))
    }

    /// What these workouts worked: primary muscles of exercises with a working set, and their secondary muscles that
    /// were not also primary. Used for History day headers, day screens and workout detail.
    public static func worked(_ workouts: [Workout], muscles: (Exercise) -> ExerciseMuscles?) -> ExerciseMuscles {
        var primary = Set<MuscleRegion>(), secondary = Set<MuscleRegion>()
        for w in workouts {
            for entry in w.entries where entry.sets.contains(where: isWorking) {
                guard let exercise = entry.exercise, let m = muscles(exercise) else { continue }
                primary.formUnion(m.primary)
                secondary.formUnion(m.secondary)
            }
        }
        return ExerciseMuscles(primary: primary, secondary: secondary.subtracting(primary))
    }
}

/// Height is stored in inches and shown in feet and inches.
public enum BodyHeight {
    public static func inches(feet: Int, inches: Int) -> Double { Double(feet * 12 + inches) }

    /// Rounded to the nearest inch.
    public static func parts(_ inches: Double) -> (feet: Int, inches: Int) {
        let total = Int(inches.rounded())
        return (total / 12, total % 12)
    }

    /// 70 -> "5′ 10″".
    public static func text(_ inches: Double) -> String {
        let p = parts(inches)
        return "\(p.feet)′ \(p.inches)″"
    }
}

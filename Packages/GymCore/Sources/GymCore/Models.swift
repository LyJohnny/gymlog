import Foundation
import SwiftData

@Model
public final class Exercise {
    public var id: UUID = UUID()
    @Attribute(.unique) public var name: String = ""
    public var categoryRaw: String = ExerciseCategory.machine.rawValue
    public var bodyPartRaw: String = BodyPart.other.rawValue
    public var notes: String = ""
    public var isCustom: Bool = false
    public var weightIncrement: Double?
    public var defaultRestSeconds: Int?
    /// File name of the user's own photo in the App Group "ExercisePhotos" folder (optional: lightweight migration).
    public var photoFileName: String?
    /// Machine settings that stay with the exercise ("Seat 4, pin 7"), shown under its name in a workout.
    public var pinnedNote: String?
    /// Original built-in name ("Lat Pulldown (Cable)") for library exercises; nil for custom ones. Set when seeded or
    /// imported, backfilled by `ExerciseLibrary.seed`, never changed by a rename. Pictures and how-tos are looked up by it.
    public var libraryKey: String?

    @Relationship(deleteRule: .nullify, inverse: \WorkoutExercise.exercise)
    public var workoutEntries: [WorkoutExercise] = []
    @Relationship(deleteRule: .nullify, inverse: \TemplateExercise.exercise)
    public var templateEntries: [TemplateExercise] = []

    public init(name: String, category: ExerciseCategory, bodyPart: BodyPart, notes: String = "",
                isCustom: Bool = false, weightIncrement: Double? = nil, defaultRestSeconds: Int? = nil) {
        self.name = name
        self.categoryRaw = category.rawValue
        self.bodyPartRaw = bodyPart.rawValue
        self.notes = notes
        self.isCustom = isCustom
        self.weightIncrement = weightIncrement
        self.defaultRestSeconds = defaultRestSeconds
    }

    public var category: ExerciseCategory {
        get { ExerciseCategory(rawValue: categoryRaw) ?? .machine }
        set { categoryRaw = newValue.rawValue }
    }

    public var bodyPart: BodyPart {
        get { BodyPart(rawValue: bodyPartRaw) ?? .other }
        set { bodyPartRaw = newValue.rawValue }
    }

    /// Keypad -/+ step: explicit value, else 2.5 lb for dumbbells, 5 lb otherwise.
    public var effectiveWeightIncrement: Double {
        weightIncrement ?? (category == .dumbbell ? 2.5 : 5)
    }
}

@Model
public final class WorkoutTemplate {
    public var id: UUID = UUID()
    public var name: String = ""
    public var folderName: String?
    public var notes: String = ""
    public var sortOrder: Int = 0
    public var createdAt: Date = Date()
    public var lastPerformedAt: Date?

    @Relationship(deleteRule: .cascade, inverse: \TemplateExercise.template)
    public var exercises: [TemplateExercise] = []

    public init(name: String, folderName: String? = nil, notes: String = "", sortOrder: Int = 0,
                createdAt: Date = Date(), lastPerformedAt: Date? = nil) {
        self.name = name
        self.folderName = folderName
        self.notes = notes
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.lastPerformedAt = lastPerformedAt
    }

    public var sortedExercises: [TemplateExercise] { exercises.sorted { $0.order < $1.order } }
}

@Model
public final class TemplateExercise {
    /// Stable identity that workouts started from this template point back to (`WorkoutExercise.templateExerciseID`).
    /// Optional so existing stores migrate lightweight; set in `init`, backfilled by `TemplateMerge.ensureIDs`.
    public var uid: UUID?
    public var order: Int = 0
    public var exercise: Exercise?
    public var template: WorkoutTemplate?
    public var notes: String = ""

    @Relationship(deleteRule: .cascade, inverse: \TemplateSet.templateExercise)
    public var sets: [TemplateSet] = []

    public init(order: Int, exercise: Exercise?, notes: String = "") {
        self.uid = UUID()
        self.order = order
        self.exercise = exercise
        self.notes = notes
    }

    public var sortedSets: [TemplateSet] { sets.sorted { $0.order < $1.order } }
}

@Model
public final class TemplateSet {
    /// Stable identity that workout sets started from it point back to (`SetEntry.templateSetID`). See `TemplateExercise.uid`.
    public var uid: UUID?
    public var order: Int = 0
    public var typeRaw: String = SetType.normal.rawValue
    public var weight: Double?
    public var reps: Int?
    public var seconds: Double?
    public var restSeconds: Int = 0
    public var templateExercise: TemplateExercise?

    public init(order: Int, type: SetType = .normal, weight: Double? = nil, reps: Int? = nil,
                seconds: Double? = nil, restSeconds: Int = 0) {
        self.uid = UUID()
        self.order = order
        self.typeRaw = type.rawValue
        self.weight = weight
        self.reps = reps
        self.seconds = seconds
        self.restSeconds = restSeconds
    }

    public var type: SetType {
        get { SetType(rawValue: typeRaw) ?? .normal }
        set { typeRaw = newValue.rawValue }
    }
}

@Model
public final class Workout {
    public var id: UUID = UUID()
    public var name: String = ""
    public var startedAt: Date = Date()
    /// nil = unfinished: the active workout, or a paused one (`pausedAt != nil`).
    public var endedAt: Date?
    public var notes: String = ""
    public var templateID: UUID?
    /// When it was paused; nil while active or finished. A paused workout is unfinished but not the active one.
    public var pausedAt: Date?
    /// Seconds spent paused in earlier pause/resume rounds (not counting a pause still running). Excluded from duration.
    public var pausedSeconds: Double?

    @Relationship(deleteRule: .cascade, inverse: \WorkoutExercise.workout)
    public var entries: [WorkoutExercise] = []

    public init(name: String, startedAt: Date = Date(), endedAt: Date? = nil, notes: String = "", templateID: UUID? = nil) {
        self.name = name
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.notes = notes
        self.templateID = templateID
    }

    public var sortedEntries: [WorkoutExercise] { entries.sorted { $0.order < $1.order } }
    /// Unfinished and not paused.
    public var isActive: Bool { endedAt == nil && pausedAt == nil }
    /// Unfinished and paused.
    public var isPaused: Bool { endedAt == nil && pausedAt != nil }
    /// Seconds from start to end (to the pause while paused, to `now` while active), minus the time spent paused.
    public func duration(now: Date = Date()) -> TimeInterval {
        max(0, (endedAt ?? pausedAt ?? now).timeIntervalSince(startedAt) - (pausedSeconds ?? 0))
    }
    /// `startedAt` moved later by the time spent paused, so a clock counting up from it shows the honest duration.
    public var clockStart: Date { startedAt.addingTimeInterval(pausedSeconds ?? 0) }
}

@Model
public final class WorkoutExercise {
    public var order: Int = 0
    public var exercise: Exercise?
    public var workout: Workout?
    public var notes: String = ""

    @Relationship(deleteRule: .cascade, inverse: \SetEntry.workoutExercise)
    public var sets: [SetEntry] = []
    /// `uid` of the template exercise this entry was started from (or was appended to the template as); nil for
    /// exercises added during the workout and for workouts recorded before origins existed.
    public var templateExerciseID: UUID?

    public init(order: Int, exercise: Exercise?, notes: String = "") {
        self.order = order
        self.exercise = exercise
        self.notes = notes
    }

    public var sortedSets: [SetEntry] { sets.sorted { $0.order < $1.order } }
}

@Model
public final class SetEntry {
    public var id: UUID = UUID()
    public var order: Int = 0
    public var typeRaw: String = SetType.normal.rawValue
    public var weight: Double?
    public var reps: Int?
    public var distance: Double?
    public var seconds: Double?
    public var rpe: Double?
    /// nil = not checked off yet.
    public var completedAt: Date?
    public var restSeconds: Int = 0
    public var restTakenSeconds: Int?
    public var isWeightPR: Bool = false
    public var isOneRMPR: Bool = false
    public var isVolumePR: Bool = false
    public var isRepPR: Bool = false
    public var workoutExercise: WorkoutExercise?
    /// `uid` of the template set this set was started from (or was appended to the template as); nil for sets added
    /// during the workout. Merging and tick-without-typing go by this, never by position.
    public var templateSetID: UUID?

    public init(order: Int, type: SetType = .normal, weight: Double? = nil, reps: Int? = nil, distance: Double? = nil,
                seconds: Double? = nil, rpe: Double? = nil, completedAt: Date? = nil, restSeconds: Int = 0,
                restTakenSeconds: Int? = nil) {
        self.order = order
        self.typeRaw = type.rawValue
        self.weight = weight
        self.reps = reps
        self.distance = distance
        self.seconds = seconds
        self.rpe = rpe
        self.completedAt = completedAt
        self.restSeconds = restSeconds
        self.restTakenSeconds = restTakenSeconds
    }

    public var type: SetType {
        get { SetType(rawValue: typeRaw) ?? .normal }
        set { typeRaw = newValue.rawValue }
    }

    public var isCompleted: Bool { completedAt != nil }
    public var isPR: Bool { isWeightPR || isOneRMPR || isVolumePR || isRepPR }
    /// weight x reps (0 when either is missing).
    public var volume: Double { (weight ?? 0) * Double(reps ?? 0) }
}

@Model
public final class BodyMeasurement {
    public var kindRaw: String = MeasurementKind.bodyWeight.rawValue
    public var value: Double = 0
    public var date: Date = Date()

    public init(kind: MeasurementKind, value: Double, date: Date = Date()) {
        self.kindRaw = kind.rawValue
        self.value = value
        self.date = date
    }

    public var kind: MeasurementKind {
        get { MeasurementKind(rawValue: kindRaw) ?? .bodyWeight }
        set { kindRaw = newValue.rawValue }
    }
}

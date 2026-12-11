import Foundation

public enum ExerciseCategory: String, Codable, CaseIterable, Sendable {
    case barbell, dumbbell, machine, cable
    case weightedBodyweight, assistedBodyweight, repsOnly, cardio, duration

    public var displayName: String {
        switch self {
        case .barbell: "Barbell"
        case .dumbbell: "Dumbbell"
        case .machine: "Machine/Other"
        case .cable: "Cable"
        case .weightedBodyweight: "Weighted Bodyweight"
        case .assistedBodyweight: "Assisted Bodyweight"
        case .repsOnly: "Reps Only"
        case .cardio: "Cardio"
        case .duration: "Duration"
        }
    }
}

public enum BodyPart: String, Codable, CaseIterable, Sendable {
    case chest, back, shoulders, arms, legs, core, fullBody, cardio, other

    public var displayName: String {
        switch self {
        case .fullBody: "Full Body"
        default: rawValue.capitalized
        }
    }
}

public enum SetType: String, Codable, CaseIterable, Sendable {
    case normal, warmup, drop, failure

    /// Strong CSV / set-number badge letter ("W", "D", "F"); nil for normal sets.
    public var letter: String? {
        switch self {
        case .normal: nil
        case .warmup: "W"
        case .drop: "D"
        case .failure: "F"
        }
    }

    public init?(letter: String) {
        switch letter.uppercased() {
        case "W": self = .warmup
        case "D": self = .drop
        case "F": self = .failure
        default: return nil
        }
    }
}

public enum MeasurementKind: String, Codable, CaseIterable, Sendable {
    case bodyWeight, bodyFat, neck, shoulders, chest, upperAbs, waist, lowerAbs, hips
    case leftBicep, rightBicep, leftForearm, rightForearm
    case leftThigh, rightThigh, leftCalf, rightCalf
    /// Inches, shown in feet and inches on Profile (not listed under Body Measurements). Added 2026-12: kinds are
    /// stored as raw strings, so a new case needs no store migration.
    case height

    public var displayName: String {
        switch self {
        case .bodyWeight: "Body Weight"
        case .bodyFat: "Body Fat"
        case .upperAbs: "Upper Abs"
        case .lowerAbs: "Lower Abs"
        case .leftBicep: "Left Bicep"
        case .rightBicep: "Right Bicep"
        case .leftForearm: "Left Forearm"
        case .rightForearm: "Right Forearm"
        case .leftThigh: "Left Thigh"
        case .rightThigh: "Right Thigh"
        case .leftCalf: "Left Calf"
        case .rightCalf: "Right Calf"
        default: rawValue.capitalized
        }
    }

    /// "lb", "%" or "in".
    public var unit: String {
        switch self {
        case .bodyWeight: "lb"
        case .bodyFat: "%"
        default: "in"
        }
    }
}

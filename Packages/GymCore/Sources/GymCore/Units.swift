import Foundation

/// How weights are shown and typed (Settings > Personal > Units). Stored weights are always lb; only display and input
/// convert.
public enum WeightUnit: String, CaseIterable, Codable, Sendable {
    case lb, kg

    public static let kgPerLb = 0.45359237

    /// The Settings choice; lb unless it is kg.
    public static var current: WeightUnit { WeightUnit(defaults: GymStore.sharedDefaults) }

    public init(defaults: UserDefaults) {
        self = defaults.string(forKey: AppSettings.Key.weightUnit).flatMap(WeightUnit.init(rawValue:)) ?? .lb
    }

    public var label: String { rawValue }
    /// For VoiceOver sentences: "pounds" or "kilograms".
    public var spoken: String { self == .lb ? "pounds" : "kilograms" }

    /// A stored lb value in this unit. kg is rounded to 2 decimals, so a typed 100 kg reads back as exactly 100.
    public func display(_ lb: Double) -> Double {
        switch self {
        case .lb: lb
        case .kg: (lb * Self.kgPerLb * 100).rounded() / 100
        }
    }

    /// A value typed in this unit, in lb for storage.
    public func pounds(_ value: Double) -> Double { self == .lb ? value : value / Self.kgPerLb }

    /// +/- step: lb uses the exercise's increment (2.5 dumbbell, else 5); kg uses 1.25 dumbbell, else 2.5 (an exercise's
    /// own increment is converted to the nearest 0.25 kg).
    public func step(for exercise: Exercise?) -> Double {
        switch self {
        case .lb: return exercise?.effectiveWeightIncrement ?? 5
        case .kg:
            if let own = exercise?.weightIncrement { return max(0.25, (own * Self.kgPerLb * 4).rounded() / 4) }
            return exercise?.category == .dumbbell ? 1.25 : 2.5
        }
    }
}

/// How height and body measurements are shown and typed. Stored lengths are always inches.
public enum HeightUnit: String, CaseIterable, Sendable {
    case ftin, cm

    public static let cmPerInch = 2.54

    public static var current: HeightUnit { HeightUnit(defaults: GymStore.sharedDefaults) }

    public init(defaults: UserDefaults) {
        self = defaults.string(forKey: AppSettings.Key.heightUnit).flatMap(HeightUnit.init(rawValue:)) ?? .ftin
    }

    /// Label for a length such as a waist measurement: "in" or "cm".
    public var lengthLabel: String { self == .cm ? "cm" : "in" }

    /// Stored inches in this unit (cm rounded to 2 decimals).
    public func display(_ inches: Double) -> Double { self == .cm ? (inches * Self.cmPerInch * 100).rounded() / 100 : inches }

    /// A value typed in this unit, in inches for storage.
    public func inches(_ value: Double) -> Double { self == .cm ? value / Self.cmPerInch : value }

    /// Height: 70 -> "5′ 10″" or "178 cm".
    public func heightText(_ inches: Double) -> String {
        self == .cm ? "\(Int((inches * Self.cmPerInch).rounded())) cm" : BodyHeight.text(inches)
    }
}

extension MeasurementKind {
    /// "lb"/"kg" for body weight, "%" for body fat, "in"/"cm" for the rest.
    public func unit(_ weight: WeightUnit, _ height: HeightUnit) -> String {
        switch self {
        case .bodyWeight: weight.label
        case .bodyFat: "%"
        default: height.lengthLabel
        }
    }

    /// A stored value (lb, %, in) in the chosen units.
    public func display(_ stored: Double, _ weight: WeightUnit, _ height: HeightUnit) -> Double {
        switch self {
        case .bodyWeight: weight.display(stored)
        case .bodyFat: stored
        default: height.display(stored)
        }
    }

    /// A value typed in the chosen units, for storage.
    public func stored(_ typed: Double, _ weight: WeightUnit, _ height: HeightUnit) -> Double {
        switch self {
        case .bodyWeight: weight.pounds(typed)
        case .bodyFat: typed
        default: height.inches(typed)
        }
    }
}

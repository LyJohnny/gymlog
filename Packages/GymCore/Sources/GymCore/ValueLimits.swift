import Foundation

/// Plausible ranges for logged values. Outside them a value is garbage: the importer stores nil (rest 0) and the
/// history editor refuses it.
public enum ValueLimits {
    public static let weight: ClosedRange<Double> = 0...2000
    public static let reps: ClosedRange<Double> = 0...1000
    public static let rest: ClosedRange<Double> = 0...3600
    public static let seconds: ClosedRange<Double> = 0...86400
    public static let distance: ClosedRange<Double> = 0...Double.greatestFiniteMagnitude
    /// Workout length: up to 24 h.
    public static let duration: ClosedRange<Double> = 0...86400
    public static let rpe: ClosedRange<Double> = 0...10

    /// `value` when it is finite and inside `range`, else nil.
    public static func valid(_ value: Double?, _ range: ClosedRange<Double>) -> Double? {
        guard let value, value.isFinite, range.contains(value) else { return nil }
        return value
    }

    /// Short message for the history editor's weight/reps fields, or nil when both are fine (empty is fine).
    public static func editError(weight: String, reps: String) -> String? {
        if !weight.isEmpty, valid(parseWeight(weight), Self.weight) == nil { return "Weight must be 0 to 2,000 lb (got \"\(weight)\")." }
        if !reps.isEmpty, Int(reps).flatMap({ valid(Double($0), Self.reps) }) == nil {
            return "Reps must be a whole number from 0 to 1,000 (got \"\(reps)\")."
        }
        return nil
    }

    /// A typed weight: "1,000" (grouped, as `Fmt.weight` shows it) and "1000" both read as 1000. Nil when empty or not
    /// a number.
    public static func parseWeight(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces))
    }
}

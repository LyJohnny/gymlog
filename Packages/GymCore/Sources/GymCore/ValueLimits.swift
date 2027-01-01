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

    /// Short message for the history editor's weight/reps fields, or nil when both are fine (empty is fine). `weight` is
    /// typed in `unit`.
    public static func editError(weight: String, reps: String, unit: WeightUnit = .lb) -> String? {
        if !weight.isEmpty, valid(parseWeight(weight).map(unit.pounds), Self.weight) == nil {
            return "Weight must be 0 to \(Fmt.mass(Self.weight.upperBound, unit)) (got \"\(weight)\")."
        }
        if !reps.isEmpty, Int(reps).flatMap({ valid(Double($0), Self.reps) }) == nil {
            return "Reps must be a whole number from 0 to 1,000 (got \"\(reps)\")."
        }
        return nil
    }

    /// A typed weight, whichever way the keyboard writes decimals: "102,5" and "102.5" are 102.5, "1,025" (grouped, as
    /// `Fmt.weight` shows it), "1.025" and "1025" are 1025, "1,025.5" and "1.025,5" are 1025.5. Nil when empty or not a
    /// number.
    ///
    /// The last separator is the decimal one unless it is followed by exactly three digits and what comes before it is
    /// a grouped number ("0,125" is not). Three digits after a dot can still be a decimal ("92.500"): the dot counts as
    /// grouping only when that is a plausible weight. A comma stays grouping either way, so "2,500" is refused by
    /// `editError` rather than silently saved as 2.5.
    public static func parseWeight(_ text: String) -> Double? {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard let last = text.lastIndex(where: { $0 == "," || $0 == "." }) else { return finite(text) }
        let head = String(text[..<last]), tail = String(text[text.index(after: last)...])
        if tail.count == 3, let whole = ungrouped(head, separator: text[last], leading: true), let value = finite(whole + tail),
           text[last] == "," || head.contains(".") || weight.contains(value) {
            return value
        }
        // Decimal: anything left of it may only be grouped with the other separator.
        guard let whole = ungrouped(head, separator: text[last] == "," ? "." : ",", leading: false) else { return nil }
        return finite("\(whole).\(tail)")
    }

    private static func finite(_ text: String) -> Double? { Double(text).flatMap { $0.isFinite ? $0 : nil } }

    /// "1,025" -> "1025", or nil when the groups are not 1-3 digits followed by threes. `leading`: the text is itself
    /// the start of a grouped number, so even without a separator it must be a first group (1-3 digits, no leading 0).
    private static func ungrouped(_ text: String, separator: Character, leading: Bool) -> String? {
        var groups = text.split(separator: separator, omittingEmptySubsequences: false)
        if groups.count == 1, !leading { return text }
        let first = groups.removeFirst().drop { $0 == "-" }
        guard (1...3).contains(first.count), first.first != "0", groups.allSatisfy({ $0.count == 3 }) else { return nil }
        return text.filter { $0 != separator }
    }
}

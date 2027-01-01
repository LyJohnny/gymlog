import Foundation

// Pure logic behind the active-workout screen (keypad, field navigation, next-set text, template diff).

/// Which number pill in a set row.
public enum SetFieldKind: Hashable, Sendable { case weight, reps }

/// A focused number pill: the set's id plus weight or reps.
public struct SetField: Hashable, Sendable {
    public var setID: UUID
    public var kind: SetFieldKind
    public init(setID: UUID, kind: SetFieldKind) {
        self.setID = setID
        self.kind = kind
    }

    /// "Next" on the keypad: lbs -> Reps of the same set -> lbs of the next set (in workout order). nil after the last
    /// field ("Done"). `order` is every set id in display order.
    public func next(in order: [UUID]) -> SetField? {
        if kind == .weight { return SetField(setID: setID, kind: .reps) }
        guard let i = order.firstIndex(of: setID), i + 1 < order.count else { return nil }
        return SetField(setID: order[i + 1], kind: .weight)
    }
}

/// The text being typed on the custom keypad for one field. Focusing a field selects its value, so the first key
/// replaces it (like a selected text field); later keys append. Weight text is in `unit`; `weight` and the step
/// fallback are stored lb.
public struct KeypadEditor: Equatable, Sendable {
    public var kind: SetFieldKind
    public let unit: WeightUnit
    public private(set) var text: String
    /// True right after focusing: the next digit replaces the text instead of appending.
    public private(set) var replacesOnType: Bool

    static let maxLength = 6

    public init(kind: SetFieldKind, weight: Double? = nil, reps: Int? = nil, unit: WeightUnit = .lb) {
        self.kind = kind
        self.unit = unit
        switch kind {
        case .weight: text = weight.map { Fmt.plain(unit.display($0)) } ?? ""
        case .reps: text = reps.map(String.init) ?? ""
        }
        replacesOnType = true
    }

    public mutating func type(digit: Int) {
        guard (0...9).contains(digit) else { return }
        if replacesOnType { text = ""; replacesOnType = false }
        if text == "0" { text = "" }
        guard text.count < Self.maxLength else { return }
        if let dot = text.firstIndex(of: "."), text.distance(from: dot, to: text.endIndex) > 2 { return } // 2 decimals max
        text.append(String(digit))
    }

    /// Decimal point; weight only, once.
    public mutating func typeDot() {
        guard kind == .weight else { return }
        if replacesOnType { text = ""; replacesOnType = false }
        guard !text.contains(".") else { return }
        text = (text.isEmpty ? "0" : text) + "."
    }

    public mutating func backspace() {
        if replacesOnType { text = ""; replacesOnType = false; return }
        if !text.isEmpty { text.removeLast() }
    }

    /// -/+ stepper: steps from the typed value, else from `fallback` (the placeholder, stored lb for weight). `delta` is
    /// in `unit`. Never below 0.
    public mutating func step(by delta: Double, fallback: Double?) {
        let base = value ?? fallback.map { kind == .weight ? unit.display($0) : $0 } ?? 0
        let next = max(0, base + delta)
        switch kind {
        case .weight: text = Fmt.plain(next)
        case .reps: text = String(Int(next.rounded()))
        }
        replacesOnType = false
    }

    /// The typed number, nil when empty.
    public var value: Double? { text.isEmpty ? nil : Double(text.hasSuffix(".") ? String(text.dropLast()) : text) }
    /// Stored lb.
    public var weight: Double? { kind == .weight ? value.map(unit.pounds) : nil }
    public var reps: Int? { kind == .reps ? value.map { Int($0) } : nil }
}

/// One set's values for comparisons and the next-set text.
public struct SetValues: Equatable, Sendable {
    public var type: SetType
    public var weight: Double?
    public var reps: Int?
    public var restSeconds: Int
    public var isCompleted: Bool

    public init(type: SetType = .normal, weight: Double? = nil, reps: Int? = nil, restSeconds: Int = 0, isCompleted: Bool = false) {
        self.type = type
        self.weight = weight
        self.reps = reps
        self.restSeconds = restSeconds
        self.isCompleted = isCompleted
    }
}

public enum WorkoutLogic {
    /// Next unchecked set after index `after` in one exercise, with its 1-based number and the set count.
    public static func nextSet(after index: Int, in sets: [SetValues]) -> (number: Int, count: Int, values: SetValues)? {
        guard index + 1 < sets.count, let i = sets.indices.dropFirst(index + 1).first(where: { !sets[$0].isCompleted })
        else { return nil }
        return (i + 1, sets.count, sets[i])
    }

    /// "90 lb x 8 (set 3 of 4)".
    public static func nextSetText(weight: Double?, reps: Int?, number: Int, count: Int) -> String {
        "\(Fmt.set(weight: weight, reps: reps)) (set \(number) of \(count))"
    }

    /// True when a finished workout's exercises/sets (type, weight, reps, rest) differ from its template's.
    /// Each element is (exercise name, sets) in order.
    public static func differs(_ workout: [(String?, [SetValues])], from template: [(String?, [SetValues])]) -> Bool {
        guard workout.map(\.0) == template.map(\.0) else { return true }
        for (a, b) in zip(workout, template) {
            if a.1.count != b.1.count { return true }
            for (s, t) in zip(a.1, b.1) where s.type != t.type || s.weight != t.weight || s.reps != t.reps || s.restSeconds != t.restSeconds {
                return true
            }
        }
        return false
    }

    /// A set with nothing to log: no weight, reps, time or distance, and no template or last-time numbers shown in its
    /// pills. Finishing drops these without asking.
    public static func isBlank(_ set: SetEntry, placeholder: (weight: Double?, reps: Int?)) -> Bool {
        set.weight == nil && set.reps == nil && set.seconds == nil && set.distance == nil
            && placeholder.weight == nil && placeholder.reps == nil
    }

    /// Rest durations offered by the rest picker: off, then 5 s steps up to 5:00.
    public static let restChoices: [Int] = [0] + Array(stride(from: 5, through: 300, by: 5))

    /// RPE choices for the keypad's RPE picker: 6 to 10 by 0.5.
    public static let rpeChoices: [Double] = Array(stride(from: 6.0, through: 10.0, by: 0.5))
}

extension Fmt {
    /// 90 -> "90", 92.5 -> "92.5" without grouping (for editable text).
    public static func plain(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%g", value)
    }
}

extension Notification.Name {
    /// Posted (object nil, main thread, at most once per run-loop turn) after any change to the active workout or its
    /// rest timer made through `WorkoutSession`: start, set edits, rest start/skip/adjust/pause/resume, finish, cancel.
    public static let gymlogSessionChanged = Notification.Name("gymlogSessionChanged")
}

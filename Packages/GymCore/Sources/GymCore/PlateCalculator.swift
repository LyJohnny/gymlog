import Foundation

/// Which plates go on each side of a barbell for a target weight. Works in the unit shown (lb or kg), never converts.
public enum PlateCalculator {
    public struct Load: Equatable, Sendable {
        /// The bar alone.
        public let bar: Double
        /// Heaviest first, one side.
        public let perSide: [Double]
        /// Bar plus both sides.
        public var total: Double { bar + 2 * perSide.reduce(0, +) }
        /// Target minus `total`: what the plates can't make (0 when exact; negative below the bar).
        public let missing: Double
    }

    public static let poundBar = 45.0
    public static let kilogramBar = 20.0
    public static let poundPlates = [45, 35, 25, 10, 5, 2.5]
    public static let kilogramPlates = [25, 20, 15, 10, 5, 2.5, 1.25]

    /// The closest load at or under `target`, fewest plates first (heaviest plate that fits, then the next).
    public static func load(target: Double, kilograms: Bool) -> Load {
        let bar = kilograms ? kilogramBar : poundBar
        let plates = kilograms ? kilogramPlates : poundPlates
        // Hundredths as whole numbers, so 2.5 and 1.25 add up exactly.
        func cents(_ x: Double) -> Int { Int((x * 100).rounded()) }
        // Past any real bar (2,000 lb): no plates, so a mistyped huge number can't overflow or hang.
        guard target.isFinite, target > bar, target <= 2_000 else { return Load(bar: bar, perSide: [], missing: target.isFinite ? target - bar : 0) }
        var side = cents((target - bar) / 2)
        var perSide: [Double] = []
        for plate in plates {
            while side >= cents(plate) {
                perSide.append(plate)
                side -= cents(plate)
            }
        }
        let load = Load(bar: bar, perSide: perSide, missing: 0)
        let missing = Double(cents(target) - cents(load.total)) / 100
        return Load(bar: bar, perSide: perSide, missing: missing)
    }

    /// `[45, 45, 10]` as "45 × 2, 10" (counts per plate size).
    public static func describe(_ perSide: [Double]) -> String {
        var groups: [(plate: Double, count: Int)] = []
        for p in perSide {
            if groups.last?.plate == p { groups[groups.count - 1].count += 1 } else { groups.append((p, 1)) }
        }
        return groups.map { $0.count == 1 ? Fmt.weight($0.plate) : "\(Fmt.weight($0.plate)) × \($0.count)" }.joined(separator: ", ")
    }
}

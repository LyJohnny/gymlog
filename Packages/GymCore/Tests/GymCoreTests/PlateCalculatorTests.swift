import Testing
@testable import GymCore

@Suite struct PlateCalculatorTests {
    @Test func poundsExact() {
        let l = PlateCalculator.load(target: 225, kilograms: false)
        #expect(l.bar == 45 && l.perSide == [45, 45] && l.missing == 0 && l.total == 225)
        #expect(PlateCalculator.load(target: 135, kilograms: false).perSide == [45])
        #expect(PlateCalculator.load(target: 185, kilograms: false).perSide == [45, 25])
        #expect(PlateCalculator.load(target: 160, kilograms: false).perSide == [45, 10, 2.5])
        #expect(PlateCalculator.load(target: 115, kilograms: false).perSide == [35])
    }

    @Test func kilogramsExact() {
        let l = PlateCalculator.load(target: 100, kilograms: true)
        #expect(l.bar == 20 && l.perSide == [25, 15] && l.missing == 0)
        #expect(PlateCalculator.load(target: 62.5, kilograms: true).perSide == [20, 1.25])
        #expect(PlateCalculator.load(target: 142.5, kilograms: true).perSide == [25, 25, 10, 1.25])
    }

    @Test func notMakeableRoundsDownAndSaysWhatIsMissing() {
        let l = PlateCalculator.load(target: 137, kilograms: false)
        #expect(l.perSide == [45] && l.total == 135 && l.missing == 2)
        let k = PlateCalculator.load(target: 21, kilograms: true)
        #expect(k.perSide == [] && k.total == 20 && k.missing == 1)
    }

    /// Twenty 9s crashed (Int overflow) and 99999999 drew 1,111,111 plates per side.
    @Test func absurdTargetsGiveNoPlates() {
        #expect(PlateCalculator.load(target: 99_999_999_999_999_999_999, kilograms: false).perSide.isEmpty)
        #expect(PlateCalculator.load(target: 99_999_999, kilograms: true).perSide.isEmpty)
    }

    @Test func atOrBelowTheBar() {
        #expect(PlateCalculator.load(target: 45, kilograms: false) == .init(bar: 45, perSide: [], missing: 0))
        #expect(PlateCalculator.load(target: 30, kilograms: false).missing == -15)
        #expect(PlateCalculator.load(target: 0, kilograms: true).perSide.isEmpty)
        #expect(PlateCalculator.load(target: .nan, kilograms: false) == .init(bar: 45, perSide: [], missing: 0))
        #expect(PlateCalculator.load(target: .infinity, kilograms: false).perSide.isEmpty)
    }

    @Test func heavyLoadsStayExact() {
        let l = PlateCalculator.load(target: 1000, kilograms: false)
        #expect(l.total + l.missing == 1000)
        #expect(l.perSide.filter { $0 == 45 }.count == 10)
    }

    @Test func describeGroupsPlates() {
        #expect(PlateCalculator.describe([45, 45, 10, 2.5]) == "45 × 2, 10, 2.5")
        #expect(PlateCalculator.describe([1.25]) == "1.25")
        #expect(PlateCalculator.describe([]) == "")
    }
}

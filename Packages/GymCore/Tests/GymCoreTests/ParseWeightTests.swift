import Foundation
import Testing
@testable import GymCore

/// Weights typed in the history editor. The decimal pad shows a comma on many region settings, so "102,5" is 102.5.
@Suite struct ParseWeightTests {
    @Test(arguments: [
        ("102,5", 102.5), ("102.5", 102.5), ("2,5", 2.5), ("0,5", 0.5), (",5", 0.5), (".5", 0.5), ("12,", 12), ("12.", 12),
        ("92,25", 92.25), ("0,125", 0.125), ("012,500", 12.5),
        ("1,025", 1025), ("1.025", 1025), ("1,025.5", 1025.5), ("1.025,5", 1025.5), ("1,000", 1000), ("2,000", 2000),
        // Three digits after a dot can be grouping or a decimal: the reading that is a plausible weight wins.
        ("92.500", 92.5), ("2.500", 2.5), ("102.058", 102.058),
        // After a comma it stays grouping, as before, so the editor refuses it instead of guessing 2.5.
        ("2,500", 2500), ("1,025,000", 1_025_000), ("1.025.000", 1_025_000),
        ("1000", 1000), ("0", 0), (" 45 ", 45), ("-5", -5), ("-2,5", -2.5),
    ] as [(String, Double)])
    func reads(_ text: String, _ expected: Double) {
        #expect(ValueLimits.parseWeight(text) == expected)
    }

    @Test(arguments: ["", " ", ",", ".", "-", "abc", "12a", "1,2,3", "1.2.3", "1,02,5.5", "1,025.5,5", "1.5,5.5", "10 5", "nan", "inf", "5,-5", "--5"])
    func garbageIsNil(_ text: String) {
        #expect(ValueLimits.parseWeight(text) == nil)
    }

    /// Whatever the editor puts in its field for a stored weight reads back as that weight.
    @Test func everyPlateWeightRoundTrips() {
        for quarter in 0...8000 {
            let w = Double(quarter) / 4
            #expect(ValueLimits.parseWeight(Fmt.plain(w)) == w)
            #expect(ValueLimits.parseWeight(Fmt.weight(w)) == w)
        }
    }

    @Test func editorAcceptsADecimalComma() {
        #expect(ValueLimits.editError(weight: "102,5", reps: "8") == nil)
        #expect(ValueLimits.editError(weight: "2,500", reps: "8") != nil)
    }
}

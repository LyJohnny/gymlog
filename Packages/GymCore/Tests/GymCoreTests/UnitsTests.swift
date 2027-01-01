import Foundation
import Testing
@testable import GymCore

/// kg/lb and cm/in: storage stays lb and inches, display and input convert without drift.
@Suite struct UnitsTests {
    private func defaults(_ values: [String: String]) -> UserDefaults {
        let d = UserDefaults(suiteName: "units-\(UUID().uuidString)")!
        values.forEach { d.set($1, forKey: $0) }
        return d
    }

    @Test func settingDefaultsToLbAndFtIn() {
        #expect(WeightUnit(defaults: defaults([:])) == .lb)
        #expect(HeightUnit(defaults: defaults([:])) == .ftin)
        #expect(WeightUnit(defaults: defaults([AppSettings.Key.weightUnit: "kg"])) == .kg)
        #expect(HeightUnit(defaults: defaults([AppSettings.Key.heightUnit: "cm"])) == .cm)
        #expect(WeightUnit(defaults: defaults([AppSettings.Key.weightUnit: "stone"])) == .lb)
        #expect(AppSettings.Key.weightUnit == "weightUnit" && AppSettings.Key.heightUnit == "heightUnit")
    }

    @Test func lbIsUntouched() {
        #expect(WeightUnit.lb.display(92.5) == 92.5)
        #expect(WeightUnit.lb.pounds(92.5) == 92.5)
        #expect(Fmt.set(weight: 90, reps: 9, unit: .lb) == "90 lb x 9")
    }

    @Test func kgConverts() {
        #expect(WeightUnit.kg.display(100) == 45.36)
        #expect(WeightUnit.kg.display(225) == 102.06)
        #expect(abs(WeightUnit.kg.pounds(100) - 220.46226218) < 1e-6)
        #expect(Fmt.set(weight: WeightUnit.kg.pounds(60), reps: 5, unit: .kg) == "60 kg x 5")
        #expect(Fmt.mass(WeightUnit.kg.pounds(102.5), .kg).hasSuffix(" kg"))
        #expect(Fmt.set(weight: nil, reps: 8, unit: .kg) == "8 reps")
    }

    /// Every kg weight a keypad can make (0 to 500 kg by 0.05) reads back exactly as typed.
    @Test func typedKgReadsBackExactly() {
        for step in 0...10_000 {
            let kg = Double(step) / 20
            let stored = WeightUnit.kg.pounds(kg)
            #expect(WeightUnit.kg.display(stored) == kg, "\(kg) kg")
            #expect(Fmt.plain(WeightUnit.kg.display(stored)) == Fmt.plain(kg))
        }
    }

    /// Reading back and saving again (stepper, edit sheet) does not creep.
    @Test func noDriftOverRepeatedRoundTrips() {
        var stored = WeightUnit.kg.pounds(100)
        for _ in 0..<50 { stored = WeightUnit.kg.pounds(WeightUnit.kg.display(stored)) }
        #expect(WeightUnit.kg.display(stored) == 100)
    }

    @Test func keypadTypesInKgAndStoresLb() {
        var e = KeypadEditor(kind: .weight, weight: WeightUnit.kg.pounds(100), unit: .kg)
        #expect(e.text == "100")
        e.type(digit: 1); e.type(digit: 0); e.type(digit: 2); e.typeDot(); e.type(digit: 5)
        #expect(e.text == "102.5")
        #expect(e.weight.map(WeightUnit.kg.display) == 102.5)
        #expect(e.weight.map { KeypadEditor(kind: .weight, weight: $0, unit: .kg).text } == "102.5")
    }

    @Test func keypadStepsInKg() {
        var e = KeypadEditor(kind: .weight, unit: .kg)
        e.step(by: 2.5, fallback: WeightUnit.kg.pounds(60)) // the placeholder is stored lb
        #expect(e.text == "62.5")
        #expect(e.weight.map(WeightUnit.kg.display) == 62.5)
        var lb = KeypadEditor(kind: .weight, unit: .lb)
        lb.step(by: 5, fallback: 135)
        #expect(lb.text == "140" && lb.weight == 140)
    }

    @Test func stepsPerUnit() {
        let barbell = Exercise(name: "Bench", category: .barbell, bodyPart: .chest)
        let dumbbell = Exercise(name: "Curl", category: .dumbbell, bodyPart: .arms)
        let custom = Exercise(name: "Row", category: .machine, bodyPart: .back, weightIncrement: 10)
        #expect(WeightUnit.lb.step(for: barbell) == 5)
        #expect(WeightUnit.lb.step(for: dumbbell) == 2.5)
        #expect(WeightUnit.kg.step(for: barbell) == 2.5)
        #expect(WeightUnit.kg.step(for: dumbbell) == 1.25)
        #expect(WeightUnit.kg.step(for: custom) == 4.5) // 10 lb = 4.54 kg, nearest 0.25
        #expect(WeightUnit.kg.step(for: nil) == 2.5)
    }

    @Test func editorLimitsFollowTheUnit() {
        #expect(ValueLimits.editError(weight: "900", reps: "5", unit: .kg) == nil)
        #expect(ValueLimits.editError(weight: "950", reps: "5", unit: .kg) != nil)
        #expect(ValueLimits.editError(weight: "1500", reps: "5", unit: .lb) == nil)
        #expect(ValueLimits.editError(weight: "-1", reps: "5", unit: .kg)?.contains("kg") == true)
    }

    @Test func lengthsAndHeight() {
        #expect(HeightUnit.cm.display(10) == 25.4)
        #expect(HeightUnit.ftin.display(32.5) == 32.5)
        #expect(HeightUnit.cm.heightText(70) == "178 cm")
        #expect(HeightUnit.ftin.heightText(70) == "5′ 10″")
        #expect(HeightUnit.cm.display(HeightUnit.cm.inches(82.6)) == 82.6)
        #expect(MeasurementKind.waist.unit(.kg, .cm) == "cm")
        #expect(MeasurementKind.bodyWeight.unit(.kg, .cm) == "kg")
        #expect(MeasurementKind.bodyFat.unit(.kg, .cm) == "%")
        #expect(MeasurementKind.bodyFat.stored(15, .kg, .cm) == 15)
        #expect(MeasurementKind.bodyWeight.display(MeasurementKind.bodyWeight.stored(80.4, .kg, .cm), .kg, .cm) == 80.4)
        #expect(MeasurementKind.bodyWeight.stored(180, .lb, .ftin) == 180)
    }

    /// Decimal-comma regions: numbers show "102,5", and whatever the phone shows reads back as the same number.
    @Test func decimalCommaLocale() {
        let de = Locale(identifier: "de_DE")
        #expect(Fmt.weight(102.5, locale: de) == "102,5")
        #expect(Fmt.weight(9340, locale: de) == "9.340")
        #expect(Fmt.weight(9340, locale: Locale(identifier: "en_US")) == "9,340")
        #expect(Fmt.localDecimal("102.5", locale: de) == "102,5")
        #expect(Fmt.localDecimal("102.5", locale: Locale(identifier: "en_US")) == "102.5")
        #expect(ValueLimits.parseWeight(Fmt.localDecimal("102.5", locale: de)) == 102.5)
        #expect(ValueLimits.parseWeight(Fmt.weight(102.5, locale: de)) == 102.5)
        #expect(ValueLimits.parseWeight("102,5") == 102.5)
        #expect(ValueLimits.editError(weight: "102,5", reps: "5", unit: .kg) == nil)
    }

    @Test func englishWordsInTheUsersRegion() {
        #expect(Fmt.englishLocale.language.languageCode == .english)
    }
}

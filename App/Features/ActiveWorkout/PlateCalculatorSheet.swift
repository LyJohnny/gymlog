import GymCore
import SwiftUI

/// "Plate Calculator" from a barbell exercise's options menu: the plates for each side of the bar for a target weight,
/// in the unit he chose (Settings "weightUnit": a 45 lb bar, or 20 kg).
struct PlateCalculatorSheet: View {
    @State private var text: String
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss
    private let kilograms: Bool
    private var unit: String { kilograms ? "kg" : "lb" }

    /// `pounds`: the weight to start from (the next set's), stored in lb.
    init(pounds: Double?) {
        let kg = GymStore.sharedDefaults.string(forKey: AppSettings.Key.weightUnit) == "kg"
        kilograms = kg
        let start = pounds.map { kg ? ($0 * 0.45359237 * 4).rounded() / 4 : $0 }.flatMap { $0 > 0 ? $0 : nil }
        _text = State(initialValue: start.map { Fmt.localDecimal(Fmt.plain($0)) } ?? "") // "92,5" in Germany, no grouping
    }

    var body: some View {
        // Same cap as set weights (2,000 lb), so a long typed number can't draw a million plates.
        let limit = kilograms ? ValueLimits.weight.upperBound * 0.45359237 : ValueLimits.weight.upperBound
        let target = ValueLimits.parseWeight(text).flatMap { $0 <= limit ? $0 : nil }
        let load = target.map { PlateCalculator.load(target: $0, kilograms: kilograms) }
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Target weight")
                    Spacer()
                    TextField("0", text: $text)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .focused($focused)
                        .frame(width: 100)
                        .insetField()
                        .accessibilityIdentifier("plateTarget")
                    Text(unit).foregroundStyle(Theme.textDim)
                }
                .appFont(17)
                if let load {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(load.perSide.isEmpty ? "Just the bar" : "Each side: \(PlateCalculator.describe(load.perSide)) \(unit)")
                            .appFont(20, .semibold)
                            .foregroundStyle(Theme.text)
                            .accessibilityIdentifier("platePerSide")
                        plates(load.perSide)
                        Text("Bar \(Fmt.weight(load.bar)) \(unit)").rowSub()
                        if load.missing > 0 {
                            Text("Closest you can load: \(Fmt.weight(load.total)) \(unit), \(Fmt.weight(load.missing)) \(unit) short.")
                                .rowSub()
                        } else if load.missing < 0 {
                            Text("That's less than the bar.").rowSub()
                        }
                    }
                } else {
                    Text("Type a weight to see the plates for each side.").rowSub()
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .navigationTitle("Plate calculator")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium])
        .presentationBackground(Theme.bg)
        .onAppear { if text.isEmpty { focused = true } }
    }

    /// One side of the bar, heaviest plate nearest the middle; height follows the plate's weight.
    private func plates(_ perSide: [Double]) -> some View {
        let heaviest = kilograms ? 25.0 : 45.0
        return HStack(spacing: 3) {
            Capsule().fill(Theme.textDim).frame(width: 24, height: 8)
            ForEach(Array(perSide.enumerated()), id: \.offset) { _, plate in
                RoundedRectangle(cornerRadius: 3)
                    .fill(Theme.tabAccent)
                    .frame(width: 12, height: 24 + 56 * plate / heaviest)
            }
            Capsule().fill(Theme.textDim).frame(width: 36, height: 8)
        }
        .frame(height: 80)
        .accessibilityHidden(true)
    }
}

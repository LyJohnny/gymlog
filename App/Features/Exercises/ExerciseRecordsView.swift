import GymCore
import SwiftUI

/// All-time bests plus best actual lift for each rep count 1-12 next to the weight predicted from the best est. 1RM.
struct ExerciseRecordsView: View {
    let records: ExerciseRecords
    let repBests: [HistoryStats.RepBest]
    let sessions: Int

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if sessions == 0 {
            EmptyStateView(icon: "trophy", title: "No records yet",
                           hint: "They appear after you finish a workout with this exercise.")
        } else {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 10) {
                recordRow("Estimated 1RM", records.bestOneRM.map { "\(Fmt.weight($0.rounded())) lb" })
                recordRow("Max Weight", records.maxWeight.map { "\(Fmt.weight($0)) lb" })
                recordRow("Max Volume (one set)", records.maxVolume.map { "\(Fmt.weight($0)) lb" })
                Divider().overlay(Theme.cardBorder)
                recordRow("Sessions", "\(sessions)")
                recordRow("Total Volume", records.setCount == 0 ? nil : "\(Fmt.weight(records.totalVolume)) lb")
            }
            .cardStyle()

            repTable
        }
    }

    private var repTable: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Best per rep count").appFont(17, .semibold).foregroundStyle(Theme.text)
                let stacked = typeSize.isAccessibilitySize
                if !stacked {
                    HStack {
                        Text("Reps").frame(width: 44, alignment: .leading)
                        Text("Best lift").frame(maxWidth: .infinity, alignment: .leading)
                        Text("Predicted").frame(width: 90, alignment: .trailing)
                    }
                    .appFont(13, .semibold)
                    .foregroundStyle(Theme.textDim)
                }
                ForEach(repBests) { row in
                    // Accessibility text sizes: one block per rep count, each value on its own line with its name.
                    let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
                    layout {
                        Text(stacked ? HistoryFmt.plural(row.reps, "rep") : "\(row.reps)")
                            .frame(width: stacked ? nil : 44, alignment: .leading).foregroundStyle(Theme.text)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.actualWeight.map { "\(Fmt.weight($0)) lb" } ?? "-")
                                .foregroundStyle(row.actualWeight == nil ? Theme.textDim : Theme.text)
                            if let d = row.actualDate {
                                Text(HistoryFmt.short(d)).appFont(12).foregroundStyle(Theme.textDim)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text((stacked ? "Predicted " : "") + (row.predictedWeight.map { "\(Fmt.weight($0.rounded())) lb" } ?? "-"))
                            .frame(width: stacked ? nil : 90, alignment: .trailing)
                            .foregroundStyle(Theme.textDim)
                    }
                    .appFont(15)
                    .frame(minHeight: 30)
                    if row.reps < 12 { Divider().overlay(Theme.cardBorder) }
                }
                Text("Sets over 12 reps don't count toward 1RM. Predicted uses your best est. 1RM.")
                    .appFont(12)
                    .foregroundStyle(Theme.textDim)
                    .padding(.top, 4)
            }
            .cardStyle()
        }
    }

    private func recordRow(_ title: String, _ value: String?) -> some View {
        AdaptiveStack {
            Text(title).foregroundStyle(Theme.textDim).frame(maxWidth: .infinity, alignment: .leading)
            Text(value ?? "-").appFont(16, .semibold, mono: true).foregroundStyle(Theme.text)
        }
        .appFont(15)
    }
}

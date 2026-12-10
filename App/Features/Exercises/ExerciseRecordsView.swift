import GymCore
import SwiftUI

/// All-time bests plus best actual lift for each rep count 1-12 next to the weight predicted from the best est. 1RM.
struct ExerciseRecordsView: View {
    let records: ExerciseRecords
    let repBests: [HistoryStats.RepBest]
    let sessions: Int

    var body: some View {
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

            if sessions == 0 {
                Text("No records yet. They appear after you finish a workout with this exercise.")
                    .foregroundStyle(Theme.textDim)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 20)
            } else {
                repTable
            }
        }
    }

    private var repTable: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Best per rep count").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
                HStack {
                    Text("Reps").frame(width: 44, alignment: .leading)
                    Text("Best lift").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Predicted").frame(width: 90, alignment: .trailing)
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textDim)
                ForEach(repBests) { row in
                    HStack {
                        Text("\(row.reps)").frame(width: 44, alignment: .leading).foregroundStyle(Theme.text)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.actualWeight.map { "\(Fmt.weight($0)) lb" } ?? "-")
                                .foregroundStyle(row.actualWeight == nil ? Theme.textDim : Theme.text)
                            if let d = row.actualDate {
                                Text(HistoryFmt.short(d)).font(.system(size: 12)).foregroundStyle(Theme.textDim)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(row.predictedWeight.map { "\(Fmt.weight($0.rounded())) lb" } ?? "-")
                            .frame(width: 90, alignment: .trailing)
                            .foregroundStyle(Theme.textDim)
                    }
                    .font(.system(size: 15))
                    .frame(minHeight: 30)
                    if row.reps < 12 { Divider().overlay(Theme.cardBorder) }
                }
                Text("Sets over 12 reps don't count toward 1RM. Predicted uses your best est. 1RM.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textDim)
                    .padding(.top, 4)
            }
            .cardStyle()
        }
    }

    private func recordRow(_ title: String, _ value: String?) -> some View {
        HStack {
            Text(title).foregroundStyle(Theme.textDim)
            Spacer()
            Text(value ?? "-").font(.system(size: 16, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.text)
        }
        .font(.system(size: 15))
    }
}

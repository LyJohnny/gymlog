import Charts
import GymCore
import SwiftUI

/// Four progress charts (best est. 1RM, max weight, session volume, best-set reps) with 3M / 1Y / All.
struct ExerciseChartsView: View {
    enum Range: String, CaseIterable { case threeMonths = "3M", year = "1Y", all = "All" }

    let points: [HistoryStats.SessionPoint]
    @State private var range: Range = .threeMonths

    private var visible: [HistoryStats.SessionPoint] {
        let cal = Calendar.current
        let from: Date? = switch range {
        case .threeMonths: cal.date(byAdding: .month, value: -3, to: Date())
        case .year: cal.date(byAdding: .year, value: -1, to: Date())
        case .all: nil
        }
        guard let from else { return points }
        return points.filter { $0.date >= from }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Range", selection: $range) {
                ForEach(Range.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            let data = visible
            if points.isEmpty {
                empty("No sessions yet. Charts appear after you finish a workout with this exercise.")
            } else if data.isEmpty {
                empty("No sessions in this range. Try 1Y or All.")
            } else {
                chart("Best Set (Est. 1RM)", unit: "lb", data.compactMap { p in p.bestOneRM.map { (p.date, $0) } },
                      emptyNote: "Every set had more than 12 reps, so there is no 1RM estimate.")
                chart("Max Weight", unit: "lb", data.map { ($0.date, $0.maxWeight) })
                chart("Session Volume", unit: "lb", data.map { ($0.date, $0.volume) })
                chart("Best Set Reps", unit: "reps", data.map { ($0.date, Double($0.bestSetReps)) })
            }
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(Theme.textDim)
            .frame(maxWidth: .infinity)
            .padding(.top, 40)
    }

    private func chart(_ title: String, unit: String, _ values: [(Date, Double)], emptyNote: String = "") -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
                Spacer()
                if let last = values.last {
                    Text("\(Fmt.weight(last.1.rounded())) \(unit)")
                        .font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.accent)
                }
            }
            if values.isEmpty {
                Text(emptyNote).font(.system(size: 14)).foregroundStyle(Theme.textDim)
            } else {
                Chart(values, id: \.0) { date, value in
                    LineMark(x: .value("Date", date), y: .value(title, value))
                        .foregroundStyle(Theme.accent)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.linear)
                    PointMark(x: .value("Date", date), y: .value(title, value))
                        .foregroundStyle(Theme.accent)
                        .symbolSize(values.count > 60 ? 14 : 30)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine().foregroundStyle(Theme.field)
                        AxisValueLabel(format: range == .threeMonths ? .dateTime.month(.abbreviated).day()
                                                                     : .dateTime.month(.abbreviated).year(.twoDigits))
                            .foregroundStyle(Theme.textDim)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine().foregroundStyle(Theme.field)
                        AxisValueLabel {
                            if let v = value.as(Double.self) { Text(Fmt.weight(v)).foregroundStyle(Theme.textDim) }
                        }
                    }
                }
                .frame(height: 170)
            }
        }
        .cardStyle(padding: 14)
    }
}

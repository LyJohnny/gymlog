import Charts
import GymCore
import SwiftUI

/// Four progress charts (best est. 1RM, max weight, session volume, best-set reps) with 3M / 1Y / All.
struct ExerciseChartsView: View {
    enum Range: String, CaseIterable { case threeMonths = "3M", year = "1Y", all = "All" }

    let points: [HistoryStats.SessionPoint]
    @State private var range: Range = .threeMonths
    @Environment(\.dynamicTypeSize) private var typeSize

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
            if !points.isEmpty { PillPicker(selection: $range, items: Range.allCases.map { ($0, $0.rawValue) }) }

            let data = visible
            if points.isEmpty {
                EmptyStateView(icon: "chart.xyaxis.line", title: "No charts yet",
                               hint: "They appear after you finish a workout with this exercise.")
            } else if data.isEmpty {
                EmptyStateView(icon: "chart.xyaxis.line", title: "No sessions in this range",
                               hint: range == .threeMonths ? "Try 1Y or All." : "Try All.")
            } else {
                chart("Best Set (Est. 1RM)", unit: "lb", data.compactMap { p in p.bestOneRM.map { (p.date, $0) } },
                      emptyNote: "Every set had more than 12 reps, so there is no 1RM estimate.")
                chart("Max Weight", unit: "lb", data.map { ($0.date, $0.maxWeight) })
                chart("Session Volume", unit: "lb", data.map { ($0.date, $0.volume) })
                chart("Best Set Reps", unit: "reps", data.map { ($0.date, Double($0.bestSetReps)) })
            }
        }
    }

    private func chart(_ title: String, unit: String, _ values: [(Date, Double)], emptyNote: String = "") -> some View {
        VStack(alignment: .leading, spacing: 8) {
            AdaptiveStack {
                Text(title).appFont(17, .semibold).foregroundStyle(Theme.text).frame(maxWidth: .infinity, alignment: .leading)
                if let last = values.last {
                    Text("\(Fmt.weight(last.1.rounded())) \(unit)")
                        .appFont(15, .semibold, mono: true).foregroundStyle(Theme.accent)
                }
            }
            if values.isEmpty {
                Text(emptyNote).appFont(14).foregroundStyle(Theme.textDim)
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
                    AxisMarks(values: .automatic(desiredCount: typeSize.isAccessibilitySize ? 2 : 4)) { _ in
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
                // Axis labels stop growing before they run into each other; the value above the chart keeps growing.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(height: 170)
            }
        }
        .cardStyle(padding: 14)
    }
}

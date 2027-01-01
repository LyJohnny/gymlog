import Charts
import GymCore
import SwiftUI

/// Four progress charts (best est. 1RM, max weight, session volume, best-set reps) with 3M / 1Y / All.
struct ExerciseChartsView: View {
    enum Range: String, CaseIterable { case threeMonths = "3M", year = "1Y", all = "All" }

    let points: [HistoryStats.SessionPoint]
    @State private var range: Range = .threeMonths

    init(points: [HistoryStats.SessionPoint]) {
        self.points = points
        #if DEBUG
        // `-gymlogChartRange 3M|1Y|All` (screenshots).
        if let raw = UserDefaults.standard.string(forKey: "gymlogChartRange"), let r = Range(rawValue: raw) {
            _range = State(initialValue: r)
        }
        #endif
    }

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
            if !points.isEmpty { PillPicker(selection: $range.animation(.smooth(duration: 0.4)), items: Range.allCases.map { ($0, $0.rawValue) }) }

            let data = visible
            if points.isEmpty {
                EmptyStateView(icon: "chart.xyaxis.line", title: "No charts yet",
                               hint: "They appear after you finish a workout with this exercise.")
            } else if data.isEmpty {
                EmptyStateView(icon: "chart.xyaxis.line", title: "No sessions in this range",
                               hint: range == .threeMonths ? "Try 1Y or All." : "Try All.")
            } else {
                let u = WeightUnit.current
                ProgressChart(title: "Best Set (Est. 1RM)", unit: u.label, range: range,
                              values: data.compactMap { p in p.bestOneRM.map { (p.date, u.display($0)) } },
                              emptyNote: "Every set had more than 12 reps, so there is no 1RM estimate.")
                ProgressChart(title: "Max Weight", unit: u.label, range: range, values: data.map { ($0.date, u.display($0.maxWeight)) })
                ProgressChart(title: "Session Volume", unit: u.label, range: range, values: data.map { ($0.date, u.display($0.volume)) })
                ProgressChart(title: "Best Set Reps", unit: "reps", range: range, values: data.map { ($0.date, Double($0.bestSetReps)) })
            }
        }
    }
}

/// One chart card. A finger on the chart picks the nearest session: a guide line, that session's dot, and its value and
/// date in the header where the latest value sits. Letting go goes back to the latest.
private struct ProgressChart: View {
    let title: String
    let unit: String
    let range: ExerciseChartsView.Range
    let values: [(Date, Double)]
    var emptyNote = ""

    @State private var touched: Date?
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The session nearest the finger, snapped to a real point.
    private var picked: (Date, Double)? {
        guard let touched else { return nil }
        return values.min { abs($0.0.timeIntervalSince(touched)) < abs($1.0.timeIntervalSince(touched)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if values.isEmpty {
                Text(emptyNote).appFont(14).foregroundStyle(Theme.textDim)
            } else {
                chart
            }
        }
        .cardStyle(padding: 14)
        #if DEBUG
        .onAppear {
            // `-gymlogChartScrub 2026-11-20` holds a finger there on the first chart (screenshots).
            if title.hasPrefix("Best Set ("), let raw = UserDefaults.standard.string(forKey: "gymlogChartScrub") {
                touched = ISO8601DateFormatter().date(from: raw + "T12:00:00Z")
            }
        }
        #endif
    }

    private var header: some View {
        AdaptiveStack {
            Text(title).sectionTitle().frame(maxWidth: .infinity, alignment: .leading)
            if let shown = picked ?? values.last {
                VStack(alignment: .trailing, spacing: 1) {
                    Text("\(Fmt.weight(shown.1.rounded())) \(unit)")
                        .appFont(15, .semibold, mono: true).foregroundStyle(Theme.text)
                    Text(picked == nil ? "Latest" : shown.0.formatted(.dateTime.month(.abbreviated).day().year()))
                        .appFont(12).foregroundStyle(Theme.textDim)
                }
                .contentTransition(.numericText())
            }
        }
    }

    private var chart: some View {
        let picked = picked
        return Chart {
            ForEach(values, id: \.0) { date, value in
                LineMark(x: .value("Date", date), y: .value(title, value))
                    .foregroundStyle(Theme.tabAccent.opacity(picked == nil ? 1 : 0.45))
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.linear)
                PointMark(x: .value("Date", date), y: .value(title, value))
                    .foregroundStyle(Theme.tabAccent.opacity(picked == nil ? 1 : 0.45))
                    .symbolSize(values.count > 60 ? 14 : 30)
            }
            if let picked {
                RuleMark(x: .value("Date", picked.0))
                    .foregroundStyle(Theme.textDim.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Date", picked.0), y: .value(title, picked.1))
                    .foregroundStyle(Theme.tabAccent)
                    .symbolSize(110)
            }
        }
        .chartXSelection(value: $touched)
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
        .sensoryFeedback(.selection, trigger: picked?.0)
    }
}

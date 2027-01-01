import Charts
import GymCore
import SwiftUI

/// A year as pages: swipe, or tap the left or right edge.
struct RecapYearStory: View {
    let recap: Recap
    let now: Date
    @State private var page = 0
    @State private var width: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Page: Hashable { case days, volume, body, gains, rhythm, summary }

    /// No gains page in a year where no lift has enough sessions.
    private var pages: [Page] { [.days, .volume, .body] + (s.gains.isEmpty ? [] : [.gains]) + [.rhythm, .summary] }
    private var s: PeriodSummary { recap.current }
    /// "2025", or "By this point in 2025" while the year runs.
    private var before: String {
        let year = s.period.previous().title(now: now)
        return s.period.isRunning(now: now) ? "By this point in \(year)" : "In \(year)"
    }

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(Array(pages.enumerated()), id: \.offset) { i, p in
                    ScrollView {
                        content(p)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(Theme.margin)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { point in
                if point.x < width * 0.25 { go(-1) } else if point.x > width * 0.75 { go(1) }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            dots
        }
        #if DEBUG
        .onAppear { page = min(RecapDebug.page, pages.count - 1) }
        #endif
    }

    private func go(_ step: Int) {
        guard pages.indices.contains(page + step) else { return }
        Haptics.selection()
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) { page += step }
    }

    private var dots: some View {
        HStack(spacing: 8) {
            ForEach(pages.indices, id: \.self) { i in
                Circle().fill(i == page ? AnyShapeStyle(Theme.tabAccent) : AnyShapeStyle(Theme.barIdle)).frame(width: 8, height: 8)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .accessibilityElement()
        .accessibilityLabel("Page")
        .accessibilityValue("\(page + 1) of \(pages.count)")
        .accessibilityAdjustableAction { go($0 == .increment ? 1 : -1) }
        .accessibilityIdentifier("recapPage")
    }

    @ViewBuilder private func content(_ page: Page) -> some View {
        switch page {
        case .days: daysPage
        case .volume: volumePage
        case .body: bodyPage
        case .gains: gainsPage
        case .rhythm: rhythmPage
        case .summary:
            VStack(spacing: 16) {
                RecapSummaryCard(recap: recap, now: now).dynamicTypeSize(...DynamicTypeSize.xxLarge)
                RecapShareButton(recap: recap, now: now)
            }
        }
    }

    private func title(_ text: String, _ sub: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text).screenTitle().fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("recapPageTitle")
            if let sub { Text(sub).appFont(17).foregroundStyle(Theme.textDim).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private var daysPage: some View {
        VStack(alignment: .leading, spacing: 32) {
            VStack(alignment: .leading, spacing: 8) {
                RecapLead(recap: recap, now: now)
                if let p = recap.previous {
                    Text("\(before): \(p.totals.gymDays)").appFont(17).foregroundStyle(Theme.textDim)
                }
            }
            YearDots(period: s.period, trained: s.trainedDays, now: now)
        }
    }

    private var volumePage: some View {
        let months = zip(s.period.bucketIntervals(), s.buckets).map { (start: $0.start, volume: $1.volume) }
        let most = months.max { $0.volume < $1.volume }
        return VStack(alignment: .leading, spacing: 32) {
            title("\(ProfileView.shortVolume(s.totals.volume)) lifted",
                  recap.previous.map { "\(before): \(ProfileView.shortVolume($0.totals.volume))" })
            Chart(months, id: \.start) { m in
                BarMark(x: .value("Month", RecapText.format(m.start, "MMM")), y: .value("Volume", m.volume), width: .ratio(0.64))
                    .foregroundStyle(Theme.barFill)
                    .cornerRadius(4)
                    .accessibilityLabel(RecapText.format(m.start, "MMMM"))
                    .accessibilityValue(RecapText.pounds(m.volume))
            }
            .chartXAxis {
                AxisMarks { value in
                    AxisValueLabel { Text((value.as(String.self) ?? "").prefix(1)).foregroundStyle(Theme.textDim) }
                }
            }
            .chartYAxis(.hidden)
            .frame(height: 240)
            .dynamicTypeSize(...DynamicTypeSize.xLarge) // twelve letters side by side
            .accessibilityIdentifier("recapVolumeChart")
            VStack(spacing: 8) {
                if let most, most.volume > 0 {
                    RecapRow(title: "Biggest month", sub: RecapText.format(most.start, "MMMM"), value: RecapText.pounds(most.volume))
                }
                RecapRow(title: "Sets", value: Fmt.weight(Double(s.totals.sets)))
                RecapRow(title: "Time trained", value: Fmt.duration(s.activeTime))
            }
        }
    }

    private var bodyPage: some View {
        VStack(alignment: .leading, spacing: 32) {
            title("Where the work went")
            RecapBodyMap(recap: recap, versus: RecapText.versus(s.period, now: now), showsShare: true)
            if let top = s.topExercises.first {
                RecapRow(title: "Most trained exercise", sub: top.name, value: "\(Fmt.weight(Double(top.sets))) sets")
            }
        }
    }

    private var gainsPage: some View {
        VStack(alignment: .leading, spacing: 32) {
            title("Biggest gains", "Your heaviest set in your first sessions, then in your last, one-off heavy days left out. The line: heaviest weight each time.")
            ForEach(s.gains.prefix(3)) { LiftTrendRow(lift: $0) }
        }
    }

    private var rhythmPage: some View {
        VStack(alignment: .leading, spacing: 32) {
            title("Your rhythm")
            VStack(alignment: .leading, spacing: 24) {
                if let day = s.busiestWeekday { fact("Busiest day", ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][day - 1]) }
                if let hour = s.usualStartHour {
                    // "5–6 PM ET": the hour is read where each workout was done, so say which clock.
                    fact("Usual time", ProfileView.hourRange(hour) + (s.usualStartZone.map { " " + ProfileStats.zoneLabel($0) } ?? ""))
                }
                fact("Longest run", s.longestWeekRun == 1 ? "1 week" : "\(s.longestWeekRun) weeks in a row")
                if s.longestBreakDays > 0 { fact("Longest break", HistoryFmt.plural(s.longestBreakDays, "day")) }
            }
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).appFont(17).foregroundStyle(Theme.textDim)
            Text(value).appFont(24, .semibold).tracking(-0.4).foregroundStyle(Theme.text)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Every day of the year as a dot, a row per month; gym days are blue.
private struct YearDots: View {
    @Environment(\.accentPalette) private var palette
    let period: RecapPeriod
    let trained: [Date]
    let now: Date

    var body: some View {
        let cal = Stats.calendar
        let gym = Set(trained)
        VStack(spacing: 8) {
            ForEach(period.bucketIntervals(), id: \.start) { month in
                let count = cal.dateComponents([.day], from: month.start, to: month.end).day ?? 30
                HStack(spacing: 8) {
                    Text(RecapText.format(month.start, "MMM")).appFont(13).foregroundStyle(Theme.textDim)
                        .frame(width: 32, alignment: .leading)
                    Canvas { context, size in
                        let step = size.width / 31, side = min(step - 2, size.height)
                        for d in 0..<count {
                            guard let day = cal.date(byAdding: .day, value: d, to: month.start) else { continue }
                            let rect = CGRect(x: Double(d) * step, y: (size.height - side) / 2, width: side, height: side)
                            let color = gym.contains(day) ? palette.accent : day > now ? Theme.card : Theme.field
                            context.fill(Path(ellipseIn: rect), with: .color(color))
                        }
                    }
                    .frame(height: 16)
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.large) // fixed label column
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Gym days by month")
        .accessibilityValue(period.bucketIntervals().map { m in
            "\(RecapText.format(m.start, "MMMM")) \(trained.filter { $0 >= m.start && $0 < m.end }.count)"
        }.joined(separator: ", "))
    }
}

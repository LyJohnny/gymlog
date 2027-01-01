import Charts
import GymCore
import SwiftUI

/// The one number a recap leads with: "6 gym days".
struct RecapLead: View {
    let recap: Recap
    let now: Date
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let days = recap.current.totals.gymDays
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                                                  : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        layout {
            RecapHero(number: days)
            Text(RecapText.days(days)).sectionTitle()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(RecapStats.headline(recap, now: now))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("recapHeadline")
    }
}

/// `heroFigure` without the equal-width digits: it stands alone, and "113" would start with a gap.
struct RecapHero: View {
    let number: Int
    var body: some View {
        Text("\(number)").appFont(56, .bold).tracking(-1.1).foregroundStyle(Theme.text).heroNumber()
    }
}

/// A titled group on a card.
struct RecapGroup<Content: View>: View {
    let title: String
    var note: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).sectionTitle()
                if let note { Text(note).rowSub() }
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}

/// "Volume" with a quiet second line, the value at the end (underneath at accessibility text sizes).
struct RecapRow: View {
    let title: String
    var sub: String?
    let value: String
    /// The row is about a thing in a list (an exercise): its name leads and the value is the quiet part.
    var nameLeads = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                                  : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 16))
        layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).rowTitle().foregroundStyle(nameLeads ? Theme.text : Theme.textDim)
                if let sub { Text(sub).rowSub() }
            }
            .fixedSize(horizontal: false, vertical: true)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Text(value).appFont(17, nameLeads ? .regular : .medium, mono: true).foregroundStyle(nameLeads ? Theme.textDim : Theme.text)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The days of a week or month, Monday first: a blue dot for each gym day.
struct RecapDays: View {
    let period: RecapPeriod
    let trained: [Date]
    let now: Date

    var body: some View {
        let cal = Stats.calendar
        let count = cal.dateComponents([.day], from: period.interval.start, to: period.interval.end).day ?? 7
        let lead = (cal.component(.weekday, from: period.interval.start) + 5) % 7
        let days = (0..<count).compactMap { cal.date(byAdding: .day, value: $0, to: period.interval.start) }
        let gym = Set(trained)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 8) {
            ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, letter in
                Text(letter).appFont(13, .medium).foregroundStyle(Theme.textDim)
            }
            ForEach(0..<lead, id: \.self) { _ in Color.clear.frame(height: 32) }
            ForEach(days, id: \.self) { day in
                let on = gym.contains(day)
                Text("\(cal.component(.day, from: day))")
                    .appFont(15, on ? .semibold : .regular, mono: true)
                    .foregroundStyle(on ? Theme.onAccent : Theme.textDim)
                    .opacity(day > now ? 0.5 : 1)
                    .frame(width: 32, height: 32)
                    .background(on ? AnyShapeStyle(Theme.tabAccent) : AnyShapeStyle(Color.clear), in: Circle())
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge) // seven columns: the words above say the same at any size
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Gym days: " + trained.map { RecapText.format($0, "EEEE, MMM d") }.joined(separator: "; "))
        .accessibilityIdentifier("recapDays")
    }
}

/// The front and back figure, each muscle brighter the more of the period's sets it got.
struct RecapFigure: View {
    let scores: [MuscleRegion: Double]
    var size = CGSize(width: 296, height: 240)
    @Environment(\.accentPalette) private var palette

    var body: some View {
        MuscleFigureImage(fills: Self.fills(scores, palette: palette), spacing: 32, size: size)
            .frame(maxWidth: .infinity)
    }

    /// From the dim accent of the app's lowest tier to the accent, by share of the most trained muscle. Untrained regions
    /// are left out, so the diagram draws them neutral.
    static func fills(_ scores: [MuscleRegion: Double], palette: AccentPalette) -> [MuscleRegion: Color] {
        guard let most = scores.values.max(), most > 0 else { return [:] }
        func mix(_ low: Double, _ high: Double, _ t: Double) -> Double { (low + (high - low) * t) / 255 }
        return scores.compactMapValues { score in
            guard score > 0 else { return nil }
            let t = pow(score / most, 1.3) // spreads the middle: most muscles sit near half of the top one
            let (low, high) = (palette.heat1Hex, palette.accentHex)
            func c(_ v: UInt32, _ shift: UInt32) -> Double { Double((v >> shift) & 0xFF) }
            return Color(red: mix(c(low, 16), c(high, 16), t), green: mix(c(low, 8), c(high, 8), t), blue: mix(c(low, 0), c(high, 0), t))
        }
    }
}

/// The body map: figure, one plain line, body parts ranked by sets.
struct RecapBodyMap: View {
    let recap: Recap
    /// "vs October"; nil hides the change per body part.
    var versus: String?
    /// Percent of all sets instead of the count (year).
    var showsShare = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let s = recap.current
        VStack(alignment: .leading, spacing: 24) {
            RecapFigure(scores: s.muscleScores)
                .accessibilityElement()
                .accessibilityAddTraits(.isImage)
                .accessibilityLabel("Body map. \(RecapText.coverage(s.bodyParts))")
                .accessibilityValue("Muscles, helpers counted half: " + MuscleDiagram.spoken(scores: s.muscleScores))
                .accessibilityIdentifier("recapBodyMap")
            VStack(alignment: .leading, spacing: 4) {
                Text(RecapText.coverage(s.bodyParts)).rowTitle().foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("recapCoverage")
                Text("Brighter = more sets. Helper muscles count half.").captionText()
            }
            VStack(alignment: .leading, spacing: 16) {
                if let versus, recap.previous != nil { Text("Sets, \(versus)").captionText() }
                ForEach(s.bodyParts) { row($0) }
            }
        }
    }

    private func row(_ part: BodyPartCount) -> some View {
        let all = recap.current.bodyParts
        let most = max(1, all.first?.sets ?? 1), total = max(1, all.reduce(0) { $0 + $1.sets })
        let value = showsShare ? "\(Int((Double(part.sets) / Double(total) * 100).rounded()))%" : HistoryFmt.plural(part.sets, "set")
        let before = versus == nil ? nil : recap.previous.map { p in p.bodyParts.first { $0.bodyPart == part.bodyPart }?.sets ?? 0 }
        let change = before.map { RecapText.change(Double(part.sets - $0), "") }
        return VStack(alignment: .leading, spacing: 8) {
            Group {
                if !typeSize.isAccessibilitySize {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        name(part)
                        Spacer(minLength: 8)
                        if let change { Text(change).rowSub().monospacedDigit() }
                        count(value).frame(minWidth: 64, alignment: .trailing)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        name(part)
                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            count(value)
                            if let change { Text(change).rowSub() }
                        }
                    }
                }
            }
            .lineLimit(1)
            GeometryReader { geo in
                Capsule().fill(Theme.field)
                Capsule().fill(Theme.tabAccent).frame(width: geo.size.width * Double(part.sets) / Double(most))
            }
            .frame(height: 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(part.bodyPart.displayName)
        .accessibilityValue([value, change.map { "\($0) \(versus ?? "")" }].compactMap { $0 }.joined(separator: ", "))
    }

    private func name(_ part: BodyPartCount) -> some View {
        Text(part.bodyPart.displayName).rowTitle().foregroundStyle(part.sets == 0 ? Theme.textDim : Theme.text)
    }

    private func count(_ text: String) -> some View {
        Text(text).appFont(15, mono: true).foregroundStyle(Theme.textDim)
    }
}

/// One lift: "45 lb × 12 → 60 lb × 12" over the line of the heaviest weight of each session.
struct LiftTrendRow: View {
    let lift: LiftChange
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // A long history says enough by its line; a short one says how short it is.
        let note = RecapText.gain(lift) + (lift.sessions < 10 ? " · \(HistoryFmt.plural(lift.sessions, "session"))" : "")
        // One line when it fits: "115 lb × 15 → 120 lb × 14      +5 lb".
        let stacked = typeSize.isAccessibilitySize || note.count > 20
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                             : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(lift.name).rowTitle().foregroundStyle(Theme.textDim)
                layout {
                    Text(RecapText.sets(lift)).appFont(17, .medium, mono: true).foregroundStyle(Theme.text)
                    if !stacked { Spacer(minLength: 0) }
                    Text(note).rowSub()
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            chart
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lift.name)
        .accessibilityValue("From \(lift.from.reps) reps at \(Fmt.weight(lb: lift.from.weight)) \(WeightUnit.current.spoken) to \(lift.to.reps) reps at "
                            + "\(Fmt.weight(lb: lift.to.weight)) \(WeightUnit.current.spoken). \(note)")
        .accessibilityIdentifier("liftTrend")
    }

    private var chart: some View {
        let all = lift.points.map(\.weight), low = all.min() ?? 0, high = max(all.max() ?? 1, low + 1)
        return Chart {
            ForEach(lift.points) { p in
                LineMark(x: .value("Date", p.date), y: .value("Heaviest weight", p.weight))
                    .foregroundStyle(Theme.tabAccent)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            ForEach([lift.points.first, lift.points.last].compactMap { $0 }) { p in
                PointMark(x: .value("Date", p.date), y: .value("Heaviest weight", p.weight))
                    .foregroundStyle(Theme.tabAccent)
                    .symbolSize(40)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: low...high, range: .plotDimension(padding: 6))
        .chartXScale(range: .plotDimension(padding: 6))
        .frame(height: 56)
    }
}

/// The sets that were his heaviest weight or best set so far, newest first.
struct RecapRecords: View {
    let records: [RecentPR]
    private static let shown = 5

    var body: some View {
        RecapGroup(title: records.count == 1 ? "1 record" : "\(records.count) records") {
            VStack(spacing: 16) {
                ForEach(records.prefix(Self.shown)) { pr in
                    RecapRow(title: pr.exerciseName,
                             sub: "\(pr.kinds.contains("Weight") ? "Heaviest weight" : "Best set") · \(RecapText.format(pr.date, "MMM d"))",
                             value: Fmt.set(weight: pr.weight, reps: pr.reps).timesSign, nameLeads: true)
                }
                if records.count > Self.shown {
                    Text("And \(records.count - Self.shown) more").rowSub().frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

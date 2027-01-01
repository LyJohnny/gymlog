import GymCore
import SwiftData
import SwiftUI

/// Week, month and year recaps. A sheet, like Settings: on a pushed screen a rightward swipe means "back", here it means
/// "the period before".
struct RecapView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    private let store = RecapStore.shared
    @State private var now = RecapClock.now()
    @State private var kind = RecapKind.week
    @State private var shown = RecapPeriod.containing(RecapClock.now(), kind: .week)
    /// The day that stays in view when the kind changes.
    @State private var anchor = RecapClock.now()
    /// Every period from the first workout to now, oldest first.
    @State private var periods: [RecapPeriod] = []

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    PillPicker(selection: Binding { kind } set: { switchTo($0) },
                               items: [(.week, "Week"), (.month, "Month"), (.year, "Year")])
                    periodRow
                }
                .padding(.horizontal, Theme.margin)
                pages
            }
            .background(Theme.bg)
            .navigationTitle("Recap")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { SheetCloseItem { dismiss() } }
        }
        .presentationBackground(Theme.bg)
        .onAppear(perform: open)
    }

    private var periodRow: some View {
        HStack(spacing: 0) {
            Text(shown.title(now: now))
                .appFont(30, .bold).tracking(-0.7).foregroundStyle(Theme.text)
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.6)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("recapPeriod")
            Spacer(minLength: 8)
            arrow("chevron.left", "Previous \(kind.rawValue)", "recapPrevious", -1)
            arrow("chevron.right", "Next \(kind.rawValue)", "recapNext", 1)
        }
        .frame(minHeight: 44)
    }

    private func arrow(_ icon: String, _ label: String, _ id: String, _ step: Int) -> some View {
        let target = neighbour(step)
        return Button {
            guard let target else { return }
            Haptics.selection()
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) { show(target) }
        } label: {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.text)
                .opacity(target == nil ? 0.25 : 1)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .disabled(target == nil)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private var pages: some View {
        if kind == .year {
            // Sideways swipes belong to the story's pages here; the arrows change the year.
            RecapPeriodPage(period: shown, now: now, jump: jump).id(shown)
        } else {
            // Not a page-style TabView: with 145 weeks it lands on the first one when told to jump.
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(periods, id: \.self) { period in
                        RecapPeriodPage(period: period, now: now, jump: jump).containerRelativeFrame(.horizontal)
                            .accessibilityHidden(period != shown) // the neighbours are built ahead
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: Binding { shown } set: { if let period = $0 { show(period) } })
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: .bottom)
            .id(kind)
        }
    }

    // MARK: Moving

    private func open() {
        guard periods.isEmpty else { return }
        now = RecapClock.now()
        store.prepare(context, now: now)
        anchor = now
        #if DEBUG
        if let kind = RecapDebug.kind {
            self.kind = kind
            anchor = RecapClock.debugDate("gymlogRecapDate") ?? now
        }
        #endif
        fill()
    }

    private func switchTo(_ new: RecapKind) {
        kind = new
        fill()
    }

    private func fill() {
        var period = RecapPeriod.containing(now, kind: kind)
        var all = [period]
        while let first = store.first, first < period.interval.start {
            period = period.previous()
            all.append(period)
        }
        periods = all.reversed()
        shown = .containing(max(anchor, periods[0].interval.start), kind: kind)
    }

    private func neighbour(_ step: Int) -> RecapPeriod? {
        guard let i = periods.firstIndex(of: shown), periods.indices.contains(i + step) else { return nil }
        return periods[i + step]
    }

    private func show(_ period: RecapPeriod) {
        guard period != shown else { return }
        shown = period
        // The day carried over to the other kinds: a week's middle (its month is the one most of it is in), otherwise the
        // period's last day so far.
        let i = period.interval
        anchor = min(now, period.kind == .week ? i.start.addingTimeInterval(i.duration / 2) : i.end.addingTimeInterval(-3600))
    }

    private func jump(_ period: RecapPeriod) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) { show(period) }
    }
}

/// One period: loading, failed, empty or its recap.
private struct RecapPeriodPage: View {
    let period: RecapPeriod
    let now: Date
    let jump: (RecapPeriod) -> Void
    private let store = RecapStore.shared
    @Environment(\.modelContext) private var context

    var body: some View {
        Group {
            switch store.entries[period] {
            case .loaded(let recap):
                if recap.current.isEmpty {
                    empty(recap)
                } else if period.kind == .year {
                    RecapYearStory(recap: recap, now: now)
                } else {
                    ScrollView { RecapPeriodContent(recap: recap, now: now) }
                }
            case .failed: failed
            case nil: loading
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: store.version) { await store.load(period, container: context.container, now: now) }
    }

    /// The shape of what comes, so nothing jumps.
    private var loading: some View {
        VStack(alignment: .leading, spacing: 32) {
            block(8).frame(width: 160, height: 56)
            block(Theme.cornerRadius).frame(height: period.kind == .week ? 64 : 240)
            block(Theme.cornerRadius)
        }
        .padding(Theme.margin)
        .accessibilityElement()
        .accessibilityLabel("Loading recap")
    }

    private func block(_ radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.card)
    }

    private var failed: some View {
        message("Couldn’t load this recap. Your workouts are safe.") {
            Button("Retry") { Task { await store.retry(period, container: context.container, now: now) } }
                .buttonStyle(.primary)
                .accessibilityIdentifier("recapRetry")
        }
    }

    private func empty(_ recap: Recap) -> some View {
        message(RecapStats.headline(recap, now: now)) {
            if let last = recap.lastActive {
                Button { jump(last) } label: { Text(RecapText.jump(last, now: now)).multilineTextAlignment(.center) }
                    .buttonStyle(.primary)
                    .accessibilityIdentifier("recapJump")
            }
        }
    }

    private func message(_ text: String, @ViewBuilder button: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                Text(text).appFont(20, .medium).foregroundStyle(Theme.text).lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("recapMessage")
                button()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin)
            .padding(.vertical, 32)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// A week or month with workouts in it.
private struct RecapPeriodContent: View {
    let recap: Recap
    let now: Date

    var body: some View {
        let s = recap.current, previous = recap.previous
        let versus = RecapText.versus(s.period, now: now)
        let isMonth = s.period.kind == .month
        VStack(alignment: .leading, spacing: Metric.groupGap) {
            VStack(alignment: .leading, spacing: 16) {
                RecapLead(recap: recap, now: now)
                RecapDays(period: s.period, trained: s.trainedDays, now: now)
            }
            RecapGroup(title: "Body map") {
                RecapBodyMap(recap: recap, versus: isMonth ? versus : nil)
            }
            RecapGroup(title: "Totals") {
                VStack(spacing: 8) {
                    RecapRow(title: "Volume",
                             sub: previous.map { "\(RecapText.change(WeightUnit.current.display(s.totals.volume - $0.totals.volume), WeightUnit.current.label)) \(versus)" },
                             value: RecapText.pounds(s.totals.volume))
                    RecapRow(title: "Sets", value: Fmt.weight(Double(s.totals.sets)))
                    RecapRow(title: "Time trained", value: Fmt.duration(s.activeTime))
                }
            }
            if !s.gains.isEmpty {
                RecapGroup(title: "Getting stronger", note: "Your heaviest set in your first sessions, then in your last. The line: heaviest weight each time.") {
                    VStack(spacing: 24) { ForEach(s.gains.prefix(3)) { LiftTrendRow(lift: $0) } }
                }
            }
            if isMonth {
                RecapGroup(title: "Top exercises") {
                    VStack(spacing: 16) {
                        ForEach(s.topExercises.prefix(3)) {
                            RecapRow(title: $0.name, sub: HistoryFmt.plural($0.sessions, "session"), value: HistoryFmt.plural($0.sets, "set"),
                                     nameLeads: true)
                        }
                    }
                }
            }
            if !s.records.isEmpty { RecapRecords(records: s.records) }
            if isMonth { RecapShareButton(recap: recap, now: now, kind: .tint) }
        }
        .padding(Theme.margin)
        .padding(.bottom, 32)
    }
}

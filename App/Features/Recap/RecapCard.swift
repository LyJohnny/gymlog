import GymCore
import SwiftData
import SwiftUI

/// Top of Profile: the newest week with workouts, seven dots, tap for the recaps.
struct RecapCard: View {
    let open: () -> Void
    private let store = RecapStore.shared
    @Environment(\.modelContext) private var context

    var body: some View {
        let now = RecapClock.now()
        let week = store.newest.map { RecapPeriod.containing($0, kind: .week) }
        let recap: Recap? = if let week, case .loaded(let recap) = store.entries[week] { recap } else { nil }
        Button(action: open) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Recap").rowSub()
                        // The words keep their line while the numbers load.
                        Text(recap.map { RecapStats.headline($0, now: now) } ?? "Week, month and year")
                            .sectionTitle().multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    RowChevron()
                }
                dots(week, trained: Set(recap?.current.trainedDays ?? []))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .cardStyle()
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Recap")
        .accessibilityValue(recap.map { RecapStats.headline($0, now: now) } ?? "")
        .accessibilityIdentifier("recapCard")
        .task(id: store.version) {
            let now = RecapClock.now()
            store.prepare(context, now: now)
            if let newest = store.newest {
                await store.load(.containing(newest, kind: .week), container: context.container, now: now)
            }
        }
    }

    private func dots(_ week: RecapPeriod?, trained: Set<Date>) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                let day = week.flatMap { Stats.calendar.date(byAdding: .day, value: i, to: $0.interval.start) }
                VStack(spacing: 8) {
                    Circle().fill(day.map(trained.contains) == true ? AnyShapeStyle(Theme.tabAccent) : AnyShapeStyle(Theme.barIdle)).frame(width: 12, height: 12)
                    Text(["M", "T", "W", "T", "F", "S", "S"][i]).appFont(13).foregroundStyle(Theme.textDim)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

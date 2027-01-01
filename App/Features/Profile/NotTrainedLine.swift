import GymCore
import SwiftData
import SwiftUI

/// "Not trained in 10+ days: chest, back" at the top of Start. Nothing when every main body part was trained lately,
/// or the history is too new to say. Logic in `ProfileInsights.notTrained`.
struct NotTrainedLine: View {
    private static let days = 10
    @Query private var recent: [Workout]
    @Query private var first: [Workout]

    init(now: Date = RecapClock.now()) {
        let cal = Stats.calendar
        let start = cal.date(byAdding: .day, value: -(Self.days - 1), to: cal.startOfDay(for: now)) ?? now
        _recent = Query(filter: #Predicate<Workout> { $0.endedAt != nil && $0.startedAt >= start })
        var oldest = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil }, sortBy: [SortDescriptor(\.startedAt)])
        oldest.fetchLimit = 1
        _first = Query(oldest)
    }

    var body: some View {
        let parts = ProfileInsights.notTrained(recent, firstWorkout: first.first?.startedAt, days: Self.days,
                                               now: RecapClock.now())
        if let text = ProfileInsights.notTrainedText(parts, days: Self.days) {
            Label(text, systemImage: "exclamationmark.circle")
                .font(.subheadline)
                .foregroundStyle(Theme.textDim)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("notTrained")
        }
    }
}

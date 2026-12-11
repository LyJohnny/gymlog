import GymCore
import SwiftData
import SwiftUI

/// "Tue, Nov 24 · 4 workouts · 16 sets · 52 min". Stats are computed only when the row is on screen.
struct DayHeader: View {
    let workouts: [Workout]

    var body: some View {
        let s = HistoryWeeks.daySummary(workouts)
        let date = Text(HistoryFmt.dayHeader(workouts.first?.startedAt ?? Date())).foregroundStyle(Theme.text)
        Text("\(date) · \(HistoryFmt.plural(s.workouts, "workout")) · \(HistoryFmt.plural(s.sets, "set")) · \(Fmt.duration(s.duration))")
            .appFont(13, .semibold)
            .foregroundStyle(Theme.textDim)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 10)
            .accessibilityAddTraits(.isHeader)
    }
}

/// History card: name, date, duration / volume / PRs in thirds, then "4 × Face Pull (Cable)" | "40 lb × 11" in halves
/// (geometry measured from the reference History screen).
/// `underDayHeader`: the History list already names the day above the card, so the card shows the start time instead
/// (VoiceOver still reads the full date, as the card is read on its own).
struct WorkoutCard: View {
    let workout: Workout
    var underDayHeader = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let entries = workout.sortedEntries
        // Accessibility text sizes: duration / volume / PRs stack instead of clipping in thirds.
        let stats = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                                 : AnyLayout(HStackLayout(spacing: 0))
        VStack(alignment: .leading, spacing: 0) {
            Text(workout.name)
                .appFont(17, .semibold)
                .foregroundStyle(Theme.text)
                .lineLimit(2)
                .padding(.trailing, 44)
            Text(underDayHeader ? HistoryFmt.time(workout.startedAt) : HistoryFmt.cardDate(workout.startedAt))
                .appFont(15)
                .foregroundStyle(Theme.textDim)
                .padding(.top, 4)
                .accessibilityLabel(underDayHeader ? "\(HistoryFmt.cardDate(workout.startedAt)) at \(HistoryFmt.time(workout.startedAt))"
                                                   : HistoryFmt.cardDate(workout.startedAt))
            stats {
                Label(Fmt.duration(workout.duration()), systemImage: "clock.fill")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Label("\(Fmt.weight(Stats.volume(workout))) lb", systemImage: "scalemass.fill")
                    .frame(maxWidth: .infinity, alignment: .leading)
                let prs = Stats.prCount(workout)
                // No records: say nothing. The empty third keeps duration and volume in the same columns on every card.
                if prs > 0 {
                    Label(HistoryFmt.plural(prs, "PR"), systemImage: "trophy.fill")
                        .foregroundStyle(Theme.gold)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if !typeSize.isAccessibilitySize {
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                }
            }
            .appFont(14, mono: true)
            .foregroundStyle(Theme.textDim)
            .labelStyle(TightLabelStyle())
            .lineLimit(1)
            .padding(.top, 10)

            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                GridRow {
                    Text("Exercise").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Best Set").frame(maxWidth: .infinity, alignment: .leading)
                }
                .appFont(13, .semibold)
                .foregroundStyle(Theme.textDim)
                ForEach(entries) { entry in
                    GridRow {
                        Text("\(entry.sets.filter(\.isCompleted).count) x \(entry.exercise?.name ?? "Deleted exercise")".timesSign)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text((Stats.bestSet(entry.sets).map { Fmt.set(weight: $0.weight, reps: $0.reps) } ?? "-").timesSign)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .appFont(15, mono: true)
                    .foregroundStyle(Theme.text)
                    // Long names wrap instead of cutting off "(Machine)" (no limit at accessibility sizes).
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                }
            }
            .padding(.top, 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle(padding: 16)
    }
}

struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) { configuration.icon.appFont(13); configuration.title }
    }
}

/// The "..." chip on a history card: Edit, Save as template, Delete (confirm).
struct WorkoutMenu: View {
    let workout: Workout
    var onEdit: () -> Void
    var onDeleted: () -> Void = {}
    @Environment(\.modelContext) private var context
    @State private var confirmDelete = false
    @State private var savedTemplate = false

    var body: some View {
        Menu {
            Button("Edit", systemImage: "pencil", action: onEdit)
            Button("Save as Template", systemImage: "square.on.square") {
                HistoryActions.saveAsTemplate(workout, context: context)
                savedTemplate = true
            }
            Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
        } label: {
            ChipLabel().frame(width: 44, height: 44)
        }
        .accessibilityLabel("Workout options")
        .accessibilityIdentifier("historyCardMenu")
        .confirmationDialog("Delete this workout?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Workout", role: .destructive) {
                HistoryActions.delete(workout, context: context)
                onDeleted()
            }
        } message: {
            Text("\(workout.name) on \(HistoryFmt.cardDate(workout.startedAt)) will be removed. This can't be undone.")
        }
        .alert("Saved as template", isPresented: $savedTemplate) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("\"\(workout.name)\" is now in your templates on Start.")
        }
    }
}

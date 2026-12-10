import GymCore
import SwiftData
import SwiftUI

/// "Tue, Nov 24 - 5 exercises - 52 min - 9,340 lb". Stats are computed only when the row is on screen.
struct DayHeader: View {
    let workouts: [Workout]

    var body: some View {
        let day = Stats.gymDays(workouts).first
        HStack(spacing: 6) {
            Text(HistoryFmt.dayHeader(workouts.first?.startedAt ?? Date()))
                .foregroundStyle(Theme.text)
            if let day {
                Text("·")
                Text(HistoryFmt.plural(day.exerciseCount, "exercise"))
                Text("·")
                Text(Fmt.duration(day.duration))
                Text("·")
                Text("\(Fmt.weight(day.volume)) lb")
            }
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(Theme.textDim)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 10)
    }
}

/// History card: name, date, duration / volume / PRs in thirds, then "4 × Face Pull (Cable)" | "40 lb × 11" in halves
/// (geometry measured from Strong's History screen).
struct WorkoutCard: View {
    let workout: Workout

    var body: some View {
        let entries = workout.sortedEntries
        VStack(alignment: .leading, spacing: 0) {
            Text(workout.name)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(2)
                .padding(.trailing, 44)
            Text(HistoryFmt.cardDate(workout.startedAt))
                .font(.system(size: 16))
                .foregroundStyle(Theme.textDim)
                .padding(.top, 8)
            HStack(spacing: 0) {
                Label(Fmt.duration(workout.duration()), systemImage: "clock.fill")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Label("\(Fmt.weight(Stats.volume(workout))) lb", systemImage: "scalemass.fill")
                    .frame(maxWidth: .infinity, alignment: .leading)
                let prs = Stats.prCount(workout)
                Label(HistoryFmt.plural(prs, "PR"), systemImage: "trophy.fill")
                    .foregroundStyle(prs > 0 ? Color(hex: 0xFFC233) : Theme.textDim)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 16))
            .foregroundStyle(Theme.textDim)
            .labelStyle(TightLabelStyle())
            .lineLimit(1)
            .padding(.top, 8)

            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                GridRow {
                    Text("Exercise").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Best Set").frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.text)
                ForEach(entries) { entry in
                    GridRow {
                        Text("\(entry.sets.filter(\.isCompleted).count) x \(entry.exercise?.name ?? "Deleted exercise")".timesSign)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text((Stats.bestSet(entry.sets).map { Fmt.set(weight: $0.weight, reps: $0.reps) } ?? "-").timesSign)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.textDim)
                    .lineLimit(1)
                }
            }
            .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.cardBorder, lineWidth: 1))
    }
}

struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon.font(.system(size: 15)); configuration.title }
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
            Text("\"\(workout.name)\" is now in My Templates.")
        }
    }
}

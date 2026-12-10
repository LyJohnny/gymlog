import GymCore
import SwiftUI

/// After Finish: stars, "Great Job!", nth workout, a history-style card and the PR list. Asks to update the template
/// when values changed and the "always update" setting is off.
struct FinishSummaryView: View {
    @Environment(WorkoutSession.self) private var session
    let summary: WorkoutSession.FinishSummary
    @State private var askUpdate = false

    private var workout: Workout { summary.workout }
    private var prSets: [(String, SetEntry)] {
        workout.sortedEntries.flatMap { e in e.sortedSets.filter(\.isPR).map { (e.exercise?.name ?? "", $0) } }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { session.dismissSummary() } label: {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Close")
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.top, 10)
            ScrollView {
                VStack(spacing: 18) {
                    HStack(alignment: .bottom, spacing: 6) {
                        star(26); star(40).offset(y: -8); star(26)
                    }
                    .padding(.top, 8)
                    VStack(spacing: 6) {
                        Text("Great Job!").font(.system(size: 26, weight: .bold))
                        Text("You completed your \(Fmt.ordinal(summary.workoutNumber)) workout!")
                            .font(.system(size: 15)).foregroundStyle(Theme.textDim)
                    }
                    card
                    if summary.templateUpdated {
                        Label("Template updated with today's values", systemImage: "checkmark.circle")
                            .font(.system(size: 14)).foregroundStyle(Theme.textDim)
                    }
                    if !prSets.isEmpty { prList }
                }
                .padding(16)
            }
            Button("Done") { session.dismissSummary() }
                .buttonStyle(.primary)
                .accessibilityIdentifier("summaryDone")
                .padding(16)
        }
        .background(Theme.bg)
        .onAppear { askUpdate = summary.differsFromTemplate && !summary.templateUpdated }
        .alert("Update Template", isPresented: $askUpdate) {
            Button("Update Values") { session.updateTemplateFromWorkout(workout) }
            Button("Keep Original", role: .cancel) {}
        } message: {
            Text("You've made changes from your original template. Would you like to update it?")
        }
    }

    private func star(_ size: CGFloat) -> some View {
        Image(systemName: "star.fill").font(.system(size: size)).foregroundStyle(.yellow)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(workout.name).font(.system(size: 16, weight: .semibold))
            Text(workout.startedAt.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                .font(.system(size: 14)).foregroundStyle(Theme.textDim)
            HStack(spacing: 16) {
                Label(Fmt.duration(summary.duration), systemImage: "clock.fill")
                Label("\(Fmt.weight(summary.volume)) lb", systemImage: "scalemass.fill")
                Label("\(summary.prCount) PR\(summary.prCount == 1 ? "" : "s")", systemImage: "trophy.fill")
            }
            .font(.system(size: 14)).foregroundStyle(Theme.text)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                GridRow {
                    Text("Exercise").font(.system(size: 14, weight: .semibold))
                    Text("Best Set").font(.system(size: 14, weight: .semibold))
                }
                ForEach(workout.sortedEntries) { entry in
                    GridRow {
                        Text("\(entry.sets.count) x \(entry.exercise?.name ?? "")").lineLimit(1)
                        Text(Stats.bestSet(entry.sets).map { Fmt.set(weight: $0.weight, reps: $0.reps) } ?? "-")
                    }
                    .font(.system(size: 14)).foregroundStyle(Theme.textDim)
                }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private var prList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Personal Records").font(.system(size: 16, weight: .semibold))
            ForEach(Array(prSets.enumerated()), id: \.offset) { _, item in
                HStack {
                    Image(systemName: "trophy.fill").foregroundStyle(.yellow)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Fmt.set(weight: item.1.weight, reps: item.1.reps)).font(.system(size: 15, weight: .semibold))
                        Text(prKinds(item.1)).font(.system(size: 13)).foregroundStyle(Theme.textDim)
                    }
                    Spacer()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func prKinds(_ set: SetEntry) -> String {
        var kinds: [String] = []
        if set.isWeightPR { kinds.append("Max weight") }
        if set.isOneRMPR { kinds.append("Est. 1RM") }
        if set.isVolumePR { kinds.append("Max volume") }
        if set.isRepPR { kinds.append("Most reps at this weight") }
        return kinds.joined(separator: " · ")
    }
}

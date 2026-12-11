import GymCore
import SwiftUI

/// Compact strip under the workout title: small front/back figures with today's muscles (done = solid accent,
/// to do = dim blue) and "2 of 3 muscle groups done". The chevron collapses it to one line (remembered); tapping the
/// strip opens the larger diagram with a checklist. Counts primary muscles only (`MuscleCoverage.workoutStatus`).
struct WorkoutMuscleStrip: View {
    let workout: Workout
    @AppStorage("workoutMusclesCollapsed") private var collapsed = false
    @State private var showsDetail = false

    static let toDoColor = Theme.muscleSecondary

    static func status(_ workout: Workout) -> MuscleCoverage.WorkoutStatus {
        MuscleCoverage.workoutStatus(workout) { MuscleCoverage.muscles(for: $0, media: MediaLibrary.media) }
    }

    static func fills(_ s: MuscleCoverage.WorkoutStatus) -> [MuscleRegion: Color] {
        var fills = Dictionary(uniqueKeysWithValues: s.toDo.map { ($0, toDoColor) })
        for r in s.done { fills[r] = Theme.accent }
        return fills
    }

    static func names(_ regions: Set<MuscleRegion>) -> String {
        MuscleRegion.bodyOrder.filter(regions.contains).map(\.displayName).joined(separator: ", ")
    }

    var body: some View {
        let s = Self.status(workout)
        if s.total > 0 {
            HStack(spacing: 12) {
                Button { showsDetail = true } label: {
                    HStack(spacing: 12) {
                        MuscleDiagram(fills: Self.fills(s), spacing: 4)
                            .frame(width: collapsed ? 40 : 80, height: collapsed ? 36 : 80)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(s.done.count) of \(HistoryFmt.plural(s.total, "muscle group")) done")
                                .appFont(15, .semibold)
                                .foregroundStyle(Theme.text)
                            if !collapsed {
                                Text(s.toDo.isEmpty ? "All done: \(Self.names(s.done))" : "To do: \(Self.names(s.toDo))")
                                    .appFont(13)
                                    .foregroundStyle(Theme.textDim)
                                    .lineLimit(2)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Muscles today")
                .accessibilityValue("\(s.done.count) of \(s.total) done. "
                                    + (s.done.isEmpty ? "" : "Done: \(Self.names(s.done)). ")
                                    + (s.toDo.isEmpty ? "" : "To do: \(Self.names(s.toDo))."))
                .accessibilityHint("Opens the muscle checklist")
                .accessibilityIdentifier("muscleStrip")
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { collapsed.toggle() }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Theme.textDim)
                        .rotationEffect(.degrees(collapsed ? 0 : 180))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(collapsed ? "Show muscle figures" : "Hide muscle figures")
                .accessibilityIdentifier("muscleStripToggle")
            }
            .padding(.leading, 12)
            .padding(.vertical, collapsed ? 2 : 8)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            // Grows with Dynamic Type like the set table, then stops so it never pushes the sets off screen.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .sheet(isPresented: $showsDetail) { WorkoutMusclesSheet(workout: workout) }
        }
    }
}

/// Larger diagram plus a done / to-do checklist of today's muscle groups.
private struct WorkoutMusclesSheet: View {
    let workout: Workout
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let s = WorkoutMuscleStrip.status(workout)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    MuscleDiagram(fills: WorkoutMuscleStrip.fills(s), spacing: 24)
                        .frame(maxWidth: .infinity)
                        .frame(height: 230)
                        .padding(.vertical, 12)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                        .accessibilityHidden(true)
                    HStack(spacing: 16) {
                        key("Done", Theme.accent)
                        key("To do", WorkoutMuscleStrip.toDoColor)
                    }
                    .accessibilityHidden(true)
                    VStack(spacing: 0) {
                        ForEach(MuscleRegion.bodyOrder.filter { s.done.contains($0) || s.toDo.contains($0) }, id: \.self) { r in
                            let done = s.done.contains(r)
                            HStack(spacing: 10) {
                                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 20))
                                    .foregroundStyle(done ? Theme.good : Theme.textDim)
                                Text(r.displayName).appFont(17).foregroundStyle(Theme.text)
                                Spacer()
                                Text(done ? "Done" : "To do").appFont(15).foregroundStyle(done ? Theme.good : Theme.textDim)
                            }
                            .frame(minHeight: 44)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .cardStyle(padding: 12)
                    Text("Main muscles of each exercise. A muscle is done once one of its sets is ticked.")
                        .appFont(13).foregroundStyle(Theme.textDim)
                }
                .padding(16)
            }
            .background(Theme.bg)
            .navigationTitle("\(s.done.count) of \(s.total) done")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.bg)
    }

    private func key(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(title).appFont(13).foregroundStyle(Theme.textDim)
        }
    }
}

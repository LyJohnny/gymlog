import GymCore
import SwiftData
import SwiftUI

/// Card under the workout title: large front/back figures with the whole day's muscles (ticked in this workout =
/// accent, trained in an earlier finished workout today = pale blue, still to do in this workout = dim blue), a legend
/// and "Today: Chest, Lats done" / "To do: Triceps". The chevron collapses it to one line (remembered); tapping it
/// opens the checklist sheet. Logic: `MuscleCoverage.dayStatus` (primary muscles, warm-ups left out).
struct WorkoutMuscleStrip: View {
    let workout: Workout
    let screen: WorkoutScreenState
    /// Finished workouts started on the same local day as this one.
    @Query private var sameDay: [Workout]
    @AppStorage("workoutMusclesCollapsed") private var collapsedSetting = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsDetail = false

    static let doneNowColor = Theme.accent
    static let earlierColor = Theme.heat4
    static let toDoColor = Theme.muscleSecondary

    private var collapsed: Bool { collapsedSetting || screen.figuresFolded }

    init(workout: Workout, screen: WorkoutScreenState) {
        self.workout = workout
        self.screen = screen
        let cal = Stats.calendar
        let start = cal.startOfDay(for: workout.startedAt)
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        _sameDay = Query(filter: #Predicate<Workout> { $0.endedAt != nil && $0.startedAt >= start && $0.startedAt < end })
    }

    private var status: MuscleCoverage.DayStatus {
        MuscleCoverage.dayStatus(current: workout, others: sameDay) { MuscleCoverage.muscles(for: $0, media: MediaLibrary.media) }
    }

    static func fills(_ s: MuscleCoverage.DayStatus) -> [MuscleRegion: Color] {
        var fills = Dictionary(uniqueKeysWithValues: s.toDo.map { ($0, toDoColor) })
        for r in s.earlier { fills[r] = earlierColor }
        for r in s.doneNow { fills[r] = doneNowColor }
        return fills
    }

    static func names(_ regions: Set<MuscleRegion>) -> String {
        MuscleRegion.bodyOrder.filter(regions.contains).map(\.displayName).joined(separator: ", ")
    }

    /// "Today: Chest, Lats done" / "Today: nothing done yet".
    static func doneLine(_ s: MuscleCoverage.DayStatus) -> String {
        s.done.isEmpty ? "Today: nothing done yet" : "Today: \(names(s.done)) done"
    }

    /// "To do: Triceps" / "Nothing left to do".
    static func toDoLine(_ s: MuscleCoverage.DayStatus) -> String {
        s.toDo.isEmpty ? "Nothing left to do" : "To do: \(names(s.toDo))"
    }

    /// VoiceOver: "Worked today: chest, lats. To do: triceps."
    static func spoken(_ s: MuscleCoverage.DayStatus) -> String {
        let worked = s.done.isEmpty ? "Nothing worked yet today." : "Worked today: \(names(s.done).lowercased())."
        let earlier = s.earlier.isEmpty ? "" : " Earlier today: \(names(s.earlier).lowercased())."
        let toDo = s.toDo.isEmpty ? "" : " To do: \(names(s.toDo).lowercased())."
        return worked + earlier + toDo
    }

    var body: some View {
        let s = status
        if !s.done.isEmpty || !s.toDo.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Button { showsDetail = true } label: {
                        HStack(spacing: 10) {
                            if collapsed {
                                MuscleDiagram(fills: Self.fills(s), spacing: 4).frame(width: 40, height: 36)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                if collapsed {
                                    Text(s.toDo.isEmpty ? Self.doneLine(s) : "\(Self.doneLine(s)) · \(Self.toDoLine(s))")
                                        .appFont(15, .semibold)
                                        .foregroundStyle(Theme.text)
                                        .lineLimit(1)
                                } else {
                                    Text(Self.doneLine(s)).appFont(15, .semibold).foregroundStyle(Theme.text)
                                    Text(Self.toDoLine(s)).appFont(13).foregroundStyle(Theme.textDim)
                                }
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Muscles today")
                    .accessibilityValue(Self.spoken(s))
                    .accessibilityHint("Opens the muscle checklist")
                    .accessibilityIdentifier("muscleStrip")
                    Button {
                        let open = collapsed
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                            if screen.figuresFolded {
                                screen.figuresFolded = false
                                screen.figuresReopened = true
                            }
                            if collapsedSetting == open { collapsedSetting = !open }
                        }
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
                if !collapsed {
                    Button { showsDetail = true } label: {
                        MuscleDiagram(fills: Self.fills(s), spacing: 28)
                            .frame(maxWidth: .infinity)
                            .frame(height: 170)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Muscle figures")
                    .accessibilityHidden(true) // the row above reads the same thing
                    .padding(.top, 4)
                    MuscleLegend(items: Self.legend(s))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 10)
                        .padding(.trailing, 12)
                        .accessibilityHidden(true)
                }
            }
            .padding(.leading, 12)
            .padding(.vertical, collapsed ? 2 : 10)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            // Grows with Dynamic Type like the set table, then stops so it never pushes the sets off screen.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .sheet(isPresented: $showsDetail) { WorkoutMusclesSheet(status: s) }
        }
    }

    /// Only the colours that are on the figures.
    static func legend(_ s: MuscleCoverage.DayStatus) -> [(String, Color)] {
        var items: [(String, Color)] = []
        if !s.doneNow.isEmpty { items.append(("Done now", doneNowColor)) }
        if !s.earlier.isEmpty { items.append(("Earlier today", earlierColor)) }
        if !s.toDo.isEmpty { items.append(("To do", toDoColor)) }
        return items
    }
}

/// Dot + caption colour key under a diagram.
struct MuscleLegend: View {
    let items: [(String, Color)]

    var body: some View {
        HStack(spacing: 14) {
            ForEach(items, id: \.0) { item in
                HStack(spacing: 6) {
                    Circle().fill(item.1).frame(width: 10, height: 10)
                    Text(item.0).appFont(13).foregroundStyle(Theme.textDim)
                }
            }
        }
    }
}

/// Larger diagram plus a checklist of today's muscle groups: done now, earlier today, to do.
private struct WorkoutMusclesSheet: View {
    let status: MuscleCoverage.DayStatus
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let s = status
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    MuscleDiagram(fills: WorkoutMuscleStrip.fills(s), spacing: 24)
                        .frame(maxWidth: .infinity)
                        .frame(height: 230)
                        .padding(.vertical, 12)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                        .accessibilityHidden(true)
                    MuscleLegend(items: WorkoutMuscleStrip.legend(s)).accessibilityHidden(true)
                    VStack(spacing: 0) {
                        ForEach(MuscleRegion.bodyOrder.filter { s.done.contains($0) || s.toDo.contains($0) }, id: \.self) { r in
                            let label = s.doneNow.contains(r) ? "Done" : s.earlier.contains(r) ? "Earlier today" : "To do"
                            let done = s.done.contains(r)
                            HStack(spacing: 10) {
                                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 20))
                                    .foregroundStyle(done ? Theme.good : Theme.textDim)
                                Text(r.displayName).appFont(17).foregroundStyle(Theme.text)
                                Spacer()
                                Text(label).appFont(15).foregroundStyle(done ? Theme.good : Theme.textDim)
                            }
                            .frame(minHeight: 44)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .cardStyle(padding: 12)
                    Text("Main muscles of each exercise today. A muscle is done once one of its working sets is ticked, here or in an earlier workout today.")
                        .appFont(13).foregroundStyle(Theme.textDim)
                }
                .padding(16)
            }
            .background(Theme.bg)
            .navigationTitle("Muscles Today")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.bg)
    }
}

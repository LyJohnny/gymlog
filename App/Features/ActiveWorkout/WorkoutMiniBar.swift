import GymCore
import SwiftUI

/// "Now playing" bar above the tab bar while a workout is minimised: name on the left; the rest countdown in accent
/// (with a thin progress line along the top) or the elapsed time in grey on the right. Tap to expand.
struct WorkoutMiniBar: View {
    @Environment(WorkoutSession.self) private var session

    var body: some View {
        Button {
            Haptics.selection()
            session.isExpanded = true
        } label: {
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                HStack(spacing: 10) {
                    Text(session.activeWorkout?.name ?? "Workout")
                        .appFont(15, .semibold)
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if let timer = session.restTimer {
                        Text(Fmt.clock(timer.remaining(at: context.date).rounded(.up)))
                            .appFont(17, .semibold, mono: true)
                            .foregroundStyle(Theme.accent)
                            .accessibilityLabel("Rest \(Fmt.clock(timer.remaining(at: context.date).rounded(.up)))")
                    } else if let workout = session.activeWorkout {
                        Text(Fmt.clock(workout.duration(now: session.plannedEnd ?? context.date)))
                            .appFont(17, .medium, mono: true)
                            .foregroundStyle(Theme.textDim)
                    }
                    Image(systemName: "chevron.up")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textDim)
                }
                .padding(.horizontal, Theme.margin)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Theme.card)
                .overlay(alignment: .topLeading) {
                    if let timer = session.restTimer {
                        GeometryReader { g in
                            Rectangle().fill(Theme.accent)
                                .frame(width: g.size.width * timer.progress(at: context.date), height: 2)
                        }
                        .frame(height: 2)
                    }
                }
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.pressable)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityLabel("Open active workout")
        .accessibilityIdentifier("miniBar")
    }
}

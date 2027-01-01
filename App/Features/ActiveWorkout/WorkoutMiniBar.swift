import GymCore
import SwiftUI

/// "Now playing" row for a minimised workout, just above the tab bar: a 48 pt Liquid Glass capsule as wide as the bar
/// (opaque card colour with Reduce Transparency), name on the left, the rest countdown in accent (with a thin progress line under it) or the elapsed time in
/// grey on the right. Tap to expand.
struct WorkoutMiniBar: View {
    @Environment(WorkoutSession.self) private var session
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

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
                            .foregroundStyle(Theme.tabAccent)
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
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 48)
                .overlay(alignment: .bottom) {
                    if let timer = session.restTimer {
                        GeometryReader { g in
                            Capsule().fill(Theme.tabAccent)
                                .frame(width: g.size.width * timer.progress(at: context.date), height: 2)
                        }
                        .frame(height: 2)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 4)
                    }
                }
                .background { if reduceTransparency { Capsule().fill(Theme.card) } }
                .glassEffect(reduceTransparency ? .identity : .regular.tint(Theme.bg.opacity(0.55)), in: .capsule)
                .contentShape(Capsule())
            }
        }
        .buttonStyle(.pressable)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityLabel("Open active workout")
        .accessibilityIdentifier("miniBar")
    }
}

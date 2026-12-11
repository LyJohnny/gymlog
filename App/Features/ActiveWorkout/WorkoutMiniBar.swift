import GymCore
import SwiftUI

/// "Now playing" bar for a minimised workout: the tab bar's bottom accessory (the system draws its glass capsule).
/// Full width above the bar: name on the left, the rest countdown in accent (with a thin progress line under it) or
/// the elapsed time in grey on the right. Folded in beside the minimised bar (`.inline`): the time only, with the name
/// if it fits. Tap to expand. On iOS 26.0 (no accessory hiding) it floats above the bar with its own capsule.
struct WorkoutMiniBar: View {
    @Environment(WorkoutSession.self) private var session
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        Button {
            Haptics.selection()
            session.isExpanded = true
        } label: {
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                let inline = placement == .inline
                HStack(spacing: 10) {
                    Text(session.activeWorkout?.name ?? "Workout")
                        .appFont(15, .semibold)
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if let timer = session.restTimer {
                        Text(Fmt.clock(timer.remaining(at: context.date).rounded(.up)))
                            .appFont(inline ? 15 : 17, .semibold, mono: true)
                            .foregroundStyle(Theme.accent)
                            .accessibilityLabel("Rest \(Fmt.clock(timer.remaining(at: context.date).rounded(.up)))")
                    } else if let workout = session.activeWorkout {
                        Text(Fmt.clock(workout.duration(now: session.plannedEnd ?? context.date)))
                            .appFont(inline ? 15 : 17, .medium, mono: true)
                            .foregroundStyle(Theme.textDim)
                    }
                    if !inline {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.textDim)
                    }
                }
                .padding(.horizontal, inline ? 14 : 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(minHeight: placement == nil ? 52 : nil)
                .overlay(alignment: .bottom) {
                    if let timer = session.restTimer, !inline {
                        GeometryReader { g in
                            Capsule().fill(Theme.accent)
                                .frame(width: g.size.width * timer.progress(at: context.date), height: 2)
                        }
                        .frame(height: 2)
                        .padding(.horizontal, 18)
                        .padding(.bottom, 4)
                    }
                }
                .background {
                    // Outside an accessory (iOS 26.0) draw a capsule of our own; inside one the system's glass shows.
                    if placement == nil { Capsule().fill(Theme.card).overlay(Capsule().stroke(Theme.stroke)) }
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

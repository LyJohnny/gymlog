import GymCore
import SwiftUI

/// Minimised active workout above the tab bar: name, and "Rest Timer – 1:35" while resting. Tap to expand.
struct WorkoutMiniBar: View {
    @Environment(WorkoutSession.self) private var session

    var body: some View {
        Button {
            session.isExpanded = true
        } label: {
            VStack(spacing: 2) {
                Text(session.activeWorkout?.name ?? "Workout")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                if let timer = session.restTimer {
                    TimelineView(.periodic(from: .now, by: 0.5)) { context in
                        Text("Rest Timer – \(Fmt.clock(timer.remaining(at: context.date).rounded(.up)))")
                            .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(Theme.accent)
                    }
                } else if let workout = session.activeWorkout {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(Fmt.clock(workout.duration(now: context.date)))
                            .font(.system(size: 13)).monospacedDigit()
                            .foregroundStyle(Theme.textDim)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Open active workout")
        .accessibilityIdentifier("miniBar")
    }
}

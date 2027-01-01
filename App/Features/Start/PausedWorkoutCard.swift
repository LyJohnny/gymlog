import GymCore
import SwiftUI

/// A paused workout on the Start screen: name, "2 of 4 sets", how long ago it was paused. Tap = Resume; the "..."
/// chip has Resume, Finish and Discard.
struct PausedWorkoutCard: View {
    let workout: Workout
    let onResume: () -> Void
    let onFinish: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        Button(action: onResume) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(workout.name)
                        .appFont(17, .semibold)
                        .foregroundStyle(Theme.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text("\(WorkoutPause.setsText(workout)) · Paused \(pausedText(now: context.date))")
                            .appFont(13)
                            .foregroundStyle(Theme.textDim)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 36)
                // Resuming is the main action on Start while a workout waits: the one accent capsule (the whole card
                // is the button).
                Label("Resume", systemImage: "play.fill")
                    .appFont(15, .semibold)
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(Theme.tabAccent, in: Capsule())
                    .accessibilityHidden(true)
            }
            .cardStyle(padding: 16)
            .contentShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("\(workout.name), paused, \(WorkoutPause.setsText(workout))")
        .accessibilityHint("Resumes the workout")
        .accessibilityIdentifier("paused-\(workout.name)")
        .overlay(alignment: .topTrailing) {
            Menu {
                Button("Resume", systemImage: "play.fill", action: onResume)
                Button("Finish", systemImage: "checkmark", action: onFinish)
                Button("Discard", systemImage: "trash", role: .destructive, action: onDiscard)
            } label: { ChipLabel().frame(width: 44, height: 44).contentShape(Rectangle()) }
            .padding(.top, 6).padding(.trailing, 4)
            .accessibilityLabel("Options for paused \(workout.name)")
            .accessibilityIdentifier("pausedMenu-\(workout.name)")
        }
    }

    private func pausedText(now: Date) -> String {
        guard let pausedAt = workout.pausedAt else { return "" }
        let text = Fmt.relative(pausedAt, now: now)
        return text.hasSuffix("ago") || text == "Just now" ? text.lowercased() : "on \(text)"
    }
}

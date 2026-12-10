import GymCore
import SwiftUI

/// Placeholder: owned by the ActiveWorkout feature agent. Mutate the workout only through `WorkoutSession`.
struct ActiveWorkoutView: View {
    @Environment(WorkoutSession.self) private var session

    var body: some View {
        Text(session.activeWorkout?.name ?? "No active workout")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.bg)
    }
}

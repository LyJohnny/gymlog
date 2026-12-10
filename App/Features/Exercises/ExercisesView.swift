import GymCore
import SwiftUI

/// Placeholder: owned by the Exercises feature agent.
struct ExercisesView: View {
    var body: some View {
        NavigationStack {
            Text("Exercises")
                .foregroundStyle(Theme.textDim)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.bg)
                .navigationTitle("Exercises")
        }
    }
}

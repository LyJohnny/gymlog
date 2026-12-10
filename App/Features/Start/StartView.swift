import GymCore
import SwiftData
import SwiftUI

/// Placeholder: owned by the Start feature agent. Shows store counts so the first-launch import is visible.
struct StartView: View {
    @Query private var workouts: [Workout]
    @Query private var templates: [WorkoutTemplate]
    @Query private var exercises: [Exercise]
    @Environment(WorkoutSession.self) private var session

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Quick Start").font(.headline)
                    Button("Start an Empty Workout") { session.startEmpty() }
                        .buttonStyle(.primary)
                        .disabled(session.activeWorkout != nil)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Imported \(workouts.count.formatted()) workouts").font(.headline)
                        Text("\(templates.count) templates · \(exercises.count) exercises").foregroundStyle(Theme.textDim)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardStyle()
                }
                .padding()
            }
            .background(Theme.bg)
            .navigationTitle("Start Workout")
        }
    }
}

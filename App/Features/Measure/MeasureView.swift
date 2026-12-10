import GymCore
import SwiftUI

/// Placeholder: owned by the Measure feature agent.
struct MeasureView: View {
    var body: some View {
        NavigationStack {
            Text("Measure")
                .foregroundStyle(Theme.textDim)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.bg)
                .navigationTitle("Measure")
        }
    }
}

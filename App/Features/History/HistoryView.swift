import GymCore
import SwiftUI

/// Placeholder: owned by the History feature agent.
struct HistoryView: View {
    var body: some View {
        NavigationStack {
            Text("History")
                .foregroundStyle(Theme.textDim)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.bg)
                .navigationTitle("History")
        }
    }
}

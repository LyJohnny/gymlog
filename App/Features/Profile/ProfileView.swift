import GymCore
import SwiftUI

/// Placeholder: owned by the Profile feature agent.
struct ProfileView: View {
    var body: some View {
        NavigationStack {
            Text("Profile")
                .foregroundStyle(Theme.textDim)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.bg)
                .navigationTitle("Profile")
        }
    }
}

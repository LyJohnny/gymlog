import SwiftUI

/// The four root tabs, in bar order. The bar itself is the system TabView's (Liquid Glass on iOS 26), see `RootTabs`.
extension AppTab: CaseIterable {
    static var allCases: [AppTab] { [.profile, .history, .start, .exercises] }

    /// Short label under the icon in the tab bar.
    var title: String {
        switch self {
        case .profile: "Profile"
        case .history: "History"
        case .start: "Start"
        case .exercises: "Exercises"
        }
    }

    /// Tab icon (the system bar fills it when selected where SF Symbols has a filled variant).
    var symbol: String {
        switch self {
        case .profile: "person"
        case .history: "calendar"
        case .start: "plus.circle"
        case .exercises: "dumbbell"
        }
    }
}

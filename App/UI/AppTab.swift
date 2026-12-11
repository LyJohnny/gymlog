import SwiftUI

/// The four root tabs, in bar order. The bar is the app's own (`GymTabBar`), the pages are `TabPager`.
extension AppTab: CaseIterable {
    static var allCases: [AppTab] { [.profile, .history, .start, .exercises] }

    /// Accessibility label of the tab's bar button (the bar shows icons only).
    var label: String {
        switch self {
        case .profile: "Profile"
        case .history: "History"
        case .start: "Start workout"
        case .exercises: "Exercises"
        }
    }

    /// Identifier suffix: `tab-profile`, `tab-history`, `tab-start`, `tab-exercises`.
    var id: String {
        switch self {
        case .profile: "profile"
        case .history: "history"
        case .start: "start"
        case .exercises: "exercises"
        }
    }

    /// Tab icon, drawn with the `.fill` variant.
    var symbol: String {
        switch self {
        case .profile: "person"
        case .history: "calendar"
        case .start: "plus.circle"
        case .exercises: "dumbbell"
        }
    }

    var index: Int { AppTab.allCases.firstIndex(of: self) ?? 0 }
}

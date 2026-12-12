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

    /// Tab icon: the outline symbol when idle, its `.fill` variant when selected (pass 9, Instagram style).
    func symbol(selected: Bool) -> String {
        let base = Self.iconSet[index]
        return selected ? base + ".fill" : base
    }

    /// Optical size: the dumbbell is wider than the other, squarer glyphs, so it is drawn a little smaller.
    var symbolScale: CGFloat { Self.iconSet[index] == "dumbbell" ? 0.9 : 1 }

    /// Outline symbols in bar order (each has a `.fill` twin). Set A shipped in pass 9; B and C were the other
    /// candidates in `pass9-icon-options.png` (DEBUG `-gymlogIconSet B` / `C` shows them).
    static let iconSets: [String: [String]] = [
        "A": ["person.crop.circle", "clock", "plus.app", "dumbbell"],
        "B": ["person", "list.bullet.rectangle", "plus.circle", "dumbbell"],
        "C": ["person.circle", "book.closed", "plus.square", "dumbbell"],
    ]

    static let iconSet: [String] = {
        #if DEBUG
        if let key = UserDefaults.standard.string(forKey: "gymlogIconSet"), let set = iconSets[key] { return set }
        #endif
        return iconSets["A"]!
    }()

    var index: Int { AppTab.allCases.firstIndex(of: self) ?? 0 }
}

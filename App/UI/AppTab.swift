import SwiftUI

/// The four root tabs, in bar order. The bar is the app's own (`GymTabBar`), the pages are `TabPager`.
extension AppTab: CaseIterable {
    static var allCases: [AppTab] { [.profile, .history, .start, .exercises] }

    /// Word under the tab's icon.
    var title: String { self == .start ? "Start" : label }

    /// Accessibility label of the tab's bar button.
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

    /// Tab icon: the outline symbol when idle, the filled one when selected (pass 9, Instagram style).
    func symbol(selected: Bool) -> String {
        let icon = Self.iconSet[index]
        return selected ? icon.filled : icon.outline
    }

    /// Optical size per glyph (wide or light glyphs are drawn a little smaller or larger to match the round ones).
    var symbolScale: CGFloat { Self.iconSet[index].scale }

    struct Icon {
        let outline: String
        let filled: String
        var scale: CGFloat = 1
        init(_ outline: String, filled: String? = nil, scale: CGFloat = 1) {
            self.outline = outline
            self.filled = filled ?? outline + ".fill"
            self.scale = scale
        }
    }

    /// Icons in bar order (Profile, History, Start, Exercises). Pass 10 replaced pass 9's `plus.app` for Start (he read
    /// the plus as "add something new") with a play button ("A2"); the other rows were the candidates in
    /// `pass10-start-icon-options.png` (DEBUG `-gymlogIconSet <key>` shows them). Pass 9's set is "pass9".
    static let iconSets: [String: [Icon]] = {
        let profile = Icon("person.crop.circle"), history = Icon("clock"), dumbbell = Icon("dumbbell", scale: 0.9)
        return [
            "pass9": [profile, history, Icon("plus.app"), dumbbell],
            "A": [profile, history, Icon("play", scale: 0.92), dumbbell],
            "A2": [profile, history, Icon("play.circle"), dumbbell],
            // No filled twin exists for the figure or for list.bullet: the same glyph both ways (the lens shows it).
            "B": [profile, history, Icon("figure.strengthtraining.traditional", filled: "figure.strengthtraining.traditional"), dumbbell],
            "C": [profile, history, Icon("dumbbell", scale: 0.9), Icon("list.bullet", filled: "list.bullet", scale: 0.95)],
            "D": [profile, history, Icon("bolt"), dumbbell],
            "D2": [profile, history, Icon("flame"), dumbbell],
        ]
    }()

    static let shippedSet = "A2"

    static let iconSet: [Icon] = {
        #if DEBUG
        if let key = UserDefaults.standard.string(forKey: "gymlogIconSet"), let set = iconSets[key] { return set }
        #endif
        return iconSets[shippedSet]!
    }()

    var index: Int { AppTab.allCases.firstIndex(of: self) ?? 0 }
}

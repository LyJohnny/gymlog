import SwiftUI

/// The app's own flat tab bar (no glass): four icon-only slots in the usual order, the Start slot as a capsule.
/// Buttons are `tab-profile`, `tab-history`, `tab-start`, `tab-exercises`; the bar itself is `tabBar`.
struct GymTabBar: View {
    @Binding var selection: AppTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                slot(tab)
            }
        }
        .frame(height: 52)
        .background(Theme.bg)
        .overlay(alignment: .top) { Rectangle().fill(Theme.stroke).frame(height: 1) }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
        .accessibilityIdentifier("tabBar")
    }

    private func slot(_ tab: AppTab) -> some View {
        let chosen = tab == selection
        return Button {
            guard !chosen else { return }
            Haptics.selection()
            selection = tab
        } label: {
            Group {
                if tab == .start {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(chosen ? Theme.onAccent : Theme.accent)
                        .frame(width: 56, height: 36)
                        .background(chosen ? Theme.accent : Theme.accentTint, in: Capsule())
                } else {
                    Image(systemName: chosen ? tab.selectedSymbol : tab.symbol)
                        .font(.system(size: 22, weight: chosen ? .semibold : .medium))
                        .foregroundStyle(chosen ? Theme.text : Theme.textDim)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("tab-\(tab.idName)")
    }
}

extension AppTab: CaseIterable {
    static var allCases: [AppTab] { [.profile, .history, .start, .exercises] }

    var title: String {
        switch self {
        case .profile: "Profile"
        case .history: "History"
        case .start: "Start Workout"
        case .exercises: "Exercises"
        }
    }

    var idName: String {
        switch self {
        case .profile: "profile"
        case .history: "history"
        case .start: "start"
        case .exercises: "exercises"
        }
    }

    /// Selected: the filled variant where SF Symbols has one ("calendar" has none: it gets a heavier weight instead).
    var selectedSymbol: String {
        switch self {
        case .history: "calendar"
        default: symbol + ".fill"
        }
    }

    /// Outline symbol when idle.
    var symbol: String {
        switch self {
        case .profile: "person"
        case .history: "calendar"
        case .start: "plus"
        case .exercises: "dumbbell"
        }
    }
}

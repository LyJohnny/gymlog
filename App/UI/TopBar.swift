import SwiftUI

/// What the top bar's left buttons open over the whole app. Presented once, by `RootTabs`.
enum RootSheet: String, Identifiable {
    case settings, recap
    var id: String { rawValue }
}

/// The sheet up from the top bar, shared by every tab (Profile refreshes when Settings closes).
@Observable @MainActor final class RootSheets {
    var shown: RootSheet?
}

extension View {
    /// Pins a root screen's top bar over its scroll view, after MoneyHabits: a small centred title between two glass pills.
    /// Left: Settings and Recap on every tab. Right: that tab's own buttons, or nothing. Put it on the ScrollView (or List)
    /// inside the NavigationStack, so a pushed page covers it. What scrolls under it blurs and dims once scrolled.
    func pinnedTopBar<Right: View>(_ title: String, @ViewBuilder right: @escaping () -> Right) -> some View {
        modifier(PinnedTopBar(title: title, right: right))
    }

    func pinnedTopBar(_ title: String) -> some View { pinnedTopBar(title) { EmptyView() } }
}

private struct PinnedTopBar<Right: View>: ViewModifier {
    let title: String
    let right: () -> Right
    @State private var scroll = TopBarScroll()

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) {
                min(max(($0.contentOffset.y + $0.contentInsets.top) / 24, 0), 1)
            } action: { scroll.progress = $1 }
            .safeAreaInset(edge: .top, spacing: 0) {
                TopBar(title: title, right: right).background { TopBarBackdrop(scroll: scroll) }
            }
    }
}

/// 0 = at the top, 1 = scrolled 24 pt or more. An object, so scrolling redraws only the backdrop.
@Observable @MainActor private final class TopBarScroll {
    var progress: CGFloat = 0
}

/// Nothing at rest; scrolled, one blurred and darkened band from the top of the screen to just below the pills, with a
/// hairline. Reduce Transparency: the plain background.
private struct TopBarBackdrop: View {
    let scroll: TopBarScroll
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Group {
            if reduceTransparency {
                Theme.bg
            } else {
                Rectangle().fill(.ultraThinMaterial)
                    .environment(\.colorScheme, .dark)
                    .overlay(Theme.bg.opacity(0.5))
            }
        }
        .overlay(alignment: .bottom) { Color.white.opacity(0.1).frame(height: 0.5) }
        .padding(.bottom, -4)
        .ignoresSafeArea(edges: .top)
        .opacity(scroll.progress)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The bar itself; also used unpinned (History, whose header sits above its scroll views, and the launch frame).
/// Fixed sizes like the tab bar: large text gets the large content viewer instead.
struct TopBar<Right: View>: View {
    let title: String
    @ViewBuilder let right: () -> Right
    @Environment(RootSheets.self) private var sheets: RootSheets?

    static var height: CGFloat { 44 }
    static var slot: CGFloat { 52 }
    static var pillWidth: CGFloat { slot * 2 }

    var body: some View {
        HStack(spacing: 8) {
            TopBarPill {
                TopBarButton(symbol: "gearshape", label: "Settings", identifier: "settingsButton") { sheets?.shown = .settings }
                TopBarButton(symbol: "sparkles", label: "Recap", identifier: "recapButton") { sheets?.shown = .recap }
            }
            .frame(width: Self.pillWidth, alignment: .leading)
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("screenTitle-\(title)")
            // Same width either way, so the title stays centred on every tab.
            HStack(spacing: 0) {
                if Right.self != EmptyView.self { TopBarPill(content: right) }
            }
            .frame(width: Self.pillWidth, alignment: .trailing)
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 6)
        .accessibilityElement(children: .contain)
    }
}

extension TopBar where Right == EmptyView {
    init(title: String) { self.init(title: title) { EmptyView() } }
}

/// The tab bar's glass, as a capsule.
private struct TopBarPill<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        HStack(spacing: 0) { content() }
            .background {
                if reduceTransparency {
                    Capsule().fill(Theme.card).overlay(Capsule().strokeBorder(Theme.cardBorder))
                }
            }
            .glassEffect(reduceTransparency ? .identity : .regular.tint(Theme.bg.opacity(0.55)), in: .capsule)
    }
}

struct TopBarButton: View {
    let symbol: String
    var scale: CGFloat = 1
    let label: String
    var identifier: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19 * scale, weight: .regular))
                .foregroundStyle(Theme.text.opacity(0.95))
                .frame(width: TopBar<EmptyView>.slot, height: TopBar<EmptyView>.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier ?? label)
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: symbol) }
    }
}

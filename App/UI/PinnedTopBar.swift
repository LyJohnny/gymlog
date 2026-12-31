import SwiftUI

// MOCK-UP (branch bars1): MoneyHabits' pinned top bar in GymLog. A small centred title between two glass pills, pinned over
// the scroll view; what scrolls under it blurs once you scroll.

extension View {
    /// Put on a root screen's ScrollView, inside its NavigationStack.
    func pinnedTopBar<L: View, R: View>(_ title: String, @ViewBuilder left: @escaping () -> L,
                                        @ViewBuilder right: @escaping () -> R) -> some View {
        modifier(PinnedTopBar(title: title, left: left, right: right))
    }
}

private struct PinnedTopBar<L: View, R: View>: ViewModifier {
    let title: String
    let left: () -> L
    let right: () -> R
    @State private var progress: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) {
                min(max(($0.contentOffset.y + $0.contentInsets.top) / 24, 0), 1)
            } action: { progress = $1 }
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack(spacing: 8) {
                    TopPill(content: left).frame(width: 104, alignment: .leading)
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .accessibilityAddTraits(.isHeader)
                    TopPill(content: right).frame(width: 104, alignment: .trailing)
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 6)
                .background {
                    Rectangle().fill(.ultraThinMaterial)
                        .environment(\.colorScheme, .dark)
                        .overlay(Theme.bg.opacity(0.5))
                        .overlay(alignment: .bottom) { Color.white.opacity(0.1).frame(height: 0.5) }
                        .padding(.bottom, -4)
                        .ignoresSafeArea(edges: .top)
                        .opacity(progress)
                }
            }
    }
}

private struct TopPill<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        HStack(spacing: 0) { content() }
            .glassEffect(.regular.tint(Theme.bg.opacity(0.55)), in: .capsule)
    }
}

struct TopBarButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .regular))
                .foregroundStyle(Theme.text.opacity(0.95))
                .frame(width: 52, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

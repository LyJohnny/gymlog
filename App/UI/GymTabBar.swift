import SwiftUI

/// The bottom bar, after Instagram's iOS 26 bar (pass 9): a small floating Liquid Glass capsule, narrower than the
/// screen and lifted off its bottom edge, four tabs (outline icon when idle, filled when selected, white, the selected one
/// in its tab's accent; its name under it since the launch pass) and a soft lighter lens behind the selected tab. The lens follows a tab swipe
/// (fractional position from the pager).
/// Scrolling a page down shrinks the whole capsule (all four tabs stay tappable); scrolling up or reaching the top
/// brings it back (`TabPagerModel.barShrunk`). Reduce Motion: no lens glide, no shrink animation. Reduce Transparency:
/// an opaque capsule. Buttons are `tab-<id>` in `tabBar`.
struct GymTabBar: View {
    let selection: AppTab
    let model: TabPagerModel
    let pageWidth: CGFloat
    var onSelect: (AppTab) -> Void

    /// Measured on Instagram's bar (2026 iOS 26 build, 440 pt screen): slots ~74 pt, capsule ~66 pt tall, lens ~85 x 55,
    /// shrunk ~0.83. GymLog has four tabs on a 402 pt screen, so the capsule is narrower and a little lower.
    static let slot: CGFloat = 74
    static let barHeight: CGFloat = 62
    static let inset: CGFloat = 8
    static let lens = CGSize(width: 80, height: 52)
    static let shrunkScale: CGFloat = 0.84
    /// Gap between the capsule's bottom edge and the screen's bottom edge.
    static let bottomGap: CGFloat = 24
    static var width: CGFloat { slot * CGFloat(AppTab.allCases.count) + inset * 2 }
    /// How far the capsule's top comes down when it shrinks (it shrinks towards its bottom edge).
    static var shrinkDrop: CGFloat { barHeight * (1 - shrunkScale) }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { t in
                let selected = t == selection
                Button {
                    onSelect(t)
                } label: {
                    // Fixed sizes, like the system tab bar; big text sizes get the large content viewer instead.
                    VStack(spacing: 3) {
                        Image(systemName: t.symbol(selected: selected))
                            .font(.system(size: 20 * t.symbolScale, weight: .medium))
                            .frame(height: 24)
                        Text(t.title).font(.system(size: 10, weight: selected ? .semibold : .medium))
                    }
                    .foregroundStyle(selected ? t.palette.accent : Theme.text)
                    .frame(width: Self.slot, height: Self.barHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.label)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("tab-\(t.id)")
                .accessibilityShowsLargeContentViewer { Label(t.label, systemImage: t.symbol(selected: true)) }
            }
        }
        .padding(.horizontal, Self.inset)
        .background(alignment: .leading) {
            BarLens(selection: selection, model: model, pageWidth: pageWidth, opaque: reduceTransparency)
        }
        .background {
            if reduceTransparency {
                Capsule().fill(Theme.card).overlay(Capsule().strokeBorder(Theme.cardBorder))
            }
        }
        .glassEffect(reduceTransparency ? .identity : .regular.tint(Theme.bg.opacity(0.55)), in: .capsule)
        .scaleEffect(model.barShrunk ? Self.shrunkScale : 1, anchor: .bottom)
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86), value: model.barShrunk)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tabBar")
    }
}

/// The lens behind the selected icon. Its own view so the per-frame pager offset re-renders only this capsule.
private struct BarLens: View {
    let selection: AppTab
    let model: TabPagerModel
    let pageWidth: CGFloat
    let opaque: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let last = CGFloat(AppTab.allCases.count - 1)
        let pos = min(max(CGFloat(selection.index) - model.offset / max(pageWidth, 1), 0), last)
        Capsule()
            .fill(opaque ? Theme.field : Color.white.opacity(0.13))
            .frame(width: GymTabBar.lens.width, height: GymTabBar.lens.height)
            .offset(x: GymTabBar.inset + GymTabBar.slot * (pos + 0.5) - GymTabBar.lens.width / 2)
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.86), value: selection)
            .accessibilityHidden(true)
    }
}

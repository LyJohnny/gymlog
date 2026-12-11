import SwiftUI

/// The bottom bar, after the Claude iOS app: no container, four filled icons evenly spaced (centres at 1/5..4/5 of the
/// width), grey when idle, white on a lighter 68 x 45 pill when selected. The pill follows a tab swipe (fractional
/// position from the pager) and slides on a tap; Reduce Motion: it jumps. Buttons are `tab-<id>` in `tabBar`.
struct GymTabBar: View {
    let selection: AppTab
    let model: TabPagerModel
    let pageWidth: CGFloat
    var onSelect: (AppTab) -> Void

    static let pill = CGSize(width: 68, height: 45)
    /// Visible height above the bottom safe area; the icon row reaches 4 pt into it (as in the reference).
    static let height: CGFloat = 51
    @State private var width: CGFloat = 402
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let slot = width / 5
        // Fractional selected position, following the pages while they move.
        let pos = min(max(CGFloat(selection.index) - model.offset / max(pageWidth, 1), 0), CGFloat(AppTab.allCases.count - 1))
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { t in
                let near = max(0, 1 - abs(CGFloat(t.index) - pos))
                Button {
                    onSelect(t)
                } label: {
                    Image(systemName: t.symbol)
                        .symbolVariant(.fill)
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(Theme.textDim.mix(with: Theme.text, by: near))
                        .frame(width: slot, height: Self.pill.height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.label)
                .accessibilityAddTraits(t == selection ? .isSelected : [])
                .accessibilityIdentifier("tab-\(t.id)")
                .accessibilityShowsLargeContentViewer { Label(t.label, systemImage: t.symbol) }
            }
        }
        .background(alignment: .leading) {
            Capsule()
                .fill(Theme.field)
                .frame(width: Self.pill.width, height: Self.pill.height)
                .offset(x: slot * (pos + 0.5) - Self.pill.width / 2)
        }
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.86), value: selection)
        .padding(.horizontal, width / 10)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max($0, 1) }
        .padding(.top, Self.height + 4 - Self.pill.height)
        .padding(.bottom, -4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tabBar")
    }
}

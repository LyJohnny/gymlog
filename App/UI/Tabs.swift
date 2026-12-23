import SwiftUI

/// Equal-width text tabs with a short white bar under the chosen one (replaces segmented pickers for page modes:
/// History List/Calendar/Weeks, exercise About/History/Charts/Records). Accessibility text sizes: whole words on a strip
/// that scrolls sideways. Buttons are `seg-<title>`.
struct UnderlineTabs<Value: Hashable>: View {
    @Binding var selection: Value
    let items: [(value: Value, title: String)]
    @Namespace private var bar
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) { row(scrolls: true) }
                        .onChange(of: selection, initial: true) { withAnimation { proxy.scrollTo(selection) } }
                }
            } else {
                row(scrolls: false)
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.cardBorder).frame(height: 1) }
    }

    private func row(scrolls: Bool) -> some View {
        HStack(spacing: scrolls ? 24 : 0) {
            ForEach(items, id: \.value) { item in
                let chosen = item.value == selection
                Button {
                    guard !chosen else { return }
                    Haptics.selection()
                    withAnimation(.easeOut(duration: 0.2)) { selection = item.value }
                } label: {
                    Text(item.title)
                        .appFont(15, .semibold)
                        .foregroundStyle(chosen ? Theme.text : Theme.textDim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: scrolls ? nil : .infinity, minHeight: 44)
                        .overlay(alignment: .bottom) {
                            if chosen {
                                Capsule().fill(Theme.text).frame(width: 24, height: 2)
                                    .matchedGeometryEffect(id: "bar", in: bar)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier("seg-\(item.title)")
                .id(item.value)
            }
        }
    }
}

/// Small choice inside a card (Gym days / Workouts, 3M / 1Y / All): 32 pt capsules, 44 pt tap area. Selected =
/// text-colour fill with background-colour text. Scrolls sideways when the words don't fit. Buttons are `seg-<title>`.
struct PillPicker<Value: Hashable>: View {
    @Binding var selection: Value
    let items: [(value: Value, title: String)]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row
            ScrollView(.horizontal, showsIndicators: false) { row }
        }
    }

    private var row: some View {
        HStack(spacing: 6) {
            ForEach(items, id: \.value) { item in
                let chosen = item.value == selection
                Button {
                    guard !chosen else { return }
                    Haptics.selection()
                    withAnimation(.easeOut(duration: 0.2)) { selection = item.value }
                } label: {
                    Text(item.title)
                        .appFont(13, .semibold)
                        .foregroundStyle(chosen ? Theme.bg : Theme.textDim)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 32)
                        .background(chosen ? Theme.text : Theme.field, in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier("seg-\(item.title)")
            }
        }
    }
}

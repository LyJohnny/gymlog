import SwiftUI

/// The A–Z strip on the trailing edge, like Contacts: press or drag along it to jump, with a selection tick and a big
/// letter beside the finger. Shows only letters that have exercises, so every spot on it goes somewhere. Its own view,
/// so a drag redraws this and not the list. (iOS 26's `sectionIndexLabel` has no letter bubble.)
/// VoiceOver: one adjustable element, swipe up or down to go through the letters.
struct ExerciseIndexStrip: View {
    let letters: [String]
    let onJump: (String) -> Void

    /// Touch width; rows end before it, so it never takes a tap meant for a row.
    static let lane: CGFloat = 44
    private static let letterSize: CGFloat = 11
    private static let slotRange: ClosedRange<CGFloat> = 11...17
    /// Kept clear at the top for the title, search and filters while the list is at its top.
    private static let headerClearance: CGFloat = 236
    private static let bubble: CGFloat = 64

    @State private var current: String?
    @State private var dragging = false
    @State private var spoken: String?

    var body: some View {
        GeometryReader { geo in
            let room = max(geo.size.height - Self.headerClearance, 0)
            let slot = min(max(room / CGFloat(max(letters.count, 1)), Self.slotRange.lowerBound), Self.slotRange.upperBound)
            let height = slot * CGFloat(letters.count)
            strip(slot: slot)
                .frame(width: Self.lane, height: max(height, Self.lane))
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { move(to: $0.location.y - max(Self.lane - height, 0) / 2, slot: slot) }
                        .onEnded { _ in dragging = false; current = nil }
                )
                .overlay(alignment: .topTrailing) {
                    if dragging, let current, let i = letters.firstIndex(of: current) {
                        bubble(current)
                            .offset(x: -(Self.lane + 12), y: (CGFloat(i) + 0.5) * slot - Self.bubble / 2)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel("Letter index")
                .accessibilityValue(spoken ?? letters.first ?? "")
                .accessibilityHint("Swipe up or down to jump to a letter")
                .accessibilityAdjustableAction { step($0) }
                .accessibilityIdentifier("letterIndex")
                .position(x: geo.size.width - Self.lane / 2, y: geo.size.height - room / 2)
        }
    }

    private func strip(slot: CGFloat) -> some View {
        VStack(spacing: 0) {
            ForEach(letters, id: \.self) { letter in
                Text(letter)
                    .font(.system(size: Self.letterSize, weight: .semibold))
                    .foregroundStyle(dragging && letter == current ? Theme.text : Theme.textDim)
                    .frame(width: 16, height: slot)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.trailing, 6)
    }

    private func bubble(_ letter: String) -> some View {
        Text(letter)
            .font(.system(size: 34, weight: .bold))
            .foregroundStyle(Theme.text)
            .frame(width: Self.bubble, height: Self.bubble)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .allowsHitTesting(false)
    }

    private func move(to y: CGFloat, slot: CGFloat) {
        guard !letters.isEmpty else { return }
        dragging = true
        jump(letters[min(max(Int(y / slot), 0), letters.count - 1)])
    }

    private func jump(_ letter: String) {
        guard letter != current else { return }
        current = letter
        spoken = letter
        Haptics.selection()
        onJump(letter)
    }

    private func step(_ direction: AccessibilityAdjustmentDirection) {
        let i = spoken.flatMap(letters.firstIndex(of:)) ?? 0
        let next = direction == .increment ? i + 1 : i - 1
        guard letters.indices.contains(next) else { return }
        spoken = letters[next]
        onJump(letters[next])
    }
}

import SwiftUI

/// Colour tokens from docs/SPEC.md "Visual style". Dark only.
enum Theme {
    static let bg = Color(hex: 0x252A30)
    static let card = Color(hex: 0x252A30)
    static let cardBorder = Color(hex: 0x353B42)
    static let field = Color(hex: 0x1E2125)
    static let text = Color.white
    static let textDim = Color(hex: 0x8A8F94)
    /// The "Previous" column (sampled from the Strong frames: dimmer than textDim).
    static let textFaint = Color(hex: 0x585D63)
    static let accent = Color(hex: 0x2D9CF0)
    static let accentTint = Color(hex: 0x25455E)
    /// Unfilled part of the running rest bar.
    static let accentTrack = Color(hex: 0x294D6D)
    static let good = Color(hex: 0x30D158)
    static let goodRow = Color(hex: 0x253935)
    /// Rest line under a completed set.
    static let goodLine = Color(hex: 0x235A3C)
    static let danger = Color(hex: 0xFF453A)
    static let dangerBg = Color(hex: 0x352D34)
    static let warmup = Color.orange
    static let drop = Color.purple
    static let failure = Color(hex: 0xFF453A)

    static let cornerRadius: CGFloat = 12
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension String {
    /// "90 lb x 9" -> "90 lb × 9" for display (GymCore keeps the plain "x" in notifications and exports).
    var timesSign: String { replacingOccurrences(of: " x ", with: " × ") }
}

extension View {
    /// Template/history card: bg fill, 1px #2C333B border, radius 10.
    func cardStyle(padding: CGFloat = 12) -> some View {
        self.padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.cornerRadius).stroke(Theme.cardBorder, lineWidth: 1))
    }
}

/// The small accentTint "..." chip used on cards, exercises and the workout title. Put it inside a Menu or Button label.
struct ChipLabel: View {
    var systemImage = "ellipsis"
    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(Theme.accent)
            .frame(width: 34, height: 24)
            .background(Theme.accentTint, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
    }
}

/// Full-width filled button. Defaults to accent; use `.good` for Finish, `.danger` for Cancel Workout, `.tint` for Add Exercises.
struct PrimaryButtonStyle: ButtonStyle {
    enum Kind { case accent, good, danger, tint }
    var kind: Kind = .accent
    var fullWidth = true

    func makeBody(configuration: Configuration) -> some View {
        let (fg, bg): (Color, Color) = switch kind {
        case .accent: (.white, Theme.accent)
        case .good: (.white, Theme.good)
        case .danger: (Theme.danger, Theme.dangerBg)
        case .tint: (Theme.accent, Theme.accentTint)
        }
        // Strong's buttons are 34 pt tall; the extra 5 pt above and below keeps a 44 pt tap area.
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(fg)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 34)
            .padding(.horizontal, fullWidth ? 0 : 16)
            .background(bg, in: RoundedRectangle(cornerRadius: 8))
            .padding(.vertical, 5)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
    static func primary(_ kind: PrimaryButtonStyle.Kind, fullWidth: Bool = true) -> PrimaryButtonStyle {
        PrimaryButtonStyle(kind: kind, fullWidth: fullWidth)
    }
}

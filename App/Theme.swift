import SwiftUI

/// Colour tokens from docs/SPEC.md "Visual style". Dark only.
enum Theme {
    static let bg = Color(hex: 0x1E2329)
    static let card = Color(hex: 0x1E2329)
    static let cardBorder = Color(hex: 0x2C333B)
    static let field = Color(hex: 0x15191D)
    static let text = Color.white
    static let textDim = Color(hex: 0x8B949E)
    static let accent = Color(hex: 0x2D9CF0)
    static let accentTint = Color(hex: 0x1D3A56)
    static let good = Color(hex: 0x30D158)
    static let goodRow = Color(hex: 0x1F3A2B)
    static let danger = Color(hex: 0xFF453A)
    static let dangerBg = Color(hex: 0x3A2226)
    static let warmup = Color.orange
    static let drop = Color.purple
    static let failure = Color(hex: 0xFF453A)

    static let cornerRadius: CGFloat = 10
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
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
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(fg)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.vertical, 12)
            .padding(.horizontal, fullWidth ? 0 : 16)
            .background(bg, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
    static func primary(_ kind: PrimaryButtonStyle.Kind, fullWidth: Bool = true) -> PrimaryButtonStyle {
        PrimaryButtonStyle(kind: kind, fullWidth: fullWidth)
    }
}

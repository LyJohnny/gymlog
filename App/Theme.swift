import SwiftUI

/// Colour tokens from docs/SPEC.md "Visual style" ("Graphite blue"). Dark only.
enum Theme {
    static let bg = Color(hex: 0x0E1116)
    /// Card / raised surface (template cards, exercise cards in a workout, history cards).
    static let card = Color(hex: 0x171C23)
    /// Hairline: only where two surfaces need separating (header rule, calendar rings).
    static let cardBorder = Color(hex: 0x232A33)
    /// Inset field: number pills, search fields, keypad keys, quiet icon buttons.
    static let field = Color(hex: 0x222933)
    static let text = Color(hex: 0xF2F5F8)
    static let textDim = Color(hex: 0x8792A0)
    /// The "Previous" column. Same as textDim: anything dimmer drops under 4.5:1 on a completed row.
    static let textFaint = textDim
    static let accent = Color(hex: 0x3EA6FF)
    /// Quiet filled buttons, chips, the rest line under an unchecked set.
    static let accentTint = Color(hex: 0x123152)
    /// Unfilled part of the running rest bar.
    static let accentTrack = accentTint
    /// Text/icons on solid accent (white is only 2.6:1 on #3EA6FF; this is 7.3:1).
    static let onAccent = Color(hex: 0x06121F)
    static let good = Color(hex: 0x34D17A)
    /// Completed set row fill.
    static let goodRow = Color(hex: 0x12301F)
    /// Rest line under a completed set.
    static let goodLine = Color(hex: 0x1F5A38)
    /// Text/icons on solid good (8.6:1).
    static let onGood = Color(hex: 0x06210F)
    static let danger = Color(hex: 0xFF5A52)
    static let dangerBg = Color(hex: 0x3A1A1C)
    /// PRs, trophies, finish stars.
    static let gold = Color(hex: 0xFFC233)
    static let goldTint = Color(hex: 0x352B16)
    /// Second series in charts (e.g. 4-week average bars).
    static let chartSecondary = Color(hex: 0x5A6573)
    static let warmup = Color(hex: 0xFFA43A)
    static let drop = Color(hex: 0xB78CFF)
    static let failure = danger

    /// Cards and sheets-in-page.
    static let cornerRadius: CGFloat = 14
    /// Buttons.
    static let controlRadius: CGFloat = 10
    /// Number pills and small inset fields.
    static let fieldRadius: CGFloat = 8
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
    /// The one card style: surface fill, 14 pt continuous corners, no border.
    func cardStyle(padding: CGFloat = 14) -> some View {
        self.padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
    }

    /// The one inset-field style (text fields, search, notes): field fill, 10 pt corners.
    func insetField(padding: CGFloat = 10) -> some View {
        self.padding(padding)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
    }
}

/// App text at the design size that still follows Dynamic Type: exactly `size` at the default text size, scaled like
/// the nearest text style (15 -> subheadline, 17 -> body ...) at other sizes. `mono`: monospaced digits.
struct ScaledFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight
    private let design: Font.Design
    private let mono: Bool

    init(size: CGFloat, weight: Font.Weight, design: Font.Design, mono: Bool) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: Self.style(for: size))
        self.weight = weight
        self.design = design
        self.mono = mono
    }

    func body(content: Content) -> some View {
        let font = Font.system(size: size, weight: weight, design: design)
        content.font(mono ? font.monospacedDigit() : font)
    }

    /// The text style whose default size is closest to `size`.
    static func style(for size: CGFloat) -> Font.TextStyle {
        switch size {
        case ..<11.5: .caption2
        case ..<12.5: .caption
        case ..<14: .footnote
        case ..<15.5: .subheadline
        case ..<16.5: .callout
        case ..<18.5: .body
        case ..<21: .title3
        case ..<25: .title2
        case ..<31: .title
        default: .largeTitle
        }
    }
}

extension View {
    /// Fixed-design-size text that scales with Dynamic Type (see `ScaledFont`). Use instead of `.font(.system(size:))`.
    func appFont(_ size: CGFloat, _ weight: Font.Weight = .regular, design: Font.Design = .default, mono: Bool = false) -> some View {
        modifier(ScaledFont(size: size, weight: weight, design: design, mono: mono))
    }
}

/// The small accentTint "..." chip used on cards, exercises and the workout title. Put it inside a Menu or Button label.
struct ChipLabel: View {
    var systemImage = "ellipsis"
    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(Theme.accent)
            .frame(width: 34, height: 26)
            .background(Theme.accentTint, in: RoundedRectangle(cornerRadius: Theme.fieldRadius, style: .continuous))
            .contentShape(Rectangle())
    }
}

/// Full-width filled button. Defaults to accent (primary); `.good` for Finish, `.danger` for destructive,
/// `.tint` for quiet actions (Add Exercises), `.neutral` for the safe choice in a prompt ("Resume").
struct PrimaryButtonStyle: ButtonStyle {
    enum Kind { case accent, good, danger, tint, neutral }
    var kind: Kind = .accent
    var fullWidth = true

    func makeBody(configuration: Configuration) -> some View {
        let (fg, bg): (Color, Color) = switch kind {
        case .accent: (Theme.onAccent, Theme.accent)
        case .good: (Theme.onGood, Theme.good)
        case .danger: (Theme.danger, Theme.dangerBg)
        case .tint: (Theme.accent, Theme.accentTint)
        case .neutral: (Theme.text, Theme.field)
        }
        // 40 pt visible; the extra 2 pt above and below keeps a 44 pt tap area.
        configuration.label
            .appFont(17, .semibold)
            .foregroundStyle(fg)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 40)
            .padding(.horizontal, fullWidth ? 0 : 16)
            .background(bg, in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
            .padding(.vertical, 2)
            .contentShape(Rectangle())
            .pressEffect(configuration.isPressed)
    }
}

/// For buttons that draw their own look (cards, keys, chips): adds the shared pressed state only.
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.pressEffect(configuration.isPressed)
    }
}

extension View {
    /// Shared pressed state: a slight shrink and dim, quick in and out.
    func pressEffect(_ pressed: Bool) -> some View {
        self.scaleEffect(pressed ? 0.97 : 1)
            .opacity(pressed ? 0.8 : 1)
            .animation(.easeOut(duration: 0.12), value: pressed)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
    static func primary(_ kind: PrimaryButtonStyle.Kind, fullWidth: Bool = true) -> PrimaryButtonStyle {
        PrimaryButtonStyle(kind: kind, fullWidth: fullWidth)
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    static var pressable: PressableButtonStyle { PressableButtonStyle() }
}

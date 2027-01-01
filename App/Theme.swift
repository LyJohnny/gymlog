import GymCore
import SwiftUI
import UIKit

/// One accent colour and the shades derived from it. Each tab has its own (`AppTab.palette`), handed down through
/// the environment (`\.accentPalette`); views read it through the `Theme.accent...` styles below, which resolve
/// against the environment, or read the palette directly where a plain `Color` is needed.
/// Contrast (chalk/graphite base): accent on card / field, dark text on accent: sky 6.4 / 5.6 / 7.0,
/// pink 6.6 / 5.8 / 7.3, indigo 5.6 / 4.9 / 6.2. doneAccent on goodRow >= 4.6:1.
struct AccentPalette: Equatable, Sendable {
    let accentHex: UInt32
    /// Lighter top of accent fills (primary buttons).
    let topHex: UInt32
    /// accentTint: 18% over card.
    let tintHex: UInt32
    /// doneAccent: readable on a completed row.
    let doneHex: UInt32
    /// muscleSecondary: 45% over card.
    let secondaryHex: UInt32
    /// Muscle load ramp: 40%, 62% over card, then the accent, then accent + 45% white.
    let heat1Hex: UInt32
    let heat2Hex: UInt32
    let heat4Hex: UInt32

    var accent: Color { Color(hex: accentHex) }
    var top: Color { Color(hex: topHex) }
    var tint: Color { Color(hex: tintHex) }
    var done: Color { Color(hex: doneHex) }
    var secondary: Color { Color(hex: secondaryHex) }
    var heat1: Color { Color(hex: heat1Hex) }
    var heat2: Color { Color(hex: heat2Hex) }
    var heat4: Color { Color(hex: heat4Hex) }
    /// Chart bars: accent, full at the top to 65% at the bottom (per bar).
    var barFill: LinearGradient { LinearGradient(colors: [accent, accent.opacity(0.65)], startPoint: .top, endPoint: .bottom) }

    /// Start, the workout sheet, first launch; also the widgets, Live Activity and watch (fixed there).
    static let sky = AccentPalette(accentHex: 0x4FA8FF, topHex: 0x68B4FF, tintHex: 0x293A4B, doneHex: 0x72B9FF,
                                   secondaryHex: 0x365E87, heat1Hex: 0x33587C, heat2Hex: 0x3E75AC, heat4Hex: 0x9ECFFF)
    /// Profile and Recap.
    static let pink = AccentPalette(accentHex: 0xF07FD0, topHex: 0xF291D7, tintHex: 0x463343, doneHex: 0xF292D7,
                                    secondaryHex: 0x7E4C71, heat1Hex: 0x744769, heat2Hex: 0xA15C8F, heat4Hex: 0xF7B9E5)
    /// History and Exercises.
    static let indigo = AccentPalette(accentHex: 0x8590FF, topHex: 0x96A0FF, tintHex: 0x33364B, doneHex: 0xA4ACFF,
                                      secondaryHex: 0x4E5487, heat1Hex: 0x494E7C, heat2Hex: 0x5F66AC, heat4Hex: 0xBCC2FF)
}

extension EnvironmentValues {
    /// The accent of the screen a view is on (set per tab page, on root sheets and on the workout sheet).
    @Entry var accentPalette: AccentPalette = .sky
}

extension AppTab {
    var palette: AccentPalette {
        switch self {
        case .profile: .pink
        case .start: .sky
        case .history, .exercises: .indigo
        }
    }
}

extension View {
    /// Sets the accent for this subtree: the palette and the system tint (alerts, menus, toggles, cursors).
    func accentPalette(_ palette: AccentPalette) -> some View {
        environment(\.accentPalette, palette).tint(palette.accent)
    }
}

/// A shape style that resolves to one shade of the current `accentPalette`.
struct AccentStyle: ShapeStyle {
    enum Shade: Sendable { case accent, tint, done }
    let shade: Shade

    func resolve(in environment: EnvironmentValues) -> Color {
        let p = environment.accentPalette
        return switch shade {
        case .accent: p.accent
        case .tint: p.tint
        case .done: p.done
        }
    }
}

/// Chart bars in the current accent (see `AccentPalette.barFill`).
struct AccentBarStyle: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> LinearGradient { environment.accentPalette.barFill }
}

/// Colour tokens ("Iron + accent": graphite and chalk with ONE accent colour for actions, progress, charts and the
/// muscle figures; chalk for selection and text; green done, gold record, red danger). Dark only.
enum Theme {
    static let bg = Color(hex: 0x18191B)
    /// Card / raised surface (template cards, exercise cards in a workout, history cards).
    static let card = Color(hex: 0x212224)
    /// `cardStyle` surfaces: a soft top-to-bottom gradient (textDim 5.8:1 on the top, 6.2:1 on the bottom).
    static let cardTop = Color(hex: 0x27282B)
    static let cardBottom = Color(hex: 0x1F2022)
    /// Hairline: only where two surfaces need separating (header rule, calendar rings).
    static let cardBorder = Color(hex: 0x303234)
    /// Inset field: number pills, search fields, keypad keys, quiet icon buttons.
    static let field = Color(hex: 0x2B2C2F)
    static let text = Color(hex: 0xF1EFEA)
    static let textDim = Color(hex: 0xA3A29D)
    /// The "Previous" column. Same as textDim: anything dimmer drops under 4.5:1 on a completed row.
    static let textFaint = textDim
    /// The current screen's accent (`AccentPalette`, from the environment): use this one.
    static let tabAccent = AccentStyle(shade: .accent)
    /// Fixed sky accent for the few screens outside any tab's palette that need a plain `Color` (first launch,
    /// backup restore, data import progress).
    static let accent = AccentPalette.sky.accent
    /// Quiet filled buttons, chips, the rest line under an unchecked set.
    static let accentTint = AccentStyle(shade: .tint)
    /// Unfilled part of the running rest bar.
    static let accentTrack = accentTint
    /// Text/icons on solid accent, every palette (>= 6.2:1, more on the lighter top).
    static let onAccent = Color(hex: 0x18191B)
    static let good = Color(hex: 0x3CCB7F)
    /// Completed set row fill. Pass 10: brighter (was #12301F, easy to miss next to the reference's done rows); 1.6:1
    /// against the card. Text on it uses the `done*` variants below where the normal colour drops under 4.5:1.
    static let goodRow = Color(hex: 0x214B36)
    /// Rest line under a completed set.
    static let goodLine = Color(hex: 0x2F7A52)
    /// On a completed row (goodRow): the "Previous" column (5.0:1), drop / failure letters (5.3 / 4.8:1), RPE tag (doneAccent, >= 4.6:1).
    static let doneFaint = Color(hex: 0xA9BDB2)
    static let doneDrop = Color(hex: 0xCDB0FF)
    static let doneFailure = Color(hex: 0xFF9A90)
    static let doneAccent = AccentStyle(shade: .done)
    /// Text/icons on solid good (8.2:1).
    static let onGood = Color(hex: 0x06210F)
    static let danger = Color(hex: 0xFF5A52)
    static let dangerBg = Color(hex: 0x3A1A1C)
    /// PRs, trophies, finish stars.
    static let gold = Color(hex: 0xE9B949)
    static let goldTint = Color(hex: 0x3A3018)
    /// Second series in charts (e.g. 4-week average bars).
    static let chartSecondary = Color(hex: 0x6A6B6E)
    static let warmup = Color(hex: 0xFFA43A)
    static let drop = Color(hex: 0xB78CFF)
    static let failure = danger

    /// 1 pt edge on floating things only (prompt card, banner, tab bar top): white at 6%.
    static let stroke = Color.white.opacity(0.06)
    /// Behind prompt cards.
    static let scrim = Color.black.opacity(0.55)
    /// Chart bars for weeks under the goal, inactive dots.
    static let barIdle = Color(hex: 0x46484B)
    /// Body silhouette in muscle diagrams.
    static let muscleBase = field
    /// Chart bars: accent, full at the top to 65% at the bottom (per bar).
    static let barFill = AccentBarStyle()

    /// Containers (cards).
    static let cornerRadius: CGFloat = 20
    /// Square controls (keypad keys, icon tiles). Buttons with words in them are capsules.
    static let controlRadius: CGFloat = 12
    /// Number pills, check box, inset fields.
    static let fieldRadius: CGFloat = 10
    /// Screen side margin.
    static let margin: CGFloat = 16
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
    /// The one card style: a soft top-to-bottom gradient, a 1 pt edge lit from above (white 9% to 2%), a soft shadow,
    /// 20 pt continuous corners.
    func cardStyle(padding: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
        return self.padding(padding)
            .background {
                shape.fill(LinearGradient(colors: [Theme.cardTop, Theme.cardBottom], startPoint: .top, endPoint: .bottom))
                    .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.09), .white.opacity(0.02)],
                                                               startPoint: .top, endPoint: .bottom), lineWidth: 1))
                    .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
            }
    }

    /// Root screens and the workout sheet: the app background with a faint glow of the accent at the top.
    func screenBackground() -> some View {
        background { ScreenGlow().ignoresSafeArea() }
    }

    /// Sticky headers and other opaque strips over a `screenBackground()`: the same background, glow lined up.
    func screenStripBackground() -> some View {
        background { ScreenGlow(screenAligned: true) }
    }

    /// The one inset-field style (text fields, search, notes): field fill, 10 pt corners.
    func insetField(padding: CGFloat = 10) -> some View {
        self.padding(padding)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.fieldRadius, style: .continuous))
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

    /// Screen titles and headers: regular-width SF Pro Bold, slightly tightened (root screens use `screenTitle`).
    func titleFont(_ size: CGFloat) -> some View {
        appFont(size, .bold).tracking(-0.4)
    }

    /// Big numbers (stat tiles, "This week", finish numbers, rest countdown): plain SF Pro Bold, regular width,
    /// monospaced digits so ticking and side-by-side numbers line up. No wide or heavy faces anywhere in the app.
    func numberFont(_ size: CGFloat) -> some View {
        appFont(size, .bold, mono: true)
    }

    /// Hero numbers: one line, shrink before truncating, stop growing at accessibility 2.
    func heroNumber() -> some View {
        lineLimit(1).minimumScaleFactor(0.6).dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

/// The "..." (or other icon) on cards, exercises and the workout title: a quiet grey glyph, no fill. Put it inside a
/// 44 x 44 Menu or Button label.
struct ChipLabel: View {
    var systemImage = "ellipsis"
    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Theme.textDim)
            .frame(width: 34, height: 26)
            .contentShape(Rectangle())
    }
}

typealias EllipsisLabel = ChipLabel

/// Capsule button, 52 pt. `.accent` = the one main action on a screen, `.good` Finish, `.tint` quiet (text on field),
/// `.danger` destructive inside prompt cards, `.neutral` the safe choice in a prompt, `.plainDanger` page-level
/// Cancel/Delete as red text with no fill.
struct PrimaryButtonStyle: ButtonStyle {
    enum Kind { case accent, good, danger, tint, neutral, plainDanger }
    var kind: Kind = .accent
    var fullWidth = true

    func makeBody(configuration: Configuration) -> some View {
        let (fg, bg): (Color, Color) = switch kind {
        case .accent: (Theme.onAccent, .clear) // drawn below in the current accent
        case .good: (Theme.onGood, Theme.good)
        case .danger: (Theme.danger, Theme.dangerBg)
        case .tint, .neutral: (Theme.text, Theme.field)
        case .plainDanger: (Theme.danger, .clear)
        }
        configuration.label
            .appFont(17, .semibold)
            .foregroundStyle(fg)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: kind == .plainDanger ? 44 : 52)
            .padding(.horizontal, fullWidth ? 16 : 20)
            .background {
                if kind == .accent {
                    AccentCapsule()
                } else {
                    Capsule().fill(bg)
                }
            }
            .contentShape(Capsule())
            .pressEffect(configuration.isPressed)
    }
}

/// The accent fill of primary buttons: a slight gradient from the lighter top and a soft accent glow.
private struct AccentCapsule: View {
    @Environment(\.accentPalette) private var palette
    var body: some View {
        Capsule().fill(LinearGradient(colors: [palette.top, palette.accent], startPoint: .top, endPoint: .bottom))
            .shadow(color: palette.accent.opacity(0.3), radius: 10, y: 4)
    }
}

/// `Theme.bg` with the accent at 17% in a wide ellipse (chalk text on its peak >= 10.8:1, textDim >= 4.8:1) at the top,
/// clear by ~40% of the screen height. `screenAligned`: for opaque strips over a screen background (sticky headers), the
/// glow is placed by the window, so the strip continues the screen's glow instead of cutting a hard line through it.
struct ScreenGlow: View {
    var screenAligned = false
    @Environment(\.accentPalette) private var palette

    var body: some View {
        GeometryReader { geo in
            let frame = geo.frame(in: .global)
            let screen = screenAligned ? Self.windowSize ?? geo.size : geo.size
            let origin = screenAligned ? CGPoint(x: -frame.minX, y: -frame.minY) : .zero
            // Ellipse centred on the top edge: 1.6 x the width, reaching 40% of the height.
            EllipticalGradient(colors: [palette.accent.opacity(0.17), palette.accent.opacity(0)], center: .center,
                               startRadiusFraction: 0, endRadiusFraction: 0.5)
                .frame(width: screen.width * 1.6, height: screen.height * 0.8)
                .position(x: origin.x + screen.width / 2, y: origin.y)
        }
        .background(Theme.bg)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static var windowSize: CGSize? {
        (UIApplication.shared.connectedScenes.first { $0 is UIWindowScene } as? UIWindowScene)?.effectiveGeometry.coordinateSpace.bounds.size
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

/// Motion for state changes in the active workout only (pass 8): ticking a set, adding a set or exercise, a rest
/// starting or ending. Springs, so a new change picks up from wherever the last one is (interruptible); all under
/// 350 ms. With Reduce Motion nothing moves or scales: structural changes jump, colours still fade (`fade`).
enum Motion {
    /// Rows appearing or growing, the rest bar and timer panel coming in or going away.
    static func state(_ reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .snappy(duration: 0.28) }
    /// Colour only: kept under Reduce Motion.
    static let fade = Animation.easeOut(duration: 0.15)
    /// Ticking a set (pass 10, measured on the reference at 60 fps): the row and the check turn green in the tap's
    /// frame (no animation; the reference's check is full green within ~33 ms); `restDelay` later the keypad gives
    /// way to the timer panel and the rest line grows into the tall bar over ~100 ms (`restIn`). Reduce Motion: no
    /// movement (colours still change, the panel and bar just appear). `restDelay` is 50 ms, not the reference's 80:
    /// recorded in the simulator the bar then starts ~100 ms after the green frame (80 gave ~115-145 ms).
    static let restDelay: TimeInterval = 0.05
    static func restIn(_ reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .snappy(duration: 0.18) }
    /// Finish: the workout collapses into the summary's card in ~170 ms (reference). Reduce Motion: a short fade.
    static func finish(_ reduceMotion: Bool) -> Animation { reduceMotion ? .easeOut(duration: 0.2) : .easeIn(duration: 0.17) }
    /// `withAnimation` that respects Reduce Motion (no animation at all when it is on).
    static func perform<R>(_ reduceMotion: Bool, _ body: () throws -> R) rethrows -> R {
        guard let animation = state(reduceMotion) else { return try body() }
        return try withAnimation(animation, body)
    }
}

/// The rest line growing into the tall rest bar (the reference morphs its thin line into the bar): scales up from a
/// thin strip and fades in. Under Reduce Motion use `.opacity` instead.
struct GrowY: ViewModifier {
    let amount: CGFloat
    func body(content: Content) -> some View {
        content.scaleEffect(x: 1, y: amount, anchor: .center).opacity(Double(amount))
    }
}

extension AnyTransition {
    static var growY: AnyTransition { .modifier(active: GrowY(amount: 0.1), identity: GrowY(amount: 1)) }
}

/// Prepared haptic generators, all gated by the Haptics setting (`AppSettings.haptics`).
@MainActor
enum Haptics {
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let selectionGen = UISelectionFeedbackGenerator()
    private static let notify = UINotificationFeedbackGenerator()

    private static var enabled: Bool { AppSettings().haptics }

    /// Start a workout (template card, Resume).
    static func start() { guard enabled else { return }; medium.impactOccurred() }
    /// Check a set: firm and crisp. Called first thing in the check button's action (before any model change, save or
    /// animation), then re-armed so the next tick has no warm-up delay.
    static func check() { guard enabled else { return }; rigid.impactOccurred(intensity: 1); rigid.prepare() }
    /// Uncheck a set: lighter.
    static func uncheck() { guard enabled else { return }; soft.impactOccurred(intensity: 0.5); soft.prepare() }
    /// Keypad digit.
    static func key() { guard enabled else { return }; soft.impactOccurred(intensity: 0.4) }
    /// Keypad Next.
    static func next() { guard enabled else { return }; light.impactOccurred() }
    /// Minus/plus, tab change, tab-strip change.
    static func selection() { guard enabled else { return }; selectionGen.selectionChanged() }
    static func success() { guard enabled else { return }; notify.notificationOccurred(.success) }
    /// A destructive prompt appears (cancel workout, discard a paused one, finish with unticked sets): one light tap,
    /// not the warning buzz (too strong for a routine choice, owner feedback on build 2).
    static func prompt() { guard enabled else { return }; light.impactOccurred() }
}

/// Tiny tracked uppercase label (column heads, month heads, stat labels, group heads). Drawn in capitals, but
/// VoiceOver and UI tests read the text as written ("This week", not "THIS WEEK").
struct Overline: View {
    let text: String
    var color: Color = Theme.textDim

    init(_ text: String, color: Color = Theme.textDim) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text.uppercased())
            .appFont(11, .semibold)
            .tracking(0.3)
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityLabel(text)
    }
}

import SwiftUI

/// Same colour tokens as the phone's `Theme` (App/Theme.swift is not in this target).
enum WatchTheme {
    static let card = Color(hex: 0x212224)
    static let field = Color(hex: 0x2B2C2F)
    static let fieldBorder = Color(hex: 0x303234)
    static let text = Color(hex: 0xF1EFEA)
    static let textDim = Color(hex: 0xA3A29D)
    static let accent = Color(hex: 0x8590FF)
    static let good = Color(hex: 0x3CCB7F)
    static let goodRow = Color(hex: 0x214B36)
    /// Dim text on a completed row (textDim is too dark on goodRow).
    static let doneFaint = Color(hex: 0xA9BDB2)
    static let onGood = Color(hex: 0x06210F)
    static let danger = Color(hex: 0xFF5A52)
    static let warmup = Color(hex: 0xFFA43A)
    static let drop = Color(hex: 0xB78CFF)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// Every button on the watch: a full-width capsule. `.good` = Done / Finish, `.quiet` = everything else.
struct WatchButtonStyle: ButtonStyle {
    enum Kind { case good, quiet }
    let kind: Kind
    var height: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: kind == .good ? 19 : 16, weight: kind == .good ? .bold : .semibold))
            .foregroundStyle(kind == .good ? WatchTheme.onGood : WatchTheme.text)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(kind == .good ? WatchTheme.good : WatchTheme.field, in: Capsule())
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// "Phone not connected" plus what that means here; nothing is blocked.
struct PhoneStatusLabel: View {
    let isReachable: Bool
    let detail: String
    var body: some View {
        if !isReachable {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Image(systemName: "iphone.slash")
                    Text("Phone not connected").lineLimit(1).minimumScaleFactor(0.8)
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(WatchTheme.text)
                Text(detail).font(.system(size: 12)).foregroundStyle(WatchTheme.textDim)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}

/// During a workout: the phone is away, or the heart rate from the HealthKit session.
struct WorkoutStatus: View {
    let isReachable: Bool
    let bpm: Double?
    var body: some View {
        HStack(spacing: 6) {
            if !isReachable {
                Image(systemName: "iphone.slash").foregroundStyle(WatchTheme.textDim).accessibilityLabel("Phone not connected")
            }
            if let bpm {
                HStack(spacing: 3) {
                    Image(systemName: "heart.fill").foregroundStyle(WatchTheme.danger)
                    Text("\(Int(bpm.rounded()))").monospacedDigit().foregroundStyle(WatchTheme.text)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Heart rate \(Int(bpm.rounded()))")
            }
        }
        .font(.system(size: 13, weight: .semibold))
        .lineLimit(1)
    }
}

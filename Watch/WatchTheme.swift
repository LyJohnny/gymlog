import SwiftUI

/// Same colour tokens as the phone's `Theme` (App/Theme.swift is not in this target).
enum WatchTheme {
    static let field = Color(hex: 0x222933)
    static let fieldBorder = Color(hex: 0x232A33)
    static let text = Color(hex: 0xF2F5F8)
    static let textDim = Color(hex: 0x8792A0)
    static let accent = Color(hex: 0x3EA6FF)
    static let accentTint = Color(hex: 0x123152)
    static let onAccent = Color(hex: 0x06121F)
    static let good = Color(hex: 0x34D17A)
    static let goodRow = Color(hex: 0x12301F)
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

/// Small "Phone not connected" note shown above content instead of blocking.
struct PhoneStatusLabel: View {
    let isReachable: Bool
    var body: some View {
        if !isReachable {
            Label("Phone not connected", systemImage: "iphone.slash")
                .font(.system(size: 12))
                .foregroundStyle(WatchTheme.textDim)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Heart rate from the HealthKit workout session, hidden when there is none.
struct HeartRateLabel: View {
    let bpm: Double?
    var body: some View {
        if let bpm {
            Label("\(Int(bpm.rounded()))", systemImage: "heart.fill")
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(WatchTheme.danger)
                .labelStyle(.titleAndIcon)
        }
    }
}

import SwiftUI

/// Same colour tokens as the phone's `Theme` (App/Theme.swift is not in this target).
enum WatchTheme {
    static let field = Color(hex: 0x1E2329)
    static let fieldBorder = Color(hex: 0x2C333B)
    static let textDim = Color(hex: 0x8B949E)
    static let accent = Color(hex: 0x2D9CF0)
    static let accentTint = Color(hex: 0x1D3A56)
    static let good = Color(hex: 0x30D158)
    static let goodRow = Color(hex: 0x1F3A2B)
    static let danger = Color(hex: 0xFF453A)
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

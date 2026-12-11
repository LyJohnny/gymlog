#if DEBUG
import QuartzCore
import SwiftUI

/// DEBUG `-gymlogFrameStats YES`: counts frames and long frames (over 1.5x the display's frame time) and shows them in
/// a tiny label `frameStats` ("frames 812 long 9 worst 48ms") so UI tests can compare scrolling cost. Simulator
/// numbers: only meaningful side by side.
@MainActor final class FrameStats: NSObject {
    static let shared = FrameStats()
    static var enabled: Bool { UserDefaults.standard.bool(forKey: "gymlogFrameStats") }
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private(set) var frames = 0, long = 0, worstMs = 0
    var onChange: (() -> Void)?

    func start() {
        guard link == nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.add(to: .main, forMode: .common)
        link = l
    }

    func reset() { frames = 0; long = 0; worstMs = 0; last = 0 }

    @objc private func tick(_ l: CADisplayLink) {
        defer { last = l.timestamp }
        guard last > 0 else { return }
        let dt = l.timestamp - last, expected = l.targetTimestamp - l.timestamp
        // Idle gaps (nothing changing) are not hitches: only count while frames keep coming (under 0.25 s).
        guard dt < 0.25 else { return }
        frames += 1
        if dt > max(expected, 1.0 / 120) * 1.5 { long += 1 }
        worstMs = max(worstMs, Int(dt * 1000))
        if frames % 10 == 0 { onChange?() }
    }

    var text: String { "frames \(frames) long \(long) worst \(worstMs)ms" }
}

/// The label, plus a reset button (`frameStatsReset`).
struct FrameStatsOverlay: View {
    @State private var text = ""

    var body: some View {
        HStack(spacing: 4) {
            Text(text).font(.system(size: 9).monospacedDigit()).accessibilityIdentifier("frameStats").accessibilityValue(text)
            Button("R") { FrameStats.shared.reset(); text = FrameStats.shared.text }
                .font(.system(size: 9)).accessibilityIdentifier("frameStatsReset")
        }
        .foregroundStyle(.white.opacity(0.6))
        .onAppear {
            FrameStats.shared.start()
            FrameStats.shared.onChange = { text = FrameStats.shared.text }
        }
    }
}
#endif

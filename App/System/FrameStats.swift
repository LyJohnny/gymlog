#if DEBUG
import QuartzCore
import os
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
    /// The same counts for frames while the tab pages move (finger down or settling), set by `PagerController`. Frames
    /// outside the motion (UI-test element queries block the main thread between gestures) do not count here.
    private(set) var swipeFrames = 0, swipeLong = 0, swipeWorstMs = 0
    var swipeActive = false
    var onChange: (() -> Void)?
    private static let poi = OSLog(subsystem: "com.johnnyly.gymlog", category: .pointsOfInterest)

    func start() {
        guard link == nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.add(to: .main, forMode: .common)
        link = l
        // The link stops while the app is in the background: that gap is not a frame.
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.last = 0 }
        }
    }

    func reset() { frames = 0; long = 0; worstMs = 0; swipeFrames = 0; swipeLong = 0; swipeWorstMs = 0; last = 0 }

    @objc private func tick(_ l: CADisplayLink) {
        defer { last = l.timestamp }
        guard last > 0 else { return }
        let dt = l.timestamp - last, expected = l.targetTimestamp - l.timestamp
        // The link ticks also when nothing changes, so any gap, however long, is the main thread being blocked.
        frames += 1
        let isLong = dt > max(expected, 1.0 / 120) * 1.5
        if isLong { long += 1 }
        worstMs = max(worstMs, Int(dt * 1000))
        if swipeActive {
            swipeFrames += 1
            if isLong {
                swipeLong += 1
                // Instruments (Points of Interest): marks the end of each long swipe frame and its length.
                os_signpost(.event, log: Self.poi, name: "longSwipeFrame", "%d", Int(dt * 1000))
            }
            swipeWorstMs = max(swipeWorstMs, Int(dt * 1000))
        }
        if frames % 10 == 0 { onChange?() }
    }

    /// DEBUG `-gymlogAutoTabs YES`: 12 tab changes, one a second, three rounds, through the bar's own action, and the
    /// frame counts of each round in the log ("[tabs] ..."). No UI test: XCTest's snapshots block the app's main thread
    /// around every tap (30-150 ms) and drown what the app itself costs.
    static func playTabTaps(_ select: (AppTab) -> Void) async {
        guard UserDefaults.standard.bool(forKey: "gymlogAutoTabs") else { return }
        shared.start()
        try? await Task.sleep(for: .seconds(6))
        let order: [AppTab] = [.profile, .history, .start, .history, .exercises, .history,
                               .profile, .exercises, .start, .profile, .start, .history]
        for round in 0...3 { // round 0 = first visits
            shared.reset()
            for t in order {
                shared.worstMs = 0
                let before = shared.long
                select(t)
                try? await Task.sleep(for: .seconds(1))
                NSLog("[tabs] round \(round) \(t.id): long \(shared.long - before) worst \(shared.worstMs)ms")
            }
            NSLog("[tabs] round \(round) total: frames \(shared.frames) long \(shared.long)")
        }
    }

    var text: String {
        "frames \(frames) long \(long) worst \(worstMs)ms | swipe \(swipeFrames) long \(swipeLong) worst \(swipeWorstMs)ms"
    }
}

/// The label, plus a reset button (`frameStatsReset`). Two lines: on one the button hung over the screen's right edge, so
/// taps on its centre hit nothing.
struct FrameStatsOverlay: View {
    @State private var text = ""

    var body: some View {
        HStack(spacing: 4) {
            Text(text).multilineTextAlignment(.trailing).font(.system(size: 9).monospacedDigit())
                .accessibilityIdentifier("frameStats").accessibilityValue(text)
            Button { FrameStats.shared.reset(); text = FrameStats.shared.text } label: {
                Text("R").frame(width: 30, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .bold)).accessibilityIdentifier("frameStatsReset")
        }
        .padding(.leading, 160)
        .foregroundStyle(.white.opacity(0.6))
        .onAppear {
            FrameStats.shared.start()
            FrameStats.shared.onChange = { text = FrameStats.shared.text }
        }
    }
}

/// DEBUG `-gymlogLaunchTrace YES`: logs launch steps in ms since the process started ("[launch] 412 ms store open"), as
/// signposts too, and every stretch over 50 ms in which the main thread answered nothing during the first 6 s.
enum LaunchTrace {
    static let enabled = UserDefaults.standard.bool(forKey: "gymlogLaunchTrace")
    private static let poi = OSLog(subsystem: "com.johnnyly.gymlog", category: .pointsOfInterest)
    private static let processStart: TimeInterval = {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        sysctl(&mib, 4, &info, &size, nil, 0)
        let t = info.kp_proc.p_starttime
        return TimeInterval(t.tv_sec) + TimeInterval(t.tv_usec) / 1e6
    }()
    static var now: Int { Int((Date().timeIntervalSince1970 - processStart) * 1000) }

    static func mark(_ step: String) {
        guard enabled else { return }
        os_signpost(.event, log: poi, name: "launch", "%{public}s", step)
        NSLog("[launch] \(now) ms \(step)")
    }

    /// Asks the main queue for an answer every 5 ms from another thread.
    static func watchMainThread() {
        guard enabled else { return }
        Thread.detachNewThread {
            while now < 6000 {
                let asked = now, answered = DispatchSemaphore(value: 0)
                DispatchQueue.main.async { answered.signal() }
                answered.wait()
                if now - asked > 50 { NSLog("[launch] main thread busy \(asked)-\(now) ms (\(now - asked) ms)") }
                usleep(5000)
            }
            NSLog("[launch] trace done")
        }
    }
}
#endif

import GymCore
import SwiftUI

/// Rest countdown after Done: ring and time driven by the end Date, next set, Skip and +15 s.
struct RestView: View {
    let store: WatchStore
    let rest: RestTimerState
    let heartRate: Double?

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                PhoneStatusLabel(isReachable: store.isReachable)
                Spacer(minLength: 0)
                HeartRateLabel(bpm: heartRate)
            }
            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                let left = rest.remaining(at: context.date)
                ZStack {
                    Circle().stroke(WatchTheme.field, lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: rest.progress(at: context.date))
                        .stroke(WatchTheme.accent, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text(Fmt.clock(left.rounded(.up)))
                            .font(.system(size: 34, weight: .bold).monospacedDigit())
                        Text(rest.isPaused ? "Paused" : "Rest")
                            .font(.system(size: 12))
                            .foregroundStyle(WatchTheme.textDim)
                    }
                }
            }
            .frame(maxHeight: .infinity)
            if !rest.nextSetText.isEmpty {
                Text("Next: \(rest.nextSetText)")
                    .font(.system(size: 12))
                    .foregroundStyle(WatchTheme.textDim)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.8)
            }
            HStack(spacing: 6) {
                Button("Skip") { send { .skipRest(workoutID: $0, setID: rest.setID) } }
                Button("+15 s") { send { .adjustRest(workoutID: $0, setID: rest.setID, seconds: 15) } }
                    .tint(WatchTheme.accent)
            }
            .font(.system(size: 15, weight: .semibold))
        }
    }

    /// Rest commands name the workout and this timer's set, so a late delivery cannot hit a newer timer.
    private func send(_ action: (UUID) -> WatchCommand.Action) {
        guard let workoutID = store.snapshot.active?.id else { return }
        store.send(action(workoutID))
    }
}

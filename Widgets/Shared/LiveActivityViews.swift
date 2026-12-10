import AppIntents
import GymCore
import SwiftUI

// Shared with the app so its DEBUG gallery renders exactly these views.

/// Spec colours for widget/Live Activity code (the app's `Theme` is not in the extension).
enum WidgetColors {
    static let bg = Color(red: 0x1E / 255, green: 0x23 / 255, blue: 0x29 / 255)
    static let field = Color(red: 0x15 / 255, green: 0x19 / 255, blue: 0x1D / 255)
    static let border = Color(red: 0x2C / 255, green: 0x33 / 255, blue: 0x3B / 255)
    static let textDim = Color(red: 0x8B / 255, green: 0x94 / 255, blue: 0x9E / 255)
    static let accent = Color(red: 0x2D / 255, green: 0x9C / 255, blue: 0xF0 / 255)
    static let accentTint = Color(red: 0x1D / 255, green: 0x3A / 255, blue: 0x56 / 255)
    static let good = Color(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255)
}

typealias WorkoutActivityState = WorkoutActivityAttributes.ContentState

extension WorkoutActivityState {
    /// The rest to draw: running and not yet stale, or paused.
    func visibleRest(isStale: Bool) -> Rest? {
        guard let rest else { return nil }
        return rest.pausedRemaining != nil || !isStale ? rest : nil
    }

    var setsLine: String { "\(setsDone) of \(setsTotal) sets" }
    var upNextLine: String {
        if nextSetID == nil { return "All sets done" }
        return nextSetText.isEmpty ? nextExercise : nextSetText
    }
}

/// Lock screen / banner layout (like the reference: app name + Skip, countdown bar, "Next set: ...").
struct WorkoutLockScreenView: View {
    let state: WorkoutActivityState
    var isStale = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("GymLog", systemImage: "figure.strengthtraining.traditional")
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                ActivityButton(state: state, isStale: isStale)
            }
            if let rest = state.visibleRest(isStale: isStale) {
                ActivityRestBar(rest: rest, height: 34)
                HStack {
                    Text("Next set:").bold()
                    Spacer()
                    Text(rest.nextSetText).lineLimit(1)
                }
                .font(.subheadline)
                .foregroundStyle(.white)
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text(state.workoutName).font(.title3.bold()).lineLimit(1)
                    Spacer()
                    Text(state.workoutStartedAt, style: .timer)
                        .font(.title3.monospacedDigit().bold())
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 90, alignment: .trailing)
                }
                .foregroundStyle(.white)
                HStack {
                    Text(state.setsLine).foregroundStyle(WidgetColors.textDim)
                    Spacer()
                    Text("Next: \(state.upNextLine)").lineLimit(1).foregroundStyle(.white)
                }
                .font(.subheadline)
            }
        }
        .padding(16)
    }
}

/// Skip while resting, Done (completes the next set from the lock screen) otherwise.
struct ActivityButton: View {
    let state: WorkoutActivityState
    var isStale = false

    var body: some View {
        if state.visibleRest(isStale: isStale) != nil {
            Button(intent: SkipRestIntent()) { Text("Skip").bold().padding(.horizontal, 6) }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(WidgetColors.accent)
        } else if let id = state.nextSetID {
            Button(intent: CompleteSetIntent(setID: id)) { Label("Done", systemImage: "checkmark").bold() }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(WidgetColors.good)
        }
    }
}

/// Countdown centred on a tinted bar with the accent progress line along its bottom edge, emptying toward the left.
/// (A system linear ProgressView is the only bar that animates in a Live Activity, and it ignores height/scale here.)
struct ActivityRestBar: View {
    let rest: WorkoutActivityState.Rest
    var height: CGFloat = 24

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                if let left = rest.pausedRemaining {
                    Text("\(Fmt.clock(left)) paused")
                } else {
                    Text(timerInterval: rest.startedAt...rest.endsAt, countsDown: true)
                }
            }
            .font(.subheadline.monospacedDigit().bold())
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, 4)

            Group {
                if let left = rest.pausedRemaining {
                    ProgressView(value: rest.total > 0 ? left / rest.total : 0)
                } else {
                    ProgressView(timerInterval: rest.startedAt...rest.endsAt, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                }
            }
            .progressViewStyle(.linear)
            .tint(WidgetColors.accent)
            .padding(.horizontal, 6)
            .padding(.bottom, 3)
        }
        .frame(height: height)
        .background(WidgetColors.accentTint, in: RoundedRectangle(cornerRadius: 6))
    }
}

/// Dynamic Island pieces (also drawn in the DEBUG gallery).
struct IslandCompactTrailing: View {
    let state: WorkoutActivityState
    var isStale = false
    var width: CGFloat = 48

    var body: some View {
        Group {
            if let rest = state.visibleRest(isStale: isStale) {
                if let left = rest.pausedRemaining {
                    Text(Fmt.clock(left))
                } else {
                    Text(timerInterval: rest.startedAt...rest.endsAt, countsDown: true)
                }
            } else {
                Text(state.workoutStartedAt, style: .timer)
            }
        }
        .monospacedDigit()
        .foregroundStyle(state.visibleRest(isStale: isStale) != nil ? WidgetColors.accent : .white)
        .multilineTextAlignment(.trailing)
        .frame(width: width)
    }
}

struct IslandIcon: View {
    var body: some View {
        Image(systemName: "figure.strengthtraining.traditional").foregroundStyle(WidgetColors.good)
    }
}

struct IslandExpandedBottom: View {
    let state: WorkoutActivityState
    var isStale = false

    var body: some View {
        VStack(spacing: 8) {
            if let rest = state.visibleRest(isStale: isStale) {
                ActivityRestBar(rest: rest, height: 30)
                HStack {
                    Text("Next set:").bold()
                    Spacer()
                    Text(rest.nextSetText).lineLimit(1)
                }
            } else {
                HStack {
                    Text(state.setsLine).foregroundStyle(WidgetColors.textDim)
                    Spacer()
                    Text("Next: \(state.upNextLine)").lineLimit(1)
                }
            }
        }
        .font(.subheadline)
    }
}

import AppIntents
import GymCore
import SwiftUI

// Shared with the app so its DEBUG gallery renders exactly these views.

/// Spec colours for widget/Live Activity code (the app's `Theme` is not in the extension).
enum WidgetColors {
    private static func hex(_ v: UInt32) -> Color {
        Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
    static let bg = hex(0x18191B)
    static let field = hex(0x2B2C2F)
    static let border = hex(0x303234)
    static let text = hex(0xF1EFEA)
    static let textDim = hex(0xA3A29D)
    static let accent = hex(0x4FA8FF) // the workout (sky) accent, fixed
    static let accentTint = hex(0x293A4B)
    static let onAccent = hex(0x18191B)
    static let good = hex(0x3CCB7F)
    static let onGood = hex(0x06210F)
    static let streak = hex(0xE9B949) // the app's gold
}

typealias WorkoutActivityState = WorkoutActivityAttributes.ContentState

extension WorkoutActivityState {
    /// The rest to draw: running and not over, or paused.
    func visibleRest(isStale: Bool) -> Rest? {
        guard let rest, LiveActivityCard.showsRest(endsAt: rest.endsAt, isPaused: rest.pausedRemaining != nil, isStale: isStale)
        else { return nil }
        return rest
    }

    /// "3 of 12 sets", plus the workout's name when it says more than the exercise's.
    func setsLine(isStale: Bool) -> String {
        let sets = "\(setsDone) of \(setsTotal) sets"
        return LiveActivityCard.distinctWorkoutName(workoutName, exercise: shownExercise(isStale: isStale)).map { "\(sets) · \($0)" } ?? sets
    }

    /// The exercise to name (pass 8): while a rest shows, the one just ticked; otherwise the next set's (also when a
    /// rest ran out in the background and the state went stale), else the last one done. nil = "GymLog".
    func shownExercise(isStale: Bool) -> String? {
        if visibleRest(isStale: isStale) == nil, !nextExercise.isEmpty { return nextExercise }
        return exercise
    }
}

/// Lock screen / banner layout: exercise, countdown bar while resting, and the next set with its Done button. Done is
/// there during the rest too, because the card cannot redraw itself when a short rest ends (`LiveActivityCard`).
struct WorkoutLockScreenView: View {
    let state: WorkoutActivityState
    var isStale = false

    var body: some View {
        let rest = state.visibleRest(isStale: isStale)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                // The exercise being done in place of the app name; a long name truncates and never pushes the
                // button (the countdown has its own row).
                Label {
                    Text(state.shownExercise(isStale: isStale) ?? "GymLog")
                        .lineLimit(1)
                        .truncationMode(.tail)
                } icon: {
                    Image(systemName: "figure.strengthtraining.traditional")
                }
                .font(.headline)
                .foregroundStyle(WidgetColors.text)
                Spacer(minLength: 0)
                if rest != nil {
                    ActivityButton(state: state, isStale: isStale).layoutPriority(1)
                } else {
                    ActivityElapsed(state: state)
                }
            }
            if let rest {
                ActivityRestBar(rest: rest, height: 34)
            } else {
                Text(state.setsLine(isStale: isStale))
                    .font(.subheadline)
                    .foregroundStyle(WidgetColors.textDim)
                    .lineLimit(1)
            }
            ActivityNextRow(state: state, isStale: isStale)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}

/// Time since the workout started.
struct ActivityElapsed: View {
    let state: WorkoutActivityState

    var body: some View {
        Text(state.workoutStartedAt, style: .timer)
            .font(.headline.monospacedDigit())
            .foregroundStyle(WidgetColors.textDim)
            .multilineTextAlignment(.trailing)
            .frame(width: 70, alignment: .trailing)
    }
}

/// Skip, only while resting.
struct ActivityButton: View {
    let state: WorkoutActivityState
    var isStale = false

    var body: some View {
        if state.visibleRest(isStale: isStale) != nil {
            Button(intent: SkipRestIntent()) { ActivityButtonLabel(text: "Skip", color: WidgetColors.onAccent) }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(WidgetColors.accent)
        }
    }
}

/// Same width for Skip and Done, so nothing beside them shifts.
private struct ActivityButtonLabel: View {
    let text: String
    let color: Color
    var body: some View { Text(text).font(.body.bold()).foregroundStyle(color).frame(width: 44) }
}

/// The next set and Done, which completes exactly that set: quiet while resting, solid when it is time.
struct ActivityNextRow: View {
    let state: WorkoutActivityState
    var isStale = false

    var body: some View {
        HStack(spacing: 8) {
            if let id = state.nextSetID {
                VStack(alignment: .leading, spacing: 1) {
                    Text(LiveActivityCard.nextCaption(shownExercise: state.shownExercise(isStale: isStale), nextExercise: state.nextExercise))
                        .font(.caption)
                        .foregroundStyle(WidgetColors.textDim)
                    Text(state.nextSetText)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(WidgetColors.text)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Group {
                    if state.visibleRest(isStale: isStale) != nil {
                        Button(intent: CompleteSetIntent(setID: id)) { ActivityButtonLabel(text: "Done", color: WidgetColors.good) }
                            .buttonStyle(.bordered)
                    } else {
                        Button(intent: CompleteSetIntent(setID: id)) { ActivityButtonLabel(text: "Done", color: WidgetColors.onGood) }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .buttonBorderShape(.capsule)
                .tint(WidgetColors.good)
                .layoutPriority(1)
            } else {
                Text("All sets done")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(WidgetColors.text)
                Spacer(minLength: 0)
            }
        }
    }
}

/// Tall rest bar: an accent fill emptying toward the left inside a tinted track, countdown centred on a dark pill.
/// A system linear ProgressView is the only bar that animates in a Live Activity; it is drawn as a thin line, so it is
/// stretched to the bar's height (anchored at the bottom: if a renderer ignored the stretch it would still read as the
/// old progress line along the bottom edge) and clipped to the rounded bar.
struct ActivityRestBar: View {
    let rest: WorkoutActivityState.Rest
    var height: CGFloat = 24

    var body: some View {
        ZStack {
            Group {
                if let left = rest.pausedRemaining {
                    ProgressView(value: rest.total > 0 ? min(max(left / rest.total, 0), 1) : 0)
                } else if rest.endsAt <= rest.startedAt {
                    // A zero-length rest has no fraction to draw; the timer bar would lay out with a NaN width.
                    ProgressView(value: 0)
                } else {
                    ProgressView(timerInterval: rest.startedAt...rest.endsAt, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                }
            }
            .progressViewStyle(.linear)
            .tint(WidgetColors.accent)
            .scaleEffect(x: 1.04, y: height / 3, anchor: .center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Group {
                if let left = rest.pausedRemaining {
                    Text("\(Fmt.clock(left)) paused").fixedSize()
                } else {
                    // A timer text has no usable ideal width (fixedSize on it is the likely cause of the Live Activity renderer crashes, see docs/HANDOFF.md),
                    // so it gets a set width that fits "59:59".
                    Text(timerInterval: rest.startedAt...max(rest.endsAt, rest.startedAt), countsDown: true)
                        .frame(width: 52)
                }
            }
            .font(.system(size: 17, weight: .semibold).monospacedDigit())
            .foregroundStyle(WidgetColors.text)
            .multilineTextAlignment(.center)
            // The fill moves under the centred countdown and white on the light fill is only 2.6:1, so the text sits on
            // its own dark pill (white on #06121F is about 17:1 wherever the fill is).
            .padding(.horizontal, 8)
            .padding(.vertical, 1)
            .background(WidgetColors.onAccent, in: Capsule())
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: height)
        .background(WidgetColors.accentTint)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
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
        .foregroundStyle(state.visibleRest(isStale: isStale) != nil ? WidgetColors.accent : WidgetColors.text)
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
            if let name = state.shownExercise(isStale: isStale) {
                // Own line above the bar (the leading region beside Skip is too narrow for most names).
                Text(name)
                    .font(.headline)
                    .foregroundStyle(WidgetColors.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let rest = state.visibleRest(isStale: isStale) {
                ActivityRestBar(rest: rest, height: 30)
            } else {
                Text(state.setsLine(isStale: isStale))
                    .foregroundStyle(WidgetColors.textDim)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ActivityNextRow(state: state, isStale: isStale)
        }
        .font(.subheadline)
    }
}

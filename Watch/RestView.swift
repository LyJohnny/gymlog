import GymCore
import SwiftUI

/// Rest countdown after Done: ring and time driven by the end Date, next set, Skip and +15 s.
struct RestView: View {
    let store: WatchStore
    let rest: RestTimerState
    let heartRate: Double?
    @Environment(\.isLuminanceReduced) private var isDimmed

    private let lineWidth: CGFloat = 7

    var body: some View {
        VStack(spacing: 5) {
            GeometryReader { geo in
                let diameter = min(geo.size.width, geo.size.height)
                TimelineView(.periodic(from: rest.startedAt, by: isDimmed ? 1 : 0.25)) { context in
                    dial(at: context.date, diameter: diameter, isCoarse: context.cadence == .minutes)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .overlay(alignment: .topLeading) { WorkoutStatus(isReachable: store.isReachable, bpm: heartRate).padding(.leading, 6).offset(y: -14) }
            if let next = store.snapshot.nextSet {
                Text("Next \(Text(nextText(next)).foregroundStyle(WatchTheme.text).fontWeight(.semibold))")
                    .font(.system(size: 14).monospacedDigit())
                    .foregroundStyle(WatchTheme.textDim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            HStack(spacing: 6) {
                Button("Skip") { store.skipRest() }
                Button("+15 s") { store.addRest() }
            }
            .buttonStyle(WatchButtonStyle(kind: .quiet, height: 40))
            .opacity(isDimmed ? 0.5 : 1)
        }
        // Uses the bottom safe area for a bigger ring; the insets keep the capsules clear of the round corners.
        .padding(.horizontal, 8)
        .padding(.bottom, 10)
        .ignoresSafeArea(edges: .bottom)
    }

    private func dial(at date: Date, diameter: CGFloat, isCoarse: Bool) -> some View {
        let left = rest.remaining(at: date)
        // Sized for the longest value of this rest, so the digits do not jump from "10:00" to "9:59".
        let size = RestDial.fontSize(diameter: diameter, lineWidth: lineWidth, text: Fmt.clock(max(rest.total, left)))
        return ZStack {
            Circle().inset(by: lineWidth / 2).stroke(WatchTheme.field, lineWidth: lineWidth)
            Circle().inset(by: lineWidth / 2)
                .trim(from: 0, to: rest.progress(at: date))
                .stroke(WatchTheme.accent.opacity(isDimmed ? 0.6 : 1), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(isCoarse && !rest.isPaused ? RestDial.coarse(left) : Fmt.clock(left.rounded(.up)))
                    .font(.system(size: size, weight: .bold).monospacedDigit())
                    .foregroundStyle(WatchTheme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: (diameter - 2 * lineWidth) * 0.86)
                Text(rest.isPaused ? "Paused" : "Rest")
                    .font(.system(size: 12))
                    .foregroundStyle(WatchTheme.textDim)
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .combine)
    }

    /// "90 lb × 8", or the exercise's name when the next set belongs to another one.
    private func nextText(_ next: (exercise: WatchSnapshot.Exercise, set: WatchSnapshot.SetItem, position: WatchSnapshot.Position)) -> String {
        next.exercise.name == rest.exerciseName ? next.set.target : next.exercise.name
    }
}

/// The moment a rest ends with the app in front (with the haptic): full green ring and what comes next. Goes to the set
/// screen by itself, or at once with a tap.
struct RestOverView: View {
    let store: WatchStore

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().inset(by: 3.5).stroke(WatchTheme.good, lineWidth: 7)
                Image(systemName: "checkmark").font(.system(size: 34, weight: .bold)).foregroundStyle(WatchTheme.good)
            }
            .frame(width: 84, height: 84)
            Text("Rest over").font(.system(size: 22, weight: .bold)).foregroundStyle(WatchTheme.text)
            if let next = store.snapshot.nextSet {
                Text(next.set.target)
                    .font(.system(size: 17, weight: .semibold).monospacedDigit())
                    .foregroundStyle(WatchTheme.text)
                Text(next.exercise.name)
                    .font(.system(size: 13))
                    .foregroundStyle(WatchTheme.textDim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { store.dismissRestOver() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

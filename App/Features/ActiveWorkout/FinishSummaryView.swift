import GymCore
import SwiftUI

/// After Finish: stars, "Great Job!", nth workout, a history-style card and the PR list. Asks to update the template
/// when values changed and the "always update" setting is off.
struct FinishSummaryView: View {
    @Environment(WorkoutSession.self) private var session
    let summary: WorkoutSession.FinishSummary
    @State private var askUpdate = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var workout: Workout { summary.workout }
    private var prSets: [(String, SetEntry)] {
        workout.sortedEntries.flatMap { e in e.sortedSets.filter(\.isPR).map { (e.exercise?.name ?? "", $0) } }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { session.dismissSummary() } label: {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Theme.text)
                        .frame(width: 34, height: 28)
                        .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.fieldRadius, style: .continuous))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Close")
                Spacer()
                ShareLink(item: shareText) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 34, height: 28)
                        .background(Theme.accentTint, in: RoundedRectangle(cornerRadius: Theme.fieldRadius, style: .continuous))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Share workout")
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)
            ScrollView {
                VStack(spacing: 18) {
                    HStack(alignment: .center, spacing: 18) {
                        star(28).rotationEffect(.degrees(-12)).offset(y: 10)
                        star(46)
                        star(28).rotationEffect(.degrees(12)).offset(y: 10)
                    }
                    .padding(.top, 4)
                    VStack(spacing: 10) {
                        Text("Great Job!").font(.system(size: 28, weight: .bold))
                        Text("You completed your \(Fmt.ordinal(summary.workoutNumber)) workout!")
                            .font(.system(size: 16)).foregroundStyle(Theme.textDim)
                            .multilineTextAlignment(.center)
                    }
                    card
                        .padding(.top, 110)
                    if summary.templateUpdated {
                        Label("Template updated with today's values", systemImage: "checkmark.circle")
                            .font(.system(size: 14)).foregroundStyle(Theme.textDim)
                    }
                    if !prSets.isEmpty { prList }
                }
                .padding(16)
            }
            Button("Done") { session.dismissSummary() }
                .buttonStyle(.primary)
                .accessibilityIdentifier("summaryDone")
                .padding(16)
        }
        .background { if !reduceMotion { FallingStars() } }
        .background(Theme.bg)
        .onAppear { askUpdate = summary.wouldUpdateTemplate && !summary.templateUpdated }
        .alert("Update Template", isPresented: $askUpdate) {
            Button("Update Values") { session.updateTemplateFromWorkout(workout) }
            Button("Keep Original", role: .cancel) {}
        } message: {
            Text("You've made changes from your original template. Would you like to update it?")
        }
    }

    private func star(_ size: CGFloat) -> some View {
        Image(systemName: "star.fill").font(.system(size: size)).foregroundStyle(Theme.gold)
    }

    /// The same card as History (Strong reuses its history card here).
    private var card: some View { WorkoutCard(workout: workout) }

    private var shareText: String {
        let lines = workout.sortedEntries.map { e in
            "\(e.exercise?.name ?? "Exercise"): " + e.sortedSets.map { Fmt.set(weight: $0.weight, reps: $0.reps) }.joined(separator: ", ")
        }
        return ([workout.name, HistoryFmt.cardDate(workout.startedAt)] + lines).joined(separator: "\n")
    }

    private var prList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Personal Records").font(.system(size: 17, weight: .semibold))
            ForEach(Array(prSets.enumerated()), id: \.offset) { _, item in
                HStack {
                    Image(systemName: "trophy.fill").foregroundStyle(Theme.gold)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Fmt.set(weight: item.1.weight, reps: item.1.reps).timesSign).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                        Text(prKinds(item.1)).font(.system(size: 13)).foregroundStyle(Theme.textDim)
                    }
                    Spacer()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle(padding: 14)
    }

    private func prKinds(_ set: SetEntry) -> String {
        var kinds: [String] = []
        if set.isWeightPR { kinds.append("Max weight") }
        if set.isOneRMPR { kinds.append("Est. 1RM") }
        if set.isVolumePR { kinds.append("Max volume") }
        if set.isRepPR { kinds.append("Most reps at this weight") }
        return kinds.joined(separator: " · ")
    }
}

/// Strong's celebration: grey stars drifting down behind the summary for a few seconds. Not shown with Reduce Motion.
private struct FallingStars: View {
    private struct Star { let x, size, speed, phase, spin: Double; let bright: Bool }
    private let stars: [Star] = (0..<26).map { i in
        var g = SeededRandom(seed: UInt64(i + 1))
        return Star(x: g.next(), size: 10 + g.next() * 14, speed: 0.10 + g.next() * 0.12, phase: g.next(),
                    spin: (g.next() - 0.5) * 120, bright: g.next() > 0.8)
    }
    @State private var start = Date()
    private let duration: Double = 6

    var body: some View {
        TimelineView(.animation(paused: Date().timeIntervalSince(start) > duration)) { context in
            let t = context.date.timeIntervalSince(start)
            let fade = max(0, min(1, (duration - t) / 1.5))
            Canvas { ctx, size in
                guard fade > 0, let symbol = ctx.resolveSymbol(id: 0) else { return }
                for s in stars {
                    let y = ((s.phase + t * s.speed).truncatingRemainder(dividingBy: 1.1) - 0.05) * size.height
                    var c = ctx
                    c.opacity = (s.bright ? 0.75 : 0.35) * fade
                    c.translateBy(x: s.x * size.width, y: y)
                    c.rotate(by: .degrees(s.spin * t))
                    c.scaleBy(x: s.size / 20, y: s.size / 20)
                    c.draw(symbol, at: .zero)
                }
            } symbols: {
                Image(systemName: "star.fill").font(.system(size: 20)).foregroundStyle(Theme.textDim).tag(0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .ignoresSafeArea()
    }
}

/// Small deterministic generator so the star field looks the same on every render.
private struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 }
    mutating func next() -> Double {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return Double(state % 10_000) / 10_000
    }
}

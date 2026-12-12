import GymCore
import SwiftUI

/// After Finish: the workout number, name and three big numbers, a gold records banner (with falling stars)
/// only when there is a PR, a history-style card and the PR list. Asks to update the template
/// when values changed and the "always update" setting is off.
struct FinishSummaryView: View {
    @Environment(WorkoutSession.self) private var session
    let summary: WorkoutSession.FinishSummary
    @State private var askUpdate = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Flips on appear: the numbers and cards come in one after another (`staggered`).
    @State private var shown = false

    private var workout: Workout { summary.workout }
    private var prSets: [(String, SetEntry)] {
        workout.sortedEntries.flatMap { e in e.sortedSets.filter(\.isPR).map { (e.exercise?.name ?? "", $0) } }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                HeaderIconButton(systemImage: "xmark", label: "Close") { session.dismissSummary() }
                Spacer()
                ShareLink(item: shareText) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .frame(width: 40, height: 40)
                        .background(Theme.field, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .accessibilityLabel("Share workout")
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    hero
                    if prCount > 0 { recordBanner.staggered(3, shown: shown, reduceMotion: reduceMotion) }
                    card.staggered(4, shown: shown, reduceMotion: reduceMotion)
                    if summary.templateUpdated {
                        Label("Template updated with today's values", systemImage: "checkmark.circle")
                            .appFont(14).foregroundStyle(Theme.textDim)
                            .staggered(5, shown: shown, reduceMotion: reduceMotion)
                    }
                    if !prSets.isEmpty { prList.staggered(5, shown: shown, reduceMotion: reduceMotion) }
                }
                .padding(16)
            }
            Button("Done") { session.dismissSummary() }
                .buttonStyle(.primary)
                .accessibilityIdentifier("summaryDone")
                .padding(16)
        }
        // Stars only for a new record; otherwise the numbers speak.
        .background { if !reduceMotion && prCount > 0 { FallingStars() } }
        .background(Theme.bg)
        .onAppear {
            askUpdate = summary.wouldUpdateTemplate && !summary.templateUpdated
            shown = true
        }
        .alert("Update Template", isPresented: $askUpdate) {
            Button("Update Values") { session.updateTemplateFromWorkout(workout) }
            Button("Keep Original", role: .cancel) {}
        } message: {
            Text("You've made changes from your original template. Would you like to update it?")
        }
    }

    private var prCount: Int { max(summary.prCount, prSets.count) }

    /// "WORKOUT #1,374", the name, then duration / volume / sets as big numbers.
    private var hero: some View {
        VStack(alignment: .leading, spacing: 6) {
            Overline("Workout #\(Fmt.weight(Double(summary.workoutNumber)))")
            Text(workout.name)
                .appFont(24, .bold)
                .foregroundStyle(Theme.text)
                .lineLimit(2)
            HStack(alignment: .top, spacing: 12) {
                stat(Fmt.duration(summary.duration), "Duration").staggered(0, shown: shown, reduceMotion: reduceMotion)
                stat(Fmt.weight(summary.volume), "Volume lb").staggered(1, shown: shown, reduceMotion: reduceMotion)
                stat("\(setCount)", "Sets").staggered(2, shown: shown, reduceMotion: reduceMotion)
            }
            .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("summaryHero")
    }

    private var setCount: Int { workout.entries.reduce(0) { $0 + $1.sets.filter(\.isCompleted).count } }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).numberFont(32).foregroundStyle(Theme.text).heroNumber()
            Overline(label)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var recordBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "trophy.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.gold)
            Text(prCount == 1 ? "1 new record" : "\(prCount) new records")
                .appFont(17, .semibold)
                .foregroundStyle(Theme.gold)
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Theme.goldTint, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("summaryRecords")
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
            Text("Personal Records").appFont(17, .semibold)
            ForEach(Array(prSets.enumerated()), id: \.offset) { _, item in
                HStack {
                    Image(systemName: "trophy.fill").foregroundStyle(Theme.gold)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Fmt.set(weight: item.1.weight, reps: item.1.reps).timesSign).appFont(15, .semibold, mono: true)
                        Text(prKinds(item.1)).appFont(13).foregroundStyle(Theme.textDim)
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

private extension View {
    /// Summary entrance (pass 8): rises 14 pt and fades in, 50 ms after the item before it; each step 0.28 s.
    /// Reduce Motion: shown at once. Hidden items still sit in the layout, so nothing shifts as they arrive.
    func staggered(_ index: Int, shown: Bool, reduceMotion: Bool) -> some View {
        let visible = shown || reduceMotion
        return self.opacity(visible ? 1 : 0)
            .offset(y: visible ? 0 : 14)
            .animation(reduceMotion ? nil : .snappy(duration: 0.28).delay(0.12 + 0.05 * Double(index)), value: shown)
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
                Image(systemName: "star.fill").font(.system(size: 20)).foregroundStyle(Theme.gold).tag(0)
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

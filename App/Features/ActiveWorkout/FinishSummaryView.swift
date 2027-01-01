import GymCore
import SwiftData
import SwiftUI

/// After Finish: a celebration on every finish, after the reference's sequence (pass 10, measured at 60 fps): the
/// workout collapses into the history card (`WorkoutSheet`), the card pops from ~60% to full size, three stars pop in
/// over "Nice work!" and a burst of stars spreads from the header and falls across the whole screen for a few seconds,
/// in front of everything (never blocking a tap: Done works at once). White stars without a record, more of them
/// and a share of gold with one. Below the header: the workout number, name and three big numbers, a gold records
/// banner when there is a PR, the history card and the PR list. Asks to update the template
/// when values changed and the "always update" setting is off.
struct FinishSummaryView: View {
    @Environment(WorkoutSession.self) private var session
    let summary: WorkoutSession.FinishSummary
    @State private var askUpdate = false
    @State private var savedTemplate: WorkoutTemplate?
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Flips on appear: the numbers and cards come in one after another (`staggered`).
    @State private var shown = false
    /// Close and Share sit where Finish was, so a second tap on Finish must not reach them: they answer once the finish
    /// transition is over (`settled`, set when the entrance animation has really ended, however slow the phone) and at
    /// least 1 s has passed (`pastSecondTap`; the only guard with Reduce Motion, where there is no transition). 0.5 s
    /// was too short: a second tap 0.8 s after the first opened the share sheet. Done, at the bottom, is live at once.
    @State private var settled = false
    @State private var pastSecondTap = false
    private var headerArmed: Bool { settled && pastSecondTap }
    /// The name and big numbers on screen: the stars dim behind them.
    @State private var heroFrame = CGRect.zero

    private var workout: Workout { summary.workout }
    private var prSets: [(String, SetEntry)] {
        // None on an exercise's first session: records start from the second.
        workout.sortedEntries.flatMap { e in Stats.recordSets(e).map { (e.exercise?.name ?? "", $0) } }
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
            .overlay {
                // Swallows taps (instead of passing them to the screen behind) until armed.
                if !headerArmed { Color.clear.contentShape(Rectangle()).onTapGesture {}.accessibilityHidden(true) }
            }
            .task {
                try? await Task.sleep(for: .seconds(1))
                pastSecondTap = true
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    CelebrationHeader(record: prCount > 0, shown: shown, reduceMotion: reduceMotion)
                    hero
                    if prCount > 0 { recordBanner.staggered(3, shown: shown, reduceMotion: reduceMotion) }
                    card.popIn(shown: shown, reduceMotion: reduceMotion)
                    if summary.templateUpdated {
                        Label("Template updated with today's values", systemImage: "checkmark.circle")
                            .appFont(14).foregroundStyle(Theme.textDim)
                            .staggered(5, shown: shown, reduceMotion: reduceMotion)
                    }
                    if !prSets.isEmpty { prList.staggered(5, shown: shown, reduceMotion: reduceMotion) }
                }
                .padding(16)
            }
            VStack(spacing: 4) {
                // A workout not started from a template (or whose template is gone) can become one here, the same copy
                // as History's "...".
                if savedTemplate == nil, session.template(for: workout) == nil {
                    Button("Save as Template") {
                        let template = HistoryActions.saveAsTemplate(workout, context: context)
                        workout.templateID = template.id // now from that template, so it isn't offered again
                        savedTemplate = template
                    }
                        .buttonStyle(.primary(.tint))
                        .accessibilityIdentifier("summarySaveTemplate")
                } else if savedTemplate != nil {
                    Label("Saved to your templates on Start", systemImage: "checkmark.circle")
                        .appFont(15).foregroundStyle(Theme.textDim)
                        .frame(minHeight: 52)
                        .accessibilityIdentifier("summaryTemplateSaved")
                }
                Button("Done") { session.dismissSummary() }
                    .buttonStyle(.primary)
                    .accessibilityIdentifier("summaryDone")
            }
            .padding(16)
        }
        // Stars on every finish, across the whole screen but behind the words, numbers and cards, and dimmed behind the
        // name and big numbers once those are in, so the summary can be read from the start.
        .background { if !reduceMotion { StarBurst(record: prCount > 0, quiet: heroFrame) } }
        .background(Theme.bg)
        .onAppear {
            askUpdate = summary.wouldUpdateTemplate && !summary.templateUpdated
            withAnimation(reduceMotion ? nil : .cardPop, completionCriteria: .removed) { shown = true } completion: { settled = true }
        }
        .alert("Update Template", isPresented: $askUpdate) {
            Button("Update Values") { session.updateTemplateFromWorkout(workout) }
            Button("Keep Original", role: .cancel) {}
        } message: {
            Text("You've made changes from your original template. Would you like to update it?")
        }
    }

    private var prCount: Int { prSets.count }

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
                stat(Fmt.weight(lb: summary.volume), "Volume \(WeightUnit.current.label)").staggered(1, shown: shown, reduceMotion: reduceMotion)
                stat("\(setCount)", "Sets").staggered(2, shown: shown, reduceMotion: reduceMotion)
            }
            .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("summaryHero")
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { heroFrame = $0 }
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

private extension Animation {
    /// The history card's pop, the longest part of the finish transition.
    static let cardPop = Animation.spring(response: 0.3, dampingFraction: 0.62).delay(0.15)
}

private extension View {
    /// Summary entrance: rises 14 pt and fades in, 50 ms after the item before it; each step 0.28 s.
    /// Reduce Motion: shown at once. Hidden items still sit in the layout, so nothing shifts as they arrive.
    func staggered(_ index: Int, shown: Bool, reduceMotion: Bool) -> some View {
        let visible = shown || reduceMotion
        return self.opacity(visible ? 1 : 0)
            .offset(y: visible ? 0 : 14)
            .animation(reduceMotion ? nil : .snappy(duration: 0.28).delay(0.1 + 0.05 * Double(index)), value: shown)
    }

    /// The history card's pop (reference: it forms where the workout collapsed, ~170 ms, then springs from ~60% to
    /// full size by ~370 ms). Reduce Motion: shown at once.
    func popIn(shown: Bool, reduceMotion: Bool) -> some View {
        let visible = shown || reduceMotion
        return self.scaleEffect(visible ? 1 : 0.6)
            .opacity(visible ? 1 : 0)
            .animation(reduceMotion ? nil : .cardPop, value: shown)
    }
}

/// Three stars that pop in one after another (the middle one larger) over a generic congratulation, at the top of the
/// summary on every finish. Always gold, like the reference (pass 10; the record is told by the text, the falling
/// stars and the records banner). Reduce Motion: shown at once.
private struct CelebrationHeader: View {
    let record: Bool
    let shown: Bool
    let reduceMotion: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 10) {
                star(0, size: 28)
                star(1, size: 40)
                star(2, size: 28)
            }
            Text(record ? "New record. Nice work!" : "Nice work!")
                .appFont(22, .bold)
                .foregroundStyle(Theme.text)
                .staggered(0, shown: shown, reduceMotion: reduceMotion)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("summaryCelebration")
    }

    private func star(_ i: Int, size: CGFloat) -> some View {
        let visible = shown || reduceMotion
        return Image(systemName: "star.fill")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(Theme.gold)
            .scaleEffect(visible ? 1 : 0.2)
            .opacity(visible ? 1 : 0)
            .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.5).delay(0.03 + 0.06 * Double(i)),
                       value: shown)
            .accessibilityHidden(true)
    }
}

/// The finish star burst (pass 10, after the reference at 60 fps): 220 stars (300 with a record) burst from the
/// celebration header across the screen's width in ~0.3 s, then sink slowly and spin, staying mostly in the top half,
/// and thin out over 2.2-4 s (3-4.8 s with a record). White to grey without a record; with one, about 40%
/// are gold. Drawn in one Canvas; the timeline stops when the last star is gone. Not shown with Reduce Motion.
private struct StarBurst: View {
    private struct Star {
        let x, y: Double          // start, unit coordinates around the burst centre
        let vx, vy: Double        // burst velocity (screen widths / heights per second), decays fast
        let fall: Double          // gravity, screen heights / s^2
        let size, spin, delay, life, alpha: Double
        let gold: Bool
    }
    /// Global frame of the text to keep readable.
    let quiet: CGRect
    private let stars: [Star]
    private let duration: Double
    @State private var start = Date()
    @State private var over = false

    /// Burst centre: on the three header stars (~20% down the screen).
    private static let centre = (x: 0.5, y: 0.2)

    init(record: Bool, quiet: CGRect) {
        self.quiet = quiet
        let count = record ? 300 : 220
        var g = SeededRandom(seed: record ? 7 : 3)
        var list: [Star] = []
        var longest = 0.0
        for _ in 0..<count {
            let angle = g.next() * 2 * .pi
            let r = 0.01 + g.next() * 0.05
            // Width units per second; the burst covers the screen's width in ~0.3 s (velocity decays fast, see body).
            // Vertical components are scaled by width/height (~0.46) so the burst is round on screen.
            let speed = 0.5 + pow(g.next(), 0.7) * 3.6
            let star = Star(x: Self.centre.x + cos(angle) * r, y: Self.centre.y + sin(angle) * r * 0.46,
                            vx: cos(angle) * speed, vy: sin(angle) * speed * 0.46,
                            fall: 0.02 + g.next() * 0.05,
                            size: 6 + pow(g.next(), 1.5) * 10, spin: (g.next() - 0.5) * 200,
                            delay: g.next() * 0.08, life: (record ? 3 : 2.2) + g.next() * 1.8,
                            alpha: 0.4 + g.next() * 0.6, gold: record && g.next() < 0.4)
            longest = max(longest, star.delay + star.life)
            list.append(star)
        }
        stars = list
        duration = longest
    }

    var body: some View {
        TimelineView(.animation(paused: over)) { context in
            let t = context.date.timeIntervalSince(start)
            GeometryReader { geo in
            let origin = geo.frame(in: .global).origin
            let quiet = quiet.offsetBy(dx: -origin.x, dy: -origin.y).insetBy(dx: -20, dy: -4)
            // The burst passes at full strength; the stars behind the numbers then dim (0.25-0.6 s).
            let dim = 1 - 0.85 * min(1, max(0, (t - 0.25) / 0.35))
            Canvas { ctx, size in
                guard !over, let white = ctx.resolveSymbol(id: 0), let gold = ctx.resolveSymbol(id: 1) else { return }
                for s in stars {
                    let age = t - s.delay
                    guard age > 0, age < s.life else { continue }
                    // Burst: velocity decays with a 0.125 s time constant (the spread is done in ~0.3 s), then the star
                    // sinks slowly (the reference keeps its stars around the header for ~2 s).
                    let spread = (1 - exp(-age * 8)) / 8
                    let x = (s.x + s.vx * spread) * size.width
                    let y = (s.y + s.vy * spread + 0.02 * age + 0.5 * s.fall * age * age) * size.height
                    guard y < size.height + 20, x > -20, x < size.width + 20 else { continue }
                    let appear = min(1, age / 0.12)
                    let fadeOut = min(1, (s.life - age) / 0.8)
                    var c = ctx
                    c.opacity = s.alpha * min(appear, fadeOut) * (quiet.contains(CGPoint(x: x, y: y)) ? dim : 1)
                    c.translateBy(x: x, y: y)
                    c.rotate(by: .degrees(s.spin * age))
                    let scale = s.size / 20 * (0.4 + 0.6 * appear)
                    c.scaleBy(x: scale, y: scale)
                    c.draw(s.gold ? gold : white, at: .zero)
                }
            } symbols: {
                Image(systemName: "star.fill").font(.system(size: 20)).foregroundStyle(Theme.text).tag(0)
                Image(systemName: "star.fill").font(.system(size: 20)).foregroundStyle(Theme.gold).tag(1)
            }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .ignoresSafeArea()
        // Stop the per-frame timeline once the last star is gone.
        .task {
            try? await Task.sleep(for: .seconds(duration))
            over = true
        }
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

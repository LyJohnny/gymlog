import SwiftUI

/// The in-app "are you sure?" card (PromptCard) for workout choices (cancel, discard paused, finish with unticked
/// sets): scrim, centred 24-radius card with a faint edge, bold title, one line of text, stacked 52 pt capsules with
/// the main action first and the safe choice last as plain text. Tapping the backdrop picks the
/// `.cancel` action (the safe one). Other dialogs in the app stay system dialogs.
struct AppPrompt {
    struct Action: Identifiable {
        enum Role { case destructive, confirm, cancel }
        let title: String
        var role: Role = .confirm
        /// Accessibility identifier (UI tests); defaults to the title.
        var identifier: String?
        var run: () -> Void = {}
        var id: String { identifier ?? title }
    }

    let title: String
    let message: String
    let actions: [Action]
}

extension AppPrompt {
    /// "Finish Workout?" when some sets are not ticked (active workout and a paused one finished from Start).
    static func finishWorkout(_ finish: @escaping (_ discardUnfinished: Bool) -> Void) -> AppPrompt {
        AppPrompt(title: "Finish Workout?",
                  message: "Unfinished sets will be discarded unless you complete them.",
                  actions: [.init(title: "Complete Unfinished Sets") { finish(false) },
                            .init(title: "Discard Unfinished Sets", role: .destructive) { finish(true) },
                            .init(title: "Cancel", role: .cancel)])
    }
}

extension View {
    /// Shows `prompt` while `isPresented` is true. The chosen action runs after the card is gone.
    func appPrompt(isPresented: Binding<Bool>, _ prompt: AppPrompt?) -> some View {
        modifier(AppPromptModifier(isPresented: isPresented, prompt: prompt))
    }
}

private struct AppPromptModifier: ViewModifier {
    @Binding var isPresented: Bool
    let prompt: AppPrompt?
    @State private var chosen: (() -> Void)?

    func body(content: Content) -> some View {
        content
            // A full-screen cover so the card also covers the tab bar and the workout sheet, and VoiceOver treats it
            // as its own screen. Its slide-up is switched off; the card fades in itself.
            .fullScreenCover(isPresented: $isPresented, onDismiss: {
                chosen?()
                chosen = nil
            }) {
                Group {
                    if let prompt {
                        AppPromptView(prompt: prompt) { action in
                            chosen = action.run
                            var t = Transaction()
                            t.disablesAnimations = true
                            withTransaction(t) { isPresented = false }
                        }
                    }
                }
                .presentationBackground(.clear)
            }
            .transaction(value: isPresented) { $0.disablesAnimations = true }
    }
}

private struct AppPromptView: View {
    let prompt: AppPrompt
    var choose: (AppPrompt.Action) -> Void
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var safeAction: AppPrompt.Action? { prompt.actions.first { $0.role == .cancel } }

    var body: some View {
        ZStack {
            Theme.scrim.opacity(shown ? 1 : 0)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { if let safeAction { pick(safeAction) } }
                .accessibilityHidden(true)
                .accessibilityIdentifier("promptBackdrop")
            // Very large text: the card scrolls instead of running off screen.
            ViewThatFits(in: .vertical) {
                card
                ScrollView { card.padding(.vertical, 20) }.scrollBounceBehavior(.basedOnSize)
            }
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown || reduceMotion ? 1 : 0.94)
        }
        .onAppear {
            if prompt.actions.contains(where: { $0.role == .destructive }) { Haptics.warning() }
            withAnimation(reduceMotion ? .easeOut(duration: 0.18) : .spring(response: 0.3, dampingFraction: 0.85)) { shown = true }
        }
    }

    private var card: some View {
        VStack(spacing: 0) {
            Text(prompt.title)
                .appFont(20, .bold)
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(prompt.message)
                .appFont(15)
                .foregroundStyle(Theme.textDim)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            VStack(spacing: 8) {
                ForEach(prompt.actions) { action in
                    if action.role == .cancel {
                        // The safe choice: a plain text button at the bottom.
                        Button(action.title) { pick(action) }
                            .appFont(17, .semibold)
                            .foregroundStyle(Theme.textDim)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                            .buttonStyle(.pressable)
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier(action.id)
                    } else {
                        Button(action.title) { pick(action) }
                            .buttonStyle(.primary(kind(for: action)))
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier(action.id)
                    }
                }
            }
            .padding(.top, 20)
        }
        .padding(20)
        .frame(maxWidth: 320)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
        .padding(.horizontal, 28)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { if let safeAction { pick(safeAction) } }
        .accessibilityIdentifier("appPrompt")
    }

    /// The first non-cancel action is the main one (accent, or danger when it destroys something); the rest are quiet.
    private func kind(for action: AppPrompt.Action) -> PrimaryButtonStyle.Kind {
        let isFirst = prompt.actions.first { $0.role != .cancel }?.id == action.id
        switch action.role {
        case .destructive: return .danger
        case .confirm: return isFirst ? .accent : .tint
        case .cancel: return .neutral
        }
    }

    private func pick(_ action: AppPrompt.Action) {
        withAnimation(.easeIn(duration: 0.12)) { shown = false } completion: { choose(action) }
    }
}

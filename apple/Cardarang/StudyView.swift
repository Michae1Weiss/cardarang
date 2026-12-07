// The study screen: the shown card over a blank one that grows into place as the card is
// dragged away. Tap or Space uncovers; a swipe or an arrow key grades and throws the card; the
// back button or Delete shows the cards answered before. StudySession holds the state.

import SwiftUI

struct StudyView: View {
    let library: Library
    @State private var session: StudySession
    /// The card on screen; it stays while thrown, until the session's next face replaces it.
    @State private var face: StudySession.Face?
    /// The card under `face`, replaced together with it: the session moves on while the card
    /// is still in the air, and the one underneath must not change before it has landed.
    @State private var below: StudySession.Face?
    @State private var started = false
    @State private var revealed = Debug.reveal
    @State private var offset = CGSize(width: Debug.drag, height: 0)
    @State private var width: CGFloat = 1
    @State private var throwing = false
    /// A tap during a throw is meant for the next card, which takes this as its `revealed`.
    @State private var revealNext = false
    /// Set while the card is dragged past the throw threshold; crossing it is felt.
    @State private var armed = false
    @FocusState private var focused: Bool

    /// A drag past this fraction of the width grades the card when released.
    private let throwFraction: CGFloat = 0.35
    private let tick = Haptic(heavy: false)
    private let thud = Haptic(heavy: true)
    private let cardWidth: CGFloat = 620

    init(library: Library, scope: String?) {
        self.library = library
        _session = State(initialValue: StudySession(library: library, scope: scope))
    }

    var body: some View {
        ZStack {
            if let failure = library.failure {
                ContentUnavailableView(
                    "Cannot study", systemImage: "exclamationmark.triangle", description: Text(failure))
            } else if let face {
                stack(face)
            } else if started {
                ContentUnavailableView(
                    "Nothing left for now", systemImage: "checkmark.circle", description: laterToday)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max($0, 1) }
        .background(Color.groupedBackground)
        .inlineTitle()
        // The back button and the edge swipe stay; the back swipe iOS 26 starts anywhere on the
        // screen would take a swipe right away from grading.
        .background(ContentSwipeBackBlocker())
        .toolbar {
            #if os(iOS)
            ToolbarItem(placement: .principal) {
                if let progress = session.progress {
                    Text("\(progress.index) of \(progress.total)")
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            #endif
            ToolbarItem(placement: .barTrailing) {
                Button("Previous card", systemImage: "arrow.uturn.backward", action: back)
                    .disabled(!session.canGoBack || throwing)
                    .help("Previous card (Delete)")
            }
        }
        #if os(macOS)
        // Under the title, as a Mac window says where it is; the iPhone's capsule in the bar
        // looked like a button here.
        .navigationSubtitle(session.progress.map { "\($0.index) of \($0.total)" } ?? "")
        #endif
        // What the keys and swipes do, quietly under the card; each can be clicked too.
        .safeAreaInset(edge: .bottom) {
            if face != nil {
                KeyHints(revealed: revealed, reveal: toggleReveal, grade: grade)
                    .disabled(throwing)
            }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onKeyPress(.space) {
            toggleReveal()
            return .handled
        }
        .onKeyPress(.rightArrow) {
            grade(.knew)
            return .handled
        }
        .onKeyPress(.leftArrow) {
            grade(.forgot)
            return .handled
        }
        .onKeyPress(.delete) {
            back()
            return .handled
        }
        .task {
            await session.start()
            face = session.face
            below = session.underneath
            started = true
        }
    }

    private func stack(_ face: StudySession.Face) -> some View {
        // Grows from 94 % to full size as the card on top moves half the width away.
        let grow = min(abs(offset.width) / (width * 0.5), 1)
        return ZStack {
            if let next = below {
                // Drawn as it will be shown, so replacing the thrown card with it changes nothing.
                CardView(card: next.card, revealed: next.answer != nil, answer: next.answer)
                    .frame(maxWidth: cardWidth)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                    .scaleEffect(0.94 + 0.06 * grow)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            if offset.width != 0 {
                GradeReveal(offset: offset.width, armed: abs(offset.width) > width * throwFraction)
                    .frame(maxWidth: cardWidth)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            CardView(card: face.card, revealed: revealed, answer: face.answer)
                .frame(maxWidth: cardWidth)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .offset(offset)
                .rotationEffect(.degrees(Double(offset.width / width) * 16))
                .onTapGesture(perform: toggleReveal)
                .gesture(drag)
                // A new identity per showing, so the next card is inserted in place instead of
                // animating back from where the last one was thrown.
                .id(face.token)
        }
    }

    private var laterToday: Text? {
        guard let n = library.outlook?.laterToday, n > 0 else { return nil }
        return Text(n == 1 ? "1 more later today" : "\(n) more later today")
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                guard !throwing else { return }
                // Sideways only: the card never follows the finger up or down.
                offset = CGSize(width: value.translation.width, height: 0)
                let past = abs(offset.width) > width * throwFraction
                if past != armed {
                    armed = past
                    if past { tick.play() } else { tick.prepare() }
                }
            }
            .onEnded { value in
                guard !throwing else { return }
                armed = false
                let dx = value.translation.width
                let flick = value.predictedEndTranslation.width
                // A short fast flick counts only when it is clearly meant: past half the
                // threshold and heading well beyond the edge in the same direction.
                let flung = abs(dx) > width * throwFraction / 2 && abs(flick) > width && dx * flick > 0
                if abs(dx) > width * throwFraction || flung {
                    grade(dx > 0 ? .knew : .forgot)
                } else {
                    withAnimation(.spring(duration: 0.3, bounce: 0)) { offset = .zero }
                }
            }
    }

    private func toggleReveal() {
        if throwing {
            revealNext.toggle()
        } else {
            revealed.toggle()
        }
    }

    private func grade(_ answer: Answer) {
        guard face != nil, !throwing else { return }
        throwing = true
        revealNext = false
        thud.play()
        // Stored while the card flies out; the next card is shown once both are done.
        let stored = Task { await session.grade(answer) }
        let direction: CGFloat = answer == .knew ? 1 : -1
        withAnimation(.easeIn(duration: 0.18)) {
            offset = CGSize(width: direction * width * 1.5, height: offset.height)
        } completion: {
            Task {
                await stored.value
                // An answered card met again going forward is shown uncovered, as going back does.
                show(session.face, revealed: session.face?.answer != nil || revealNext)
                throwing = false
                if session.face == nil { await library.refresh() }
            }
        }
    }

    private func back() {
        guard !throwing, session.canGoBack else { return }
        session.back()
        // A card answered before is shown uncovered, with its grade.
        show(session.face, revealed: true)
    }

    /// Without animation: the card underneath already looks like `next`.
    private func show(_ next: StudySession.Face?, revealed: Bool) {
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            face = next
            below = session.underneath
            offset = .zero
            self.revealed = revealed
        }
    }
}

/// While its view is on screen, turns off the navigation stack's back swipe that starts anywhere
/// on the content (iOS 26); the swipe from the edge is a separate gesture and stays.
#if os(iOS)
private struct ContentSwipeBackBlocker: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            setContentSwipe(enabled: false)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            setContentSwipe(enabled: true)
        }

        private func setContentSwipe(enabled: Bool) {
            if #available(iOS 26.0, *) {
                navigationController?.interactiveContentPopGestureRecognizer?.isEnabled = enabled
            }
        }
    }
}
#else
/// The Mac has no back swipe on the content.
private struct ContentSwipeBackBlocker: View {
    var body: some View { EmptyView() }
}
#endif

/// What a drag uncovers behind the card, as Mail's swipe actions: green with a check where a
/// card heading for Knew leaves, orange with a loop for Forgot. The sign grows once letting go
/// would grade.
private struct GradeReveal: View {
    let offset: CGFloat
    let armed: Bool

    var body: some View {
        let answer: Answer = offset > 0 ? .knew : .forgot
        let edge: Alignment = offset > 0 ? .leading : .trailing
        let shown = abs(offset)
        GeometryReader { proxy in
            // Reaching under the card, so its round corner meets the colour.
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(answer.tint)
                .frame(width: min(shown + 28, proxy.size.width))
                .overlay(alignment: edge) {
                    Image(systemName: answer.symbol)
                        .font(.title.weight(.semibold))
                        .foregroundStyle(.white)
                        .scaleEffect(armed ? 1.15 : 0.85)
                        .opacity(min(shown / 56, 1))
                        .frame(width: min(shown, proxy.size.width))
                        .animation(.spring(duration: 0.3, bounce: 0.45), value: armed)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge)
        }
    }
}

/// A line of hints under the card, as keycaps on a Mac: Forgot at the left and Knew at the right,
/// where the arrow keys and the swipes point, uncovering in between. Grading works before
/// uncovering too.
private struct KeyHints: View {
    let revealed: Bool
    let reveal: () -> Void
    let grade: (Answer) -> Void

    var body: some View {
        HStack(spacing: 6) {
            hint("forgot", key: "←", leading: true) { grade(.forgot) }
                .help("Forgot (Left Arrow)")
            dot
            hint(revealed ? "hide" : "show", key: Self.space, leading: true, action: reveal)
                .help(revealed ? "Cover the answer (Space)" : "Show the answer (Space)")
            dot
            hint("knew", key: "→", leading: false) { grade(.knew) }
                .help("Knew (Right Arrow)")
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .buttonStyle(.plain)
        .padding(.bottom, 14)
    }

    #if os(macOS)
    private static let space: String? = "space"
    #else
    /// No space bar on a phone: a tap on the card shows it.
    private static let space: String? = nil
    #endif

    private var dot: some View {
        Text("·").foregroundStyle(.tertiary)
    }

    private func hint(_ title: String, key: String?, leading: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if leading, let key { keycap(key) }
                Text(title)
                if !leading, let key { keycap(key) }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(.rect)
        }
    }

    /// A key on a Mac; on a phone the arrow only, for the way to swipe.
    @ViewBuilder
    private func keycap(_ key: String) -> some View {
        #if os(macOS)
        Text(key)
            .font(.caption.weight(.medium))
            .fixedSize()
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 20)
            .background(.background, in: .rect(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.quaternary))
            .shadow(color: .black.opacity(0.08), radius: 0, y: 1)
        #else
        Text(key)
        #endif
    }
}

//
//  AuraKeyboardController.swift
//  AuraKeyboard (extension target: com.jasperdeen.aura.keyboard)
//
//  The `UIInputViewController`: lifecycle, mode detection, and wiring. It owns
//  no drawing and no layout arithmetic — those live in KeyboardView /
//  KeyboardLayout — and no text beyond what the ring buffer holds.
//
//  References:
//    planning/00-v1-scope.md §A.0–A.2, §C   (two modes, nudge, anti-goals)
//    planning/02-architecture.md §2.1, §2.5 (keyboard surface, IPC)
//    pre-flight/03-privacy-posture.md       (no raw-text persistence)
//
//  ------------------------------------------------------------------------
//  TWO MODES
//  ------------------------------------------------------------------------
//  Full Access OFF — a complete keyboard: every key, autocorrect from the
//    bundled lexicon, globe key, light/dark, VoiceOver. The ring buffer is
//    never even filled: `syncFromDocument` skips it entirely, so with Full
//    Access off this process holds *no* typed text at any moment.
//  Full Access ON  — the above, plus content scoring, the reflect card, and
//    derived-signal emission to the App Group.
//
//  Nothing about typing depends on Full Access, and the reflect card never
//  covers a key. (§A.0: "never hard-block typing".)
//
//  ------------------------------------------------------------------------
//  WHAT CROSSES THE APP GROUP BOUNDARY, AND IN WHICH DIRECTION
//  ------------------------------------------------------------------------
//  host → keyboard  `KeyboardConfig`     thresholds, sample interval, the user's own
//                                        nudge prompt, the user's keyword cues.
//                                        Read in `configureForCapabilities`, once per
//                                        appearance. Absent ⇒ a working default.
//  keyboard → host  `KeyboardHeartbeat`  timestamp + hasFullAccess + build tag. Written
//                                        on every appearance; it is the only way the
//                                        host can confirm the Full Access step.
//  keyboard → host  `AuraSignal`         one calibrated score per sample. Text-free by
//                                        construction; see Shared/AuraSignalKit/.
//
//  Nothing observed by this process travels outward except that score and that length.
//  Keyword-cue *matching* happens here and the result — one Bool — never leaves: it
//  modulates the local nudge threshold and has no field on the wire. That asymmetry is
//  deliberate; §A-1's promise is unimplementable host-side because the host never sees
//  typed text.
//

import UIKit
import OSLog
import AuraSignalKit

final class AuraKeyboardController: UIInputViewController {

    // MARK: - Tuning
    //
    // Three of the four numbers that used to live here are now *inputs*, not constants:
    // the sample interval, the minimum message length, and the threshold all come from
    // the `KeyboardConfig` the host app writes into the shared container. That is what
    // §A-1 means by "the user defines what 'escalating' means for *them* — custom
    // trigger rules, not just a sensitivity slider". The floors and the modulator
    // deltas live in `NudgePolicy` (KeyboardConfig.swift), which is a pure value type
    // so every branch of the decision is testable without a simulator.

    /// Consecutive elevated samples required before the card appears. Two
    /// samples ≈ 6 s of sustained elevation — precision over recall (§A ship
    /// gate).
    private static let sustainedSamplesRequired = 2
    /// Minimum gap between two cards, regardless of message boundaries.
    private static let nudgeCooldown: TimeInterval = 120

    // MARK: - Logging

    /// `Logger` interpolation of a non-literal is `private` by default, so a
    /// stray `\(text)` would be redacted in the log rather than leaked. That is
    /// a backstop, not a licence: nothing here logs text.
    private let log = Logger(subsystem: "com.jasperdeen.aura.keyboard", category: "controller")

    // MARK: - Model

    private let buffer = TextRingBuffer()
    private var classifier: EscalationDetecting = StubClassifier()
    private var signalSink: SignalSink = NullSignalSink()
    private var suggestionEngine: LexiconSuggestionEngine?
    private var feedback: KeyFeedback?

    private var capabilities = KeyboardCapabilities(hasFullAccess: false)

    /// What the host app asked for, and whether it actually said anything.
    /// Re-read on every appearance — the user can edit their rules in the host app
    /// while this extension is not running, and a keyboard that caches config for the
    /// life of the process would apply yesterday's rules until it was killed.
    private var loadedConfig = LoadedKeyboardConfig.fallback
    /// The user's own words, compiled once per appearance from `loadedConfig`.
    private var keywordCues = KeywordCueSet([])

    // ---------------------------------------------------------------------
    // SuppressionGates integration (SuppressionGates.swift, owned separately)
    // ---------------------------------------------------------------------
    // The four hard gates run ABOVE the classifier, before any scoring, in
    // `sampleOnce()`. Their contract is `.suppress` == no score, no signal, no nudge,
    // no card — so the call site is a `guard`, not a score adjustment.
    //
    // Two pieces of state they need are owned here because only the controller sees
    // the events that maintain them:
    //   • `authorship` counts characters inserted through Aura's OWN key handlers.
    //     It is deliberately NOT updated from `textDidChange`, which also fires for
    //     paste, dictation and autofill — the traffic S3 exists to exclude.
    //   • `fieldTraits` is snapshotted from the host proxy in `readHostFieldTraits()`.
    private let suppressionGates = SuppressionGates()
    private var authorship = AuthorshipLedger()
    private var fieldTraits = FieldTraits()

    /// The host document this controller currently believes it is editing.
    ///
    /// ⚠️ THE REASON THIS EXISTS. A keyboard extension gets **no** "a new field
    /// gained focus" callback. `viewWillAppear` runs when the keyboard is
    /// *shown*; tapping a second text field while it stays on screen — the
    /// ordinary case in a login form, a browser, a chat app with a search box —
    /// produces nothing but `textDidChange` / `selectionDidChange`. So every
    /// per-field piece of state used to be refreshed exactly once per
    /// appearance and then held, for as long as the keyboard stayed up:
    ///
    ///   • `fieldTraits` — S4's whole input. The previous field's verdict was
    ///     reused, so moving from a message box into a password field left Aura
    ///     scoring the password with the message box's permission.
    ///   • `authorship` — §0.1 measures "since the field gained focus"; the
    ///     previous field's typed credit was carried into the next one, which is
    ///     the direction that lets pasted text through S3.
    ///   • `nudge.shownForCurrentMessage` — set when a card appears and cleared
    ///     only when the *document* empties. Show one card, tap into another
    ///     field, and Aura was silent in that field for the rest of the session.
    ///     That is the iOS twin of the Android bug where a rule could fire at
    ///     most once per field, ever.
    ///
    /// `UITextDocumentProxy.documentIdentifier` (iOS 11) is the only identity
    /// signal available. It is used to *trigger* a reset, never to skip one —
    /// the Android side of this product removed an equivalent `EditorKey`
    /// precisely because an identity that fails to change silently suppresses
    /// the reset. `syncFieldIdentity()` therefore also re-snapshots the traits
    /// unconditionally and treats a trait change as a field change, so a proxy
    /// that reuses an identifier still cannot leave S4 reasoning about the
    /// wrong field.
    private var documentIdentifier: UUID?

    /// Whether the host reports a non-empty selection, per the last document
    /// sync. A Bool, derived from `selectedText?.isEmpty` in one expression —
    /// the selected text itself is never bound to a property, and never reaches
    /// the ring buffer or the ledger.
    private var hasNonEmptySelection = false

    private var modeMachine = KeyboardModeMachine()
    private var layoutContext = KeyboardLayoutProvider.Context()
    private var theme = KeyboardTheme.light

    /// Cached once per appearance. Re-reading `keyboardAppearance` on every
    /// layout pass would multiply exposure to the crash described in
    /// KeyboardTheme.swift.
    private var hostKeyboardAppearance: UIKeyboardAppearance = .default

    /// Last layout actually pushed to the view, so a keystroke that changes
    /// nothing does not rebuild ~36 key specs.
    private var lastAppliedMode: KeyboardMode?
    private var lastAppliedContext: KeyboardLayoutProvider.Context?

    private var sampleTimer: Timer?
    private var nudge = NudgeState()
    private var lastSpaceInsertedAt: Date?
    private var nextKeyboardControlIsWired = false

    /// Set the instant `insertSpace()` silently applies an autocorrection, so
    /// a backspace in the very next key event can undo the whole correction
    /// instead of just deleting the space. Consumed unconditionally by every
    /// `didActivate` call regardless of which key it was — after that it
    /// describes a correction that is no longer "the thing that just
    /// happened", so it must not survive to misfire on a later, unrelated
    /// backspace. In-memory only, cleared on dismissal — same rule as
    /// `Autocorrect.swift`'s `sessionWords`: this is user text.
    ///
    /// Deliberately NOT cleared from `selectionDidChange`: `insertText`'s own
    /// selection-change side effects are not something this file can verify
    /// the ordering of without a device, and clearing it there risks wiping
    /// the flag before the user ever gets to use it. The residual gap this
    /// leaves — an external cursor move between the correction and the
    /// backspace still reverts the word — is a rare sequence with a
    /// recoverable failure mode (an extra backspace fixes it), which is a
    /// better trade than guessing at unverified callback ordering.
    private var pendingRevertibleCorrection: (literal: String, corrected: String)?

    // MARK: - Views

    private var keyboardView: KeyboardView!
    private var suggestionBar: SuggestionBarView!
    private var reflectCard: ReflectCardView?
    private var heightConstraint: NSLayoutConstraint?
    /// TEMP DIAGNOSTIC (KNOWN-12 follow-up). Every lifecycle hook and layout
    /// pass in this file has now logged "our own math never changes" across
    /// four separate on-device tests, yet the founder still sees the height
    /// grow -- meaning whatever's growing it may not run through any of this
    /// class's own callbacks at all. `frameMonitorTimer` polls the live
    /// rendered frame independently of Auto Layout callbacks, to see whether
    /// (and exactly when) it diverges from what we last asked for, closing
    /// that blind spot instead of continuing to only look where we already
    /// know the answer is "nothing changed."
    private var frameMonitorTimer: Timer?
    private var lastRequestedHeight: CGFloat = 0

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()

        // REVERTED 2026-08-06: `view.translatesAutoresizingMaskIntoConstraints
        // = false` was tried here as a fix for KNOWN-12 (the growing bottom
        // gap). On-device it did not fix the gap, and it also left the root
        // view with no width/position constraints (only the explicit height
        // one below), which correlates with a new regression -- keys stopped
        // registering touches at all. Reverted. Diagnostic logging (below and
        // in `updateHeightConstraint`) proved separately that our own
        // `heightConstraint` never actually changes its `constant` across
        // repeated appearances, which rules out this file's layout math as
        // the source of the growth -- see KNOWN-12 for the live-device log
        // that showed this, and the follow-up fix that targets the system's
        // own `UIView-Encapsulated-Layout-Height` constraint instead.

        // TEMP DIAGNOSTIC (KNOWN-12 follow-up) — static marker, no interpolated
        // value (PG008). `viewDidLoad` fires exactly once per controller
        // *instance*, so a second occurrence in the same session's log is
        // itself proof a new instance was created rather than the existing
        // one being reused across a dismiss/reopen or keyboard-switch cycle.
        log.debug("[height] lifecycle: viewDidLoad")

        view.backgroundColor = theme.keyboardBackground

        let idiom = DeviceIdiom(traitCollection.userInterfaceIdiom)
        let layout = KeyboardLayoutProvider.layout(for: modeMachine.mode, context: layoutContext)

        keyboardView = KeyboardView(layout: layout, theme: theme, idiom: idiom)
        keyboardView.delegate = self
        view.addSubview(keyboardView)
        // The delegate is set after init, so the globe control created during
        // init has not been reported yet. Ask for it explicitly.
        keyboardView.reportNextKeyboardControl()

        suggestionBar = SuggestionBarView(theme: theme)
        suggestionBar.delegate = self
        view.addSubview(suggestionBar)

        loadSuggestionEngine()
        loadClassifier()

        // The height constraint itself is installed in `viewWillAppear` via
        // `installHeightConstraint()`, not here — see that method's doc
        // comment for why.
    }

    /// Apple Developer Forums thread 738465 ("Custom Keyboard Extension Keeps
    /// Increasing In Height") documents exactly this project's KNOWN-12 bug,
    /// with a fix this project tried first: remove any existing height
    /// constraint and install a completely fresh one on every appearance.
    /// That, plus `.required` priority, still didn't fix it on-device — and
    /// on-device logging (superview / layer.transform / presentation layer,
    /// all checked, all clean) ruled out a transform or an in-flight
    /// animation as the visible cause too. Every attempt so far has shared
    /// one thing: touching or recreating this constraint on *every single
    /// appearance*. Custom keyboards render through a system-owned remote
    /// view, not a normal in-process one — the actual on-screen size is
    /// negotiated with a process this extension doesn't own and can't
    /// inspect, and repeatedly re-triggering that negotiation is itself a
    /// plausible source of instability distinct from getting the negotiated
    /// value wrong. This version creates the constraint exactly once, the
    /// first time `heightConstraint` is nil, and every later call just
    /// reactivates the *same* object -- no removal, no new instance, no
    /// unnecessary renegotiation. `updateHeightConstraint()` still updates
    /// its `constant` when content genuinely changes (rotation, mode
    /// switch), independent of this.
    /// TEMP DIAGNOSTIC (KNOWN-12 follow-up). Non-nil pins every requested
    /// height to this exact literal constant, decoupled from device width,
    /// idiom, or layout mode -- process restarts included. If the system's
    /// remote-view height negotiation is retaining some kind of "never
    /// shrink" floor across this extension's frequent process restarts (the
    /// leading theory: every attempt tonight has re-derived the same target
    /// from scratch each time, and it still grows), asking for the identical
    /// literal number every single time, with zero computation involved,
    /// removes every other variable at once. Growth despite this would be
    /// close to conclusive proof the mechanism is entirely outside this
    /// process. `nil` restores the normal computed-from-content path.
    private static let diagnosticFixedHeight: CGFloat? = 400

    /// TEMP DIAGNOSTIC (KNOWN-12 follow-up). `false` skips installing *any*
    /// explicit height constraint on `view` at all -- not a different value,
    /// not a different priority, none. Founder comparison test: Gboard,
    /// installed on the same device, does not exhibit this bug (only a tiny,
    /// well-known cosmetic sliver during the show transition) -- ruling out
    /// "iOS itself is broken for every third-party keyboard" and pointing
    /// back at something specific to this extension's approach. Every
    /// attempt tonight, including the fixed-height one that ruled out the
    /// *value* mattering, has still installed some explicit
    /// `NSLayoutConstraint` on `view.heightAnchor`, including at `.required`
    /// priority. If the system's negotiation treats a required competing
    /// constraint's mere presence -- reinstalled every appearance -- as the
    /// app repeatedly insisting on more room, rather than reading it once,
    /// that could produce exactly this "grows and never settles" pattern
    /// independent of what value the constraint holds. `keyboardView`'s own
    /// `intrinsicContentSize` override is untouched either way.
    private static let installCustomHeightConstraint = false

    private func installHeightConstraint() {
        guard Self.installCustomHeightConstraint else {
            // frameMonitor still needs a sensible baseline to compare
            // against, even with no constraint of ours in play.
            let width = view.bounds.width > 0 ? view.bounds.width : UIScreen.main.bounds.width
            lastRequestedHeight = Self.diagnosticFixedHeight
                ?? (topBandHeight(forWidth: width) + keyboardView.preferredHeight(forWidth: width))
            log.debug("[height] installHeightConstraint: skipped (diagnostic)")
            return
        }
        guard heightConstraint == nil else {
            heightConstraint?.isActive = true
            log.debug("[height] installHeightConstraint: reused")
            return
        }
        for constraint in view.constraints where constraint.firstAttribute == .height {
            view.removeConstraint(constraint)
        }
        let width = view.bounds.width > 0 ? view.bounds.width : UIScreen.main.bounds.width
        let target = Self.diagnosticFixedHeight
            ?? (topBandHeight(forWidth: width) + keyboardView.preferredHeight(forWidth: width))
        let constraint = view.heightAnchor.constraint(equalToConstant: target)
        constraint.priority = .required
        constraint.identifier = "aura.heightConstraint"
        constraint.isActive = true
        heightConstraint = constraint
        lastRequestedHeight = target
        log.debug("[height] installHeightConstraint: installed")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        log.debug("[height] lifecycle: viewWillAppear")

        // Snapshot capabilities once per appearance. The user cannot toggle
        // Full Access without leaving for Settings, which tears this down.
        capabilities = FullAccessGate.capabilities(for: self)
        configureForCapabilities()

        // Unconditional, every appearance — §0.1 S3 measures authorship "since
        // the field gained focus", and nothing typed into the previous field
        // may survive into this one.
        resetForNewField()
        documentIdentifier = textDocumentProxy.documentIdentifier

        readHostFieldTraits()
        refreshTheme()
        resetModeFromDocument()
        rebuildLayout()

        installHeightConstraint()
        updateHeightConstraint()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        log.debug("[height] lifecycle: viewDidAppear")

        // `needsInputModeSwitchKey` logs a warning and returns an inaccurate
        // result when read before the extension has connected to the host app
        // ("was called before a connection was established to the host
        // application"). viewDidAppear is the earliest point that is reliably
        // after that connection.
        let needsGlobe = needsInputModeSwitchKey
        if needsGlobe != layoutContext.needsInputModeSwitchKey {
            layoutContext.needsInputModeSwitchKey = needsGlobe
            rebuildLayout()
        }

        requestLexiconFromSystem()
        feedback?.prepare()
        startSampling()
        startFrameMonitor()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        log.debug("[height] lifecycle: viewWillDisappear")
        teardownForDismissal()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        log.debug("[height] lifecycle: viewDidDisappear")
        // Belt and braces: viewWillDisappear is not guaranteed to run if the
        // host tears the extension down abruptly, and the buffer must be gone.
        teardownForDismissal()
    }

    deinit {
        sampleTimer?.invalidate()
        sampleTimer = nil
        frameMonitorTimer?.invalidate()
        frameMonitorTimer = nil
        buffer.clear()
    }

    /// TEMP DIAGNOSTIC (KNOWN-12 follow-up). Polls `view.bounds.height`
    /// against `lastRequestedHeight` on a plain timer, independent of any
    /// Auto Layout callback -- every callback in this file has logged "our
    /// own math never changes" across four separate on-device tests, so
    /// whatever grows the keyboard may not run through any of them. If this
    /// fires "diverged" it proves the growth happens outside anything this
    /// class's own layout code touches; if it never fires, the growth is
    /// provably tied to a callback we're already logging, and the divergence
    /// must be in front-end rendering (e.g. a CALayer-level transform) rather
    /// than the view's actual `bounds`.
    private func startFrameMonitor() {
        frameMonitorTimer?.invalidate()
        frameMonitorTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self else { return }
            let diff = self.view.bounds.height - self.lastRequestedHeight
            // TEMP DIAGNOSTIC (KNOWN-12 follow-up) — magnitude buckets, not
            // the value itself (PG008 still applies): a plain yes/no
            // divergence flag can't distinguish "jumped once, holding at a
            // wrong-but-stable height" from "still climbing tick over tick".
            // Which bucket fires *changing* across consecutive ticks answers
            // that without ever naming a number.
            switch diff {
            case ..<(-150): self.log.debug("[height] frameMonitor: far shorter than requested")
            case ..<(-1): self.log.debug("[height] frameMonitor: shorter than requested")
            case (-1)...1: self.log.debug("[height] frameMonitor: matches")
            case 1...50: self.log.debug("[height] frameMonitor: diverged, small")
            case 50...150: self.log.debug("[height] frameMonitor: diverged, medium")
            case 150...400: self.log.debug("[height] frameMonitor: diverged, large")
            default: self.log.debug("[height] frameMonitor: diverged, extreme")
            }

            // TEMP DIAGNOSTIC (KNOWN-12 follow-up) — this whole file has only
            // ever measured the *model* layer's `bounds`, both here and in
            // every earlier attempt tonight. That is immune to a live
            // `CALayer` transform or an in-flight `CAAnimation` -- if the
            // visual growth the founder sees is either of those, `bounds`
            // would read as constant the entire time and nothing above would
            // ever have caught it, regardless of what the constraint said.
            // Three more checks, closing that gap: is our own view's height
            // still matched by its *superview* (the host's own container --
            // if that's what's actually growing, no amount of editing this
            // class's constraints can ever fix it, because the growth isn't
            // happening in anything we own); is `layer.transform` still
            // identity; does the *presentation* layer (what's actually
            // rendered mid-animation) agree with the model layer we've been
            // reading this whole time.
            if let superview = self.view.superview {
                let superviewDiff = superview.bounds.height - self.view.bounds.height
                switch superviewDiff {
                case ..<(-1): self.log.debug("[height] superview: shorter than us")
                case (-1)...1: self.log.debug("[height] superview: matches us")
                default: self.log.debug("[height] superview: taller than us")
                }
            } else {
                self.log.debug("[height] superview: none")
            }

            if CATransform3DIsIdentity(self.view.layer.transform) {
                self.log.debug("[height] transform: identity")
            } else {
                self.log.debug("[height] transform: non-identity")
            }

            if let presentation = self.view.layer.presentation() {
                let presentationDiff = presentation.bounds.height - self.view.layer.bounds.height
                switch presentationDiff {
                case ..<(-1): self.log.debug("[height] presentation: shorter than model")
                case (-1)...1: self.log.debug("[height] presentation: matches model")
                default: self.log.debug("[height] presentation: taller than model")
                }
            } else {
                self.log.debug("[height] presentation: none")
            }
        }
    }

    private func stopFrameMonitor() {
        frameMonitorTimer?.invalidate()
        frameMonitorTimer = nil
    }

    /// Everything that must be true the instant the keyboard leaves the screen.
    private func teardownForDismissal() {
        sampleTimer?.invalidate()
        sampleTimer = nil
        stopFrameMonitor()

        // Synchronous, by design — see TextRingBuffer.clear().
        buffer.clear()
        suggestionEngine?.clearSessionState()
        signalSink.flush()
        feedback?.teardown()

        hideReflectCard(animated: false)
        nudge.reset()
        suggestionBar?.clearSuggestions()
        pendingRevertibleCorrection = nil
    }

    /// Everything that is per-*field* rather than per-appearance.
    ///
    /// Deliberately unconditional at every call site. The Android service used
    /// to make its equivalent conditional on a computed field identity and
    /// discovered that the identity is not per-focus — the reset was skipped,
    /// and the previous field's text stayed live as both the classifier's input
    /// and the autocorrect baseline. Nothing here benefits from being skipped.
    ///
    /// `fieldTraits` is *not* cleared here: the caller re-reads it from the
    /// proxy immediately afterwards, and a window in which the traits are
    /// neither the old field's nor the new field's is a window in which S4 is
    /// deciding on nothing.
    private func resetForNewField() {
        buffer.clear()
        authorship.reset()
        nudge.reset()
        hasNonEmptySelection = false
        pendingRevertibleCorrection = nil
        suggestionEngine?.clearFieldSessionState()
        suggestionBar?.clearSuggestions()
        hideReflectCard(animated: false)
    }

    // MARK: - Configuration

    private func configureForCapabilities() {
        signalSink = capabilities.canWriteSharedContainer
            ? SignalEmitter(isEnabled: true)
            : NullSignalSink()
        feedback = KeyFeedback(capabilities: capabilities)
        suggestionBar?.showsFullAccessUpsell = capabilities.showsFullAccessUpsell

        // Host → keyboard. Falls back to a working default when the host has never
        // written one (fresh install, or the user has no rules yet).
        loadedConfig = KeyboardConfigStore.load(capabilities: capabilities)
        keywordCues = KeywordCueSet(loadedConfig.config.keywordCues)

        // Keyboard → host. The host cannot otherwise distinguish "installed but never
        // run", "run without Full Access" and "not installed at all", which is why
        // onboarding currently has to say "we can't tell" about the Full Access step.
        // A no-op without Full Access, by construction: the shared container is closed.
        SignalEmitter.writeHeartbeat(hasFullAccess: capabilities.hasFullAccess)

        // Constant. `hasFullAccess` used to be interpolated here at `.public`; the
        // heartbeat above is now the designed channel for that fact, and it reaches the
        // one process that has a use for it instead of the device-wide system log.
        log.info("keyboard appeared")
    }

    private func loadClassifier() {
        // The single call site for the classifier dependency
        // (AuraClassifier.swift is owned by the model workstream).
        //
        // `AuraClassifier.load` always returns a working detector and, on
        // failure, the reason — unlike the failable initialiser, which swallows
        // it. KNOWN-1 hid behind that silence for weeks. Typing does not depend
        // on either detector, so a failure here is loggable, not fatal.
        let loaded = AuraClassifier.load(bundle: Bundle(for: AuraKeyboardController.self))
        classifier = loaded.detector

        // `ruleID` / `isFallback` come from the detector itself rather than
        // being inferred with `classifier is StubClassifier`, so a third
        // detector cannot be silently mislabelled in the emitted signals.
        //
        // Both messages are constants. The identity of the loaded detector and the
        // reason for a fallback used to be interpolated at `.public`; they are still
        // available — `loaded.failureReason` is a structured `AuraModelLoadError` and
        // `loaded.ruleID` goes into every emitted signal's `source` field, so the host
        // app can already tell which detector produced any given score. Neither needs
        // to go to a device-wide log that survives the process.
        if loaded.failureReason != nil {
            log.error("classifier load failed; fallback detector active")
        } else {
            log.info("classifier loaded")
        }
    }

    /// The nudge decision, rebuilt from the current config and detector.
    ///
    /// `hostThreshold` is `nil` — not `0` — when the host has never written a config.
    /// Zero would mean "nudge on everything"; absent means "nobody has told us, use the
    /// model's own declared operating point". `NudgePolicy` distinguishes the two.
    private var nudgePolicy: NudgePolicy {
        NudgePolicy(
            classifierThreshold: classifier.nudgeThreshold,
            hostThreshold: loadedConfig.isFromHost ? loadedConfig.config.lowestThreshold : nil,
            appliesLengthModulation: !classifier.isFallback
        )
    }

    /// Shortest buffer worth scoring: the host's smallest enabled rule length, floored
    /// at the length below which the classifier is measuring noise.
    private var minimumSampleLength: Int {
        max(NudgePolicy.minimumScoreableLength, loadedConfig.config.minimumMessageLength)
    }

    /// `EscalationDetecting.ruleID` as the constrained wire type.
    ///
    /// The detectors declare a plain `String`; the wire will not carry one. Every
    /// shipped value (`nb-v0`, `stub-v0`) is inside `SignalSourceTag`'s charset, so
    /// `.unknown` here means a detector was added with a malformed id — which shows up
    /// as `unknown` in the host's insights rather than as a dropped signal.
    private var classifierSource: SignalSourceTag {
        (try? SignalSourceTag(validating: classifier.ruleID)) ?? .unknown
    }

    private func loadSuggestionEngine() {
        let bundle = Bundle(for: AuraKeyboardController.self)
        let lexicon = LexiconLoader.load(in: bundle)
        suggestionEngine = LexiconSuggestionEngine(lexicon: lexicon)
        if lexicon.isEmpty {
            log.notice("lexicon empty — suggestions degraded, typing unaffected")
        }
    }

    /// The OS's supplementary lexicon (text replacements + contact names).
    /// Available with Full Access OFF.
    private func requestLexiconFromSystem() {
        requestSupplementaryLexicon { [weak self] lexicon in
            self?.suggestionEngine?.absorb(lexicon)
        }
    }

    /// Read the host text field's traits and translate them into the layout
    /// context and the autocapitalisation style.
    private func readHostFieldTraits() {
        let proxy = textDocumentProxy
        let returnKey = ProxyTraits.returnKeyType(of: proxy)
        let presentation = KeyboardLayoutProvider.Context.returnKeyPresentation(for: returnKey)
        let keyboardType = ProxyTraits.keyboardType(of: proxy)
        hostKeyboardAppearance = ProxyTraits.keyboardAppearance(of: proxy)

        // S4's input, and the answer to "may Aura's autocorrect touch this
        // field at all". Snapshotted with the other traits so neither the gate
        // nor the assistance paths have to reach into the proxy themselves.
        fieldTraits = FieldTraits.snapshot(of: proxy)

        layoutContext.returnKeyTitle = presentation.title
        layoutContext.returnKeyIsAccent = presentation.isAccent
        layoutContext.showsDismissKey = traitCollection.userInterfaceIdiom == .pad
        layoutContext.isEmailField = (keyboardType == .emailAddress)
        layoutContext.isURLField = (keyboardType == .URL || keyboardType == .webSearch)

        modeMachine.autocapitalization =
            AutocapitalizationStyle(ProxyTraits.autocapitalizationType(of: proxy))
    }

    private func refreshTheme() {
        let style = KeyboardTheme.resolveStyle(
            userInterfaceStyle: traitCollection.userInterfaceStyle,
            keyboardAppearance: hostKeyboardAppearance
        )
        theme = KeyboardTheme.theme(for: style)
        view.backgroundColor = theme.keyboardBackground
        keyboardView?.setTheme(theme)
        suggestionBar?.applyTheme(theme)
        reflectCard?.applyTheme(theme)
    }

    // MARK: - Trait changes (light/dark, Dynamic Type, rotation)

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        handleTraitChange(from: previousTraitCollection)
    }

    private func handleTraitChange(from previous: UITraitCollection?) {
        if previous?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            refreshTheme()
        }
        if previous?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            keyboardView?.refreshFonts()
            suggestionBar?.refreshFonts()
            reflectCard?.refreshFonts()
            view.setNeedsLayout()
        }
    }

    // MARK: - Layout

    /// The safe area arrives *after* the first layout pass — it is documented to
    /// be zero until the view is in a window — so the height computed in
    /// `viewWillAppear` is computed against an inset of zero and has to be
    /// redone when the real value shows up. This is the iOS shape of the
    /// first-frame inset race that `AuraKeyboardView.onAttachedToWindow` fixes
    /// on Android with `ViewCompat.requestApplyInsets()`; there is no way to ask
    /// for the dispatch here, only to react to it.
    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        log.debug("[height] lifecycle: viewSafeAreaInsetsDidChange")
        updateHeightConstraint()
        view.setNeedsLayout()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        // Version-proof backstop: `traitCollectionDidChange` is deprecated and
        // Apple has said it will eventually stop being called. This runs on
        // every trait change regardless, and uses the cached host appearance so
        // it costs nothing.
        let expected = KeyboardTheme.resolveStyle(
            userInterfaceStyle: traitCollection.userInterfaceStyle,
            keyboardAppearance: hostKeyboardAppearance
        )
        if expected != theme.style { refreshTheme() }
        updateHeightConstraint()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard view.bounds.width > 0 else { return }

        let width = view.bounds.width
        // The nudge is the whole product; it does not get to be the thing that
        // renders under the sensor housing. In landscape on a notched iPhone the
        // input view spans the full screen width and one side is obstructed, so
        // the card and the suggestion bar are held inside the safe area. Applied
        // symmetrically for the same reason the key grid is — see
        // `LayoutEdgeInsets.horizontal`.
        let sideInset = max(view.safeAreaInsets.left, view.safeAreaInsets.right)
        var top: CGFloat = 0

        if let card = reflectCard, card.superview != nil {
            suggestionBar.isHidden = true
            let inset: CGFloat = 8
            let cardWidth = max(0, width - 2 * (inset + sideInset))
            let cardHeight = card.preferredHeight(forWidth: cardWidth)
            card.frame = CGRect(x: inset + sideInset, y: inset,
                                width: cardWidth, height: cardHeight)
            top = card.frame.maxY + inset
        } else {
            suggestionBar.isHidden = false
            let barHeight = suggestionBar.preferredHeight()
            suggestionBar.frame = CGRect(x: sideInset, y: 0,
                                         width: max(0, width - 2 * sideInset),
                                         height: barHeight)
            top = barHeight
        }

        keyboardView.frame = CGRect(x: 0, y: top, width: width,
                                    height: max(0, view.bounds.height - top))
        log.debug("[height] viewDidLayoutSubviews")
    }

    private func topBandHeight(forWidth width: CGFloat) -> CGFloat {
        if let card = reflectCard, card.superview != nil {
            // Same width the card is actually given in `viewDidLayoutSubviews`,
            // safe-area inset included: a narrower card wraps to more lines, and
            // a height computed from the wrong width clips the last one.
            let sideInset = max(view.safeAreaInsets.left, view.safeAreaInsets.right)
            return card.preferredHeight(forWidth: max(0, width - 16 - 2 * sideInset)) + 16
        }
        return suggestionBar.preferredHeight()
    }

    private func updateHeightConstraint() {
        // No fallback width here: a guessed width feeds directly into the
        // computed height (KeyboardMetrics scales row height by width), so a
        // wrong guess produces a visibly wrong height rather than a merely
        // stale one. Skipping until bounds is real matches the same guard in
        // viewDidLayoutSubviews below.
        guard let constraint = heightConstraint, keyboardView != nil, view.bounds.width > 0 else { return }
        let width = view.bounds.width
        let target = Self.diagnosticFixedHeight
            ?? (topBandHeight(forWidth: width) + keyboardView.preferredHeight(forWidth: width))
        // TEMP DIAGNOSTIC (KNOWN-12 follow-up) — remove once the growth bug is
        // pinned down on-device. No interpolation (PG008: the keyboard log may
        // not carry runtime values, geometry included) — these are static
        // markers only, so the *sequence and rate* of log lines is the signal,
        // not their content. A tight, unbroken run of "changed" lines with no
        // lifecycle marker between them is itself proof of a self-sustaining
        // layout loop, without ever naming a number.
        lastRequestedHeight = target
        if abs(constraint.constant - target) > 0.5 {
            constraint.constant = target
            log.debug("[height] updateHeightConstraint: changed")
        } else {
            log.debug("[height] updateHeightConstraint: unchanged")
        }
        // REMOVED 2026-08-07 (KNOWN-12): this used to also reach into `view`'s
        // constraint list and either overwrite or deactivate UIKit's own
        // `"UIView-Encapsulated-Layout-Height"` constraint. Live logging
        // showed that constraint being found and re-neutralized five-plus
        // times within 150ms of a single appearance -- proof iOS itself keeps
        // recreating/reactivating it, almost certainly as part of its own
        // legitimate height-lock during the show/hide transition animation.
        // Fighting a mechanism that keeps rebuilding itself can't win, and
        // may have been actively destabilizing that transition rather than
        // fixing anything -- removed. See `installHeightConstraint()` above
        // for the new approach: stop trying to suppress the system's
        // constraint and instead make ours unconditionally win.
    }

    /// No-op when neither the mode nor the field context changed — which is the
    /// common case on a plain keystroke.
    private func rebuildLayout(force: Bool = false) {
        guard keyboardView != nil else { return }
        guard force
            || lastAppliedMode != modeMachine.mode
            || lastAppliedContext != layoutContext
        else { return }
        lastAppliedMode = modeMachine.mode
        lastAppliedContext = layoutContext
        keyboardView.setLayout(KeyboardLayoutProvider.layout(for: modeMachine.mode,
                                                             context: layoutContext))
    }

    // MARK: - Document sync

    /// Re-derive everything from the document.
    ///
    /// KNOWN-3 fix. The previous implementation appended the last character of
    /// `documentContextBeforeInput` on every change, which silently diverged on
    /// paste, autocorrect replacement, cursor movement, selection and deletion,
    /// and carried the previous message into the next one. Re-deriving is
    /// correct for every one of those cases with no diffing at all, because
    /// `documentContextBeforeInput` is the OS's own bounded window onto the
    /// document. See TextRingBuffer.swift for the full argument.
    private func syncFromDocument() {
        // `textDidChange` is a UITextInputDelegate callback and is not
        // guaranteed to arrive after the view hierarchy exists.
        guard isViewLoaded else { return }

        // Before anything reads or refills the buffer: this may be a different
        // field than the one the last sync saw.
        syncFieldIdentity()

        // One Bool, never the text. See `hasNonEmptySelection`.
        hasNonEmptySelection = !(textDocumentProxy.selectedText?.isEmpty ?? true)

        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let after = textDocumentProxy.documentContextAfterInput ?? ""

        if capabilities.performsContentAnalysis {
            if before.isEmpty && after.isEmpty {
                // Message sent / field cleared: drop the text and re-arm the card.
                buffer.clear()
                nudge.reset()
                // A cleared document is a new composition, so authorship starts over.
                // Without this, characters typed into the previous message would be
                // credited against the next one — which is the direction that lets
                // pasted text through S3.
                authorship.reset()
            } else {
                buffer.replace(with: before + after)
            }
        }

        modeMachine.handle(.contextChanged(precedingText: before))
        rebuildLayout()
        updateSuggestions(precedingText: before)
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        syncFromDocument()
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        // The old implementation had no hook here at all, so moving the cursor
        // left the buffer describing a document that no longer existed.
        syncFromDocument()
    }

    /// Detect that focus moved to a different host field and treat it as one.
    ///
    /// Runs on every document sync, which is the only cadence available — see
    /// the note on `documentIdentifier`. Two independent triggers, because
    /// neither alone is trustworthy:
    ///
    ///   1. `documentIdentifier` changed. The documented signal, and the only
    ///      one that fires when the two fields happen to have identical traits.
    ///   2. The freshly-read `FieldTraits` differ from the held ones. The
    ///      backstop for a host whose proxy reuses an identifier — S4's input is
    ///      re-read on every sync regardless, so a stale verdict cannot survive
    ///      even one sample.
    ///
    /// The re-read is four `responds(to:)`-guarded proxy accesses, on a path
    /// that already performs three (`documentContextBeforeInput`,
    /// `documentContextAfterInput`, `selectedText`). Cheap relative to the
    /// `insertText` round trip that preceded it, and unconditional so that no
    /// future edit can reintroduce a "we already know this field" shortcut.
    private func syncFieldIdentity() {
        let identifier = textDocumentProxy.documentIdentifier
        let previousTraits = fieldTraits
        fieldTraits = FieldTraits.snapshot(of: textDocumentProxy)

        guard identifier != documentIdentifier || fieldTraits != previousTraits else { return }
        documentIdentifier = identifier

        resetForNewField()
        // Re-derives `fieldTraits` again along with the layout context, the
        // return-key title and the autocapitalisation style, all of which
        // described the previous field until this line.
        readHostFieldTraits()
        refreshTheme()
        modeMachine.handle(.keyboardWillAppear(
            precedingText: textDocumentProxy.documentContextBeforeInput ?? ""))
        rebuildLayout()
    }

    private func resetModeFromDocument() {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        modeMachine.handle(.keyboardWillAppear(precedingText: before))
    }

    // MARK: - Suggestions

    private func updateSuggestions(precedingText: String) {
        // The field gate comes first. A password field used to get a suggestion
        // bar showing the literal partial password on screen, and a URL field
        // got offered lexicon completions of a half-typed address.
        guard fieldTraits.permitsTextAssistance, let engine = suggestionEngine else {
            suggestionBar.clearSuggestions()
            return
        }
        let word = TextEditing.currentWord(before: precedingText)
        guard !word.isEmpty else {
            suggestionBar.clearSuggestions()
            return
        }
        suggestionBar.setSuggestions(engine.suggestions(forPartialWord: word,
                                                        precedingText: precedingText,
                                                        limit: SuggestionBarView.slotCount))
    }

    /// Replace the word before the cursor. Returns false when there was nothing
    /// to replace.
    @discardableResult
    private func replaceCurrentWord(with replacement: String) -> Bool {
        // A replacement is a run of `deleteBackward()` calls, and the proxy has
        // no way to say "delete the character before the cursor, but not the
        // selection". With a selection active the first of those calls destroys
        // the user's selected text instead of the word being corrected — so an
        // automatic edit must not run at all. The user's own backspace still
        // does exactly what they pressed; see the `.backspace` handler.
        guard !hasNonEmptySelection else { return false }

        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let plan = TextEditing.replacementPlan(precedingText: before, replacement: replacement)
        guard plan.deleteCount > 0 else { return false }
        for _ in 0..<plan.deleteCount { textDocumentProxy.deleteBackward() }
        textDocumentProxy.insertText(plan.insert)
        // An autocorrection replaces the user's own characters with Aura's, so the net
        // authorship is unchanged in intent but the counts must still track the edit.
        authorship.recordDeletion(characterCount: plan.deleteCount)
        authorship.recordInsertion(plan.insert)
        return true
    }

    /// Undo a just-applied autocorrection: delete the triggering space and
    /// the corrected word, then type the literal back. One user-visible
    /// backspace, not `corrected.count + 1` of them — this must feel like a
    /// single undo, not a delete-and-retype.
    private func revertCorrection(_ correction: (literal: String, corrected: String)) {
        modeMachine.handle(.backspaced)
        let plan = TextEditing.revertPlan(literal: correction.literal, corrected: correction.corrected)
        for _ in 0..<plan.deleteCount { textDocumentProxy.deleteBackward() }
        textDocumentProxy.insertText(plan.insert)
        authorship.recordDeletion(characterCount: plan.deleteCount)
        authorship.recordInsertion(plan.insert)
        // The user just told us this correction was wrong — same signal as
        // rejecting it from the suggestion bar.
        suggestionEngine?.rememberUserChoice(plan.insert)
        rebuildLayout()
    }

    // MARK: - Sampling

    private func startSampling() {
        stopSampling()
        guard capabilities.performsContentAnalysis else { return }
        // Block form + [weak self]: the run loop retains the timer, the timer
        // retains the block, the block holds self weakly. No cycle. The
        // `target:selector:` form would retain the controller and leak it on
        // every keyboard dismissal.
        let timer = Timer(timeInterval: loadedConfig.config.sampleInterval, repeats: true) { [weak self] _ in
            self?.sampleOnce()
        }
        RunLoop.main.add(timer, forMode: .common)
        sampleTimer = timer
    }

    private func stopSampling() {
        sampleTimer?.invalidate()
        sampleTimer = nil
    }

    private func sampleOnce() {
        // The host's master switch, then the OS's. Content analysis off means the
        // keyboard does not score at all — §A-0's offline mode, reached by choice
        // rather than by lack of Full Access.
        guard capabilities.performsContentAnalysis,
              loadedConfig.config.isContentAnalysisEnabled else { return }

        // One atomic read: text and length can never disagree. The old code
        // called snapshot() and length() separately.
        let sample = buffer.snapshot()
        guard sample.count >= minimumSampleLength else {
            nudge.consecutiveHighSamples = 0
            return
        }

        // ---------------------------------------------------------------
        // SuppressionGates — S1 crisis, S2 language, S3 authorship, S4 field.
        // Above the classifier, before any scoring. `.suppress` returns silence:
        // no score, no signal, no nudge. It is a `guard`, not a score adjustment,
        // because a lowered score still fires eventually and silence never does.
        // ---------------------------------------------------------------
        let decision = suppressionGates.evaluate(SuppressionGates.Input(
            text: sample.text,
            typedCharacterCount: authorship.typedCharacterCount,
            field: fieldTraits,
            inputModePrimaryLanguage: textInputMode?.primaryLanguage
        ))
        guard decision.allowsScoring else {
            // Not logged, not counted, not emitted. `SuppressionReason` must not reach
            // a log or a store — a histogram that separates out the crisis case is a
            // mental-health event log with extra steps (SuppressionGates.swift).
            nudge.consecutiveHighSamples = 0
            return
        }

        // The Platt-calibrated probability, used AS IS.
        //
        // This used to be `rawScore + lengthBonus`. Adding a constant to a calibrated
        // probability destroys the calibration: 0.78 + 0.05 is not "0.83 probability of
        // escalation", it is a number with no interpretation — and it was the number
        // emitted to the host and compared against the *user's* thresholds, so the
        // damage did not stay local. `planning/06-classifier-design.md` §6.3 asks for
        // the opposite operation anyway: "longer message → slightly lower **threshold**".
        // The modulators now move the comparison point; see `NudgePolicy`.
        let score = classifier.score(text: sample.text)

        // The user's own words. Matched here because it can only be matched here — the
        // host never sees typed text (§A-1). The result is one Bool; which cue matched
        // is discarded inside `KeywordCueSet` and has no field on the wire.
        let matchedCue = keywordCues.matches(sample.text)

        emitSignal(score: score, messageLength: sample.count)

        if nudgePolicy.isElevated(score: score,
                                  messageLength: sample.count,
                                  matchedKeywordCue: matchedCue) {
            nudge.consecutiveHighSamples += 1
        } else {
            nudge.consecutiveHighSamples = 0
        }

        guard nudge.consecutiveHighSamples >= Self.sustainedSamplesRequired,
              !nudge.shownForCurrentMessage,
              nudge.cooldownElapsed(now: Date(), cooldown: Self.nudgeCooldown)
        else { return }

        presentReflectCard()
    }

    /// The one thing that leaves this process — **and the point at which the precise
    /// numbers are destroyed.**
    ///
    /// `score` is the classifier's Platt-calibrated probability and `messageLength` is an
    /// exact character count. Both are used at full precision *above* this line: the
    /// in-keyboard nudge compares `score` against `NudgePolicy`'s modulated threshold, and
    /// that comparison stays in this process's memory. Neither value is passed to
    /// `AuraSignal` — they are quantised in the same expression that builds it, so no
    /// value carrying them exists for the host to read.
    /// (`docs/audits/privacy-security-audit.md` B1, B2.)
    ///
    /// `AuraSignal.create` rounds `Date()` down to a 15-minute bucket (B3), and there is
    /// no `appBundleID` argument any more — the field is gone (B3).
    private func emitSignal(score: Double, messageLength: Int) {
        signalSink.emit(AuraSignal.create(
            at: Date(),
            level: SignalLevel(quantising: score),
            lengthBucket: LengthBucket(containing: messageLength),
            source: classifierSource
        ))
    }

    // MARK: - Reflect card

    private func presentReflectCard() {
        guard reflectCard == nil else { return }

        // The user's own prompt, from the config the host app wrote — §A-2 promises
        // "a prompt the user wrote or customized", and until now the card showed
        // hard-coded copy instead.
        //
        // NOTE: this deliberately no longer reads `ReflectPromptStore`. That type reads
        // `aura.reflectPrompt` / `aura.reflectDurationSeconds` from the shared
        // defaults, and nothing in the host app has ever written either key — the host
        // publishes the prompt inside `KeyboardConfig`, in a file. So the store's
        // "user's prompt" path was dead code that always returned the bundled default,
        // which is precisely the bug. Duration has no home in `KeyboardConfig` yet, so
        // it stays at the bundled default; see the issues filed with this change.
        let prompt = loadedConfig.config.nudgePrompt.value
        let card = ReflectCardView(theme: theme)
        card.delegate = self
        view.addSubview(card)
        reflectCard = card

        nudge.shownForCurrentMessage = true
        nudge.lastShownAt = Date()
        nudge.consecutiveHighSamples = 0

        card.present(prompt: prompt, duration: ReflectCardView.defaultDuration)

        // The keys do not move, they are simply pushed down by the new band —
        // no key is ever covered, and typing continues throughout. (§A.0)
        view.setNeedsLayout()
        UIView.animate(withDuration: 0.22,
                       delay: 0,
                       options: [.curveEaseOut, .beginFromCurrentState],
                       animations: { [weak self] in
            self?.updateHeightConstraint()
            self?.view.layoutIfNeeded()
        })
    }

    private func hideReflectCard(animated: Bool) {
        guard let card = reflectCard else { return }
        card.stop()
        card.removeFromSuperview()
        reflectCard = nil
        view.setNeedsLayout()
        guard animated else {
            updateHeightConstraint()
            return
        }
        UIView.animate(withDuration: 0.2,
                       delay: 0,
                       options: [.curveEaseOut, .beginFromCurrentState],
                       animations: { [weak self] in
            self?.updateHeightConstraint()
            self?.view.layoutIfNeeded()
        })
    }

    // MARK: - Nudge state

    private struct NudgeState {
        var consecutiveHighSamples = 0
        var shownForCurrentMessage = false
        var lastShownAt: Date?

        func cooldownElapsed(now: Date, cooldown: TimeInterval) -> Bool {
            guard let last = lastShownAt else { return true }
            return now.timeIntervalSince(last) >= cooldown
        }

        mutating func reset() {
            consecutiveHighSamples = 0
            shownForCurrentMessage = false
        }
    }
}

// MARK: - KeyboardViewDelegate

extension AuraKeyboardController: KeyboardViewDelegate {

    func keyboardView(_ keyboard: KeyboardView, didTouchDown spec: KeySpec) {
        switch spec.action {
        case .insert, .space:
            feedback?.characterKey()
        case .backspace:
            feedback?.deleteKey(isRepeat: false)
        default:
            feedback?.modeKey()
        }
    }

    func keyboardView(_ keyboard: KeyboardView, didCreateNextKeyboardControl control: UIControl) {
        // `.allTouchEvents` is what gives the globe key its two behaviours:
        // tap advances to the next keyboard, touch-and-hold shows the list.
        // `advanceToNextInputMode()` alone would lose the long-press.
        control.addTarget(self,
                          action: #selector(handleInputModeList(from:with:)),
                          for: .allTouchEvents)
        nextKeyboardControlIsWired = true
    }

    func keyboardView(_ keyboard: KeyboardView, didActivate spec: KeySpec, isRepeat: Bool) {
        // Consumed here, unconditionally, before the switch even looks at
        // what key this is — see the property's own comment for why.
        let revertibleCorrection = pendingRevertibleCorrection
        pendingRevertibleCorrection = nil

        switch spec.action {

        case let .insert(text):
            insertCharacter(text)

        case .space:
            insertSpace()

        case .backspace:
            // A held-down/repeating backspace is the fast-delete path, not a
            // single deliberate tap, and a non-empty selection means
            // `deleteBackward()` does not remove one character — both break
            // `revertCorrection`'s one-character-per-call assumption, so
            // neither may take the revert path. See `hasNonEmptySelection`.
            if let revertibleCorrection, !isRepeat, !hasNonEmptySelection {
                revertCorrection(revertibleCorrection)
            } else {
                // Mode event first, then the edit — see `insertCharacter`.
                modeMachine.handle(.backspaced)
                let deletedASelection = hasNonEmptySelection
                textDocumentProxy.deleteBackward()
                if deletedASelection {
                    // `deleteBackward()` is the only delete primitive
                    // `UITextDocumentProxy` exposes; what it does to a non-empty
                    // selection is the *host's* `UIKeyInput` implementation's
                    // business, and this process cannot see the result. Either it
                    // removed the selection (a span of unknown length, anywhere in
                    // the document) or it removed the character before it. In both
                    // cases the buffer and the ledger have stopped describing the
                    // document, and finding out how would mean reading the editor —
                    // the S3 trap. So this treats a selection-delete the way it
                    // treats a paste: drop the state rather than corrupt it. The
                    // next `textDidChange` re-derives the buffer from the proxy.
                    buffer.clear()
                    authorship.reset()
                    hasNonEmptySelection = false
                    suggestionEngine?.clearFieldSessionState()
                    suggestionBar?.clearSuggestions()
                } else {
                    authorship.recordDeletion()
                }
                if isRepeat { feedback?.deleteKey(isRepeat: true) }
                rebuildLayout()
            }

        case .newline:
            modeMachine.handle(.characterInserted("\n"))
            textDocumentProxy.insertText("\n")
            authorship.recordInsertion("\n")
            rebuildLayout()

        case .shift:
            modeMachine.handle(.shiftTapped(at: Date().timeIntervalSinceReferenceDate))
            rebuildLayout()

        case let .switchPage(page):
            modeMachine.handle(.pageRequested(page))
            rebuildLayout()

        case .nextInputMode:
            // Normally a no-op: `handleInputModeList(from:with:)` is already
            // wired to this control. The fallback only runs if that failed.
            if !nextKeyboardControlIsWired { advanceToNextInputMode() }

        case .dismissKeyboard:
            dismissKeyboard()
        }
    }

    // MARK: Text entry

    /// ORDERING MATTERS.
    ///
    /// `insertText` makes the host call back into `textDidChange` — often
    /// synchronously — which runs `syncFromDocument` and therefore
    /// `.contextChanged`. If the mode event were handled *after* the insert,
    /// the one-shot-shift consumption inside `.characterInserted` /
    /// `.spaceInserted` would run last and wipe out the autocapitalisation that
    /// `.contextChanged` had just correctly derived. Typing "Hi. " would leave
    /// the keyboard lower-case instead of shifted.
    ///
    /// So: mode event first (the key's text was already case-resolved when the
    /// layout was built), then the document edit, then let the callback have
    /// the final word.
    private func insertCharacter(_ text: String) {
        modeMachine.handle(.characterInserted(text))
        lastSpaceInsertedAt = nil
        textDocumentProxy.insertText(text)
        // S3's ledger is updated HERE — in the key handler — and never in
        // `textDidChange`, which also fires for paste, dictation, autofill and the host
        // app writing into its own field. Those are exactly the characters S3 must not
        // credit to the user.
        authorship.recordInsertion(text)
        rebuildLayout()
    }

    private func insertSpace() {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""

        // Both shortcuts below are Aura editing the user's text on its own
        // initiative, and both are `deleteBackward()`-based. They are gated on
        // the same two facts:
        //   • `permitsTextAssistance` — a password / URL / e-mail / card field
        //     is not somewhere Aura silently rewrites characters. (Android's
        //     `FieldTraits.permitsTextAssistance`; this closed the same hole.)
        //   • no active selection — the delete would eat the selection instead
        //     of the trailing space/word. See `replaceCurrentWord`.
        let mayAssist = fieldTraits.permitsTextAssistance && !hasNonEmptySelection

        // Double-space → ". " (matches the system keyboard). Only within a
        // short window, and only after a word character.
        if mayAssist,
           let lastSpace = lastSpaceInsertedAt,
           Date().timeIntervalSince(lastSpace) < 1.2,
           before.hasSuffix(" "),
           let priorCharacter = before.dropLast().last,
           priorCharacter.isLetter || priorCharacter.isNumber {
            modeMachine.handle(.spaceInserted)
            lastSpaceInsertedAt = nil
            textDocumentProxy.deleteBackward()
            textDocumentProxy.insertText(". ")
            authorship.recordDeletion()
            authorship.recordInsertion(". ")
            rebuildLayout()
            return
        }

        // Autocorrect commits on space, and only when the engine marks the
        // candidate as the default. The literal is always still in slot 1 of
        // the bar, so nothing is unrecoverable — and a backspace in the very
        // next instant reverts the whole word, not just the space; see
        // `pendingRevertibleCorrection`.
        if mayAssist, let engine = suggestionEngine {
            let word = TextEditing.currentWord(before: before)
            if !word.isEmpty,
               let correction = engine.autocorrection(for: word),
               correction.isDefault {
                let corrected = LexiconSuggestionEngine.matchCase(of: word, to: correction.text)
                if replaceCurrentWord(with: corrected) {
                    pendingRevertibleCorrection = (literal: word, corrected: corrected)
                }
            }
        }

        modeMachine.handle(.spaceInserted)
        lastSpaceInsertedAt = Date()
        textDocumentProxy.insertText(" ")
        authorship.recordInsertion(" ")
        rebuildLayout()
    }
}

// MARK: - SuggestionBarViewDelegate

extension AuraKeyboardController: SuggestionBarViewDelegate {

    func suggestionBar(_ bar: SuggestionBarView, didSelect suggestion: Suggestion) {
        // Whatever the bar just did supersedes any pending backspace-revert
        // from an earlier autocorrection.
        pendingRevertibleCorrection = nil

        // The bar is emptied by `updateSuggestions` in a field that permits no
        // assistance, so this is unreachable there — belt and braces, because
        // the cost of being wrong is Aura writing into a password field.
        guard fieldTraits.permitsTextAssistance, !hasNonEmptySelection else {
            bar.clearSuggestions()
            return
        }

        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let word = TextEditing.currentWord(before: before)

        if suggestion.kind == .literal {
            // The user is telling us the word is fine. Stop offering to change
            // it for the rest of the session.
            suggestionEngine?.rememberUserChoice(word)
            bar.clearSuggestions()
            return
        }

        modeMachine.handle(.spaceInserted)
        lastSpaceInsertedAt = Date()
        replaceCurrentWord(with: suggestion.text)

        // NOT `insertSpace()`. That is the deliberate structural reason this
        // path cannot re-autocorrect the word the user just chose: the
        // autocorrect-on-space hook lives inside `insertSpace()` and nowhere
        // else, so a trailing space committed here never re-enters it. (Android
        // routes every insert through one entry point and therefore needs an
        // explicit `suppressNextAutocorrectHook` flag to get the same result —
        // `AuraInputMethodService.applySuggestion`. Same bug, two shapes;
        // `ControllerSurfaceTests.testSuggestionTapCannotReEnterAutocorrect`
        // pins this one so a "tidy-up" that reroutes it fails loudly.)
        textDocumentProxy.insertText(" ")
        authorship.recordInsertion(" ")
        rebuildLayout()
        bar.clearSuggestions()
    }

    func suggestionBarDidTapFullAccessUpsell(_ bar: SuggestionBarView) {
        // A keyboard extension cannot open Settings or its host app without
        // going through the responder chain for `UIApplication`, which is both
        // fragile and an App Review risk. So the upsell explains itself in
        // place and never navigates anywhere.
        bar.setSuggestions([
            Suggestion(text: "Settings › General › Keyboard › Aura", kind: .completion)
        ])
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak bar] in
            bar?.clearSuggestions()
        }
    }
}

// MARK: - ReflectCardViewDelegate

extension AuraKeyboardController: ReflectCardViewDelegate {

    func reflectCardDidRequestDismiss(_ card: ReflectCardView) {
        hideReflectCard(animated: true)
    }

    func reflectCardDidComplete(_ card: ReflectCardView) {
        hideReflectCard(animated: true)
    }
}

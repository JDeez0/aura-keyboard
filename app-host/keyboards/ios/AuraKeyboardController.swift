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
import AuraClassifierKit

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

    // Consecutive elevated samples before the card appears is no longer a
    // constant here — it is `KeyboardConfig.sustainedSamplesRequired`, set from
    // the user's "how quickly should Aura speak up" preference. It was one of
    // the thresholds governing this decision that nobody had chosen and nobody
    // could see, which is exactly the complaint that surfaced the 60-character
    // floor. Two samples, roughly six seconds, remains the default.
    /// Minimum gap between two cards, regardless of message boundaries.
    private static let nudgeCooldown: TimeInterval = 120

    /// gh#256: run the Foundation Models spike on appearance. Diagnostic
    /// builds only — flip OFF (or delete with the spike file) once the spike
    /// has reported. Once per process, tracked by the launched flag.
    /// gh#256: this diagnostic proved the framework is reachable from the
    /// keyboard process but is UNAVAILABLE on devices without Apple
    /// Intelligence — every appearance printed "fm1 avail NO" over the top
    /// of the keyboard. The spike has answered its question; leave it OFF
    /// unless actively re-running the diagnostic on an Apple-Intelligence
    /// device.
    static let runFoundationModelsSpike = false
    static var foundationModelsSpikeLaunched = false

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

    /// The context-aware, all-length corrector (spatial taps + n-gram context +
    /// frequency-scaled literal guard; `TapAwareCorrector`) replacing the legacy
    /// length-floored `LexiconSuggestionEngine.autocorrection`. Shipped ON since
    /// 2026-08-12 (device-verified, then eval-harness tuned — commit 0062de4);
    /// `false` restores the legacy path as the revert lever. See
    /// docs/research/autocorrect-context-policy.md.
    private static let useContextCorrector = true

    /// Raw tap points AND the character each tap inserted, for the word
    /// currently being typed, in the keyboard's coordinate space. Fed to the
    /// spatial model at word commit. Only populated when `useContextCorrector`
    /// is on.
    ///
    /// The characters are not decoration: without them the only test for "does
    /// this trace describe the current word" is a length comparison, which is
    /// gh#258 — a stale trace of the same length is scored as if it were the
    /// real taps. See TapTrace.swift.
    private var tapBuffer = TapTrace()

    /// The preceding text the last document sync observed, used to notice a
    /// caret move the keyboard never saw as a keystroke (gh#258). `nil` until
    /// the first sync of a field.
    private var lastSyncedPrecedingText: String?

    /// The bundled n-gram context model. Starts uniform (spatial-only) and is
    /// swapped in by `preloadLanguageAssets` from a background queue — it used
    /// to be a `lazy var` whose 1.3 MB parse ran INSIDE the first space-bar
    /// touch handler of every session, a hard visible stall (latency audit
    /// finding #2, docs/research/keyboard-input-latency.md).
    private var contextLanguageModel: ContextLanguageModel = UniformLanguageModel()
    /// Next-word prediction index for the suggestion bar's PREDICTION mode.
    /// Built from the same parse as `contextLanguageModel`.
    private var nextWordPredictor: NextWordPredictor?
    private var languageAssetsLoadStarted = false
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

    /// How the current message is being WRITTEN — speed, corrections, how long.
    /// The signals a rule about drunk texting is made of, where content and
    /// length are both irrelevant. Counts and durations only; see ComposeMetrics.
    private var composeMetrics = ComposeMetrics()

    /// What this user's messages are usually like, so "long" can mean "long for
    /// them". Lives in the keyboard because that is where message lengths are
    /// seen; it is integers, and never leaves this process.
    private var lengthBaseline = PersonalBaseline()
    private var scoreBaseline = ScoreBaseline()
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

    /// 2026-08-07: `UITextDocumentProxy.documentIdentifier` is declared as a
    /// non-optional `UUID` in Swift's UIKit overlay, but the underlying
    /// Objective-C `NSUUID` can genuinely be nil — confirmed the hard way, via
    /// 24 real on-device crash reports (`EXC_BREAKPOINT` /
    /// `UUID._unconditionallyBridgeFromObjectiveC`) pulled from the device,
    /// spanning 2026-08-02 through the day this was found, both from
    /// `viewWillAppear`'s read and from `syncFieldIdentity()`'s. This is the
    /// same class of Swift/Objective-C bridging defect that has previously hit
    /// `UUID` itself (a different call site), `IndexPath`, and `Data`
    /// elsewhere — Apple's own historical fix for `Data` was to make the
    /// bridge function itself nil-tolerant, not to add caller-side guards,
    /// i.e. this is a framework-level defect, not misuse on our part. Reading
    /// through Key-Value Coding routes through the *conditional* bridge path
    /// instead of the compiler-synthesized unconditional one, which returns
    /// nil instead of trapping — this is reasoned from how Swift's bridging
    /// codegen works, not a documented Apple-sanctioned fix (none exists
    /// publicly for this exact property), so treat it as the best available
    /// mitigation for a framework bug, not a guarantee.
    ///
    /// This crash is very plausibly a major, previously-undiscovered
    /// contributor to KNOWN-12 (docs/KNOWN-ISSUES.md): every crash forces the
    /// extension to restart mid-appearance, before whatever height negotiation
    /// was in flight ever gets the chance to settle — and it fires on
    /// `viewWillAppear` (every appearance) and `textDidChange` (every
    /// keystroke), squarely inside the exact critical early window the whole
    /// investigation has been focused on.
    private func safeDocumentIdentifier() -> UUID? {
        (textDocumentProxy as? NSObject)?.value(forKey: "documentIdentifier") as? UUID
    }

    /// TEMP DIAGNOSTIC (KNOWN-12, 2026-08-07/08 overnight). Pure introspection,
    /// deliberately never invokes anything. `NSISEngine` is Foundation's
    /// private constraint-solving engine; a reverse-engineered header
    /// (github.com/nst/iOS-Runtime-Headers) documents undocumented
    /// trace-to-file selectors (`enableEngineTrace`,
    /// `setEnableEngineTrace:`, `setTraceFileSuffix:`) that, if they exist on
    /// this iOS build, could give a ground-truth log of every constraint edit
    /// the system makes to the keyboard's height -- exactly the visibility
    /// this investigation has been missing all night (LLDB attach is blocked,
    /// see KNOWN-ISSUES.md). Deliberately NOT calling these tonight: they are
    /// undocumented private selectors with guessed argument types, `perform`-
    /// based dispatch on a wrong signature can hard-crash in ways Swift's
    /// error handling can't catch, and the user is asleep and unable to help
    /// recover the device. This only answers "do the class and selectors
    /// exist on this build" -- `responds(to:)`/`NSClassFromString` can't
    /// crash -- so tomorrow's real attempt starts from fact instead of a
    /// guess from a 2017-era reverse-engineered header.
    private func logNSISEngineTraceAvailability() {
        guard Self.enableKnown12Diagnostics else { return }
        guard let engineClass = NSClassFromString("NSISEngine") as? NSObject.Type else {
            log.debug("[nsisengine] class: not found")
            return
        }
        log.debug("[nsisengine] class: found")

        let engineInstanceResponds = engineClass.instancesRespond(to: NSSelectorFromString("enableEngineTrace"))
        switch engineInstanceResponds {
        case true: log.debug("[nsisengine] instance selector enableEngineTrace: found")
        case false: log.debug("[nsisengine] instance selector enableEngineTrace: not found")
        }

        let setterResponds = engineClass.instancesRespond(to: NSSelectorFromString("setEnableEngineTrace:"))
        switch setterResponds {
        case true: log.debug("[nsisengine] instance selector setEnableEngineTrace:: found")
        case false: log.debug("[nsisengine] instance selector setEnableEngineTrace:: not found")
        }

        let suffixSetterResponds = engineClass.instancesRespond(to: NSSelectorFromString("setTraceFileSuffix:"))
        switch suffixSetterResponds {
        case true: log.debug("[nsisengine] instance selector setTraceFileSuffix:: found")
        case false: log.debug("[nsisengine] instance selector setTraceFileSuffix:: not found")
        }

        let suffixGetterResponds = engineClass.instancesRespond(to: NSSelectorFromString("traceFileSuffix"))
        switch suffixGetterResponds {
        case true: log.debug("[nsisengine] instance selector traceFileSuffix: found")
        case false: log.debug("[nsisengine] instance selector traceFileSuffix: not found")
        }

        // Whether the shared/singleton accessor exists at all, since every
        // reverse-engineered call pattern seen goes through
        // `NSISEngine.sharedEngine` or a per-view engine rather than `alloc]
        // init]`. A class-side responder check, still non-invoking.
        let sharedEngineResponds = engineClass.responds(to: NSSelectorFromString("sharedEngine"))
        switch sharedEngineResponds {
        case true: log.debug("[nsisengine] class selector sharedEngine: found")
        case false: log.debug("[nsisengine] class selector sharedEngine: not found")
        }
    }

    /// 2026-08-09 (KNOWN-12) — read-only, no behavior change. Called from
    /// every early lifecycle point to find out precisely when `view.superview`
    /// first becomes non-nil, before attempting `translatesAutoresizingMaskIntoConstraints
    /// = false` on the root `view` itself: pinning `view` to a superview that
    /// doesn't exist yet (or reasoning about timing incorrectly) is very
    /// plausibly what made the 2026-08-06 attempt at exactly this break touch
    /// input, since that attempt removed the autoresizing mask without adding
    /// any replacement leading/trailing/top constraints at all. `view.superview`
    /// is already read constantly, every 100ms, by `frameMonitor`'s timer with
    /// no observed ill effect — unlike `self.inputView` (a different, far less-
    /// touched property whose read-only access alone measurably worsened
    /// KNOWN-12) — so this specific read carries a well-established, much lower
    /// risk profile within this codebase already.
    private func logSuperviewTiming(at point: String) {
        guard Self.enableKnown12Diagnostics else { return }
        let hasSuperview = view.superview != nil
        switch (point, hasSuperview) {
        case ("viewDidLoad", true): log.debug("[height] superview timing: present at viewDidLoad")
        case ("viewDidLoad", false): log.debug("[height] superview timing: absent at viewDidLoad")
        case ("viewWillAppear", true): log.debug("[height] superview timing: present at viewWillAppear")
        case ("viewWillAppear", false): log.debug("[height] superview timing: absent at viewWillAppear")
        case ("viewWillLayoutSubviews", true): log.debug("[height] superview timing: present at viewWillLayoutSubviews")
        case ("viewWillLayoutSubviews", false): log.debug("[height] superview timing: absent at viewWillLayoutSubviews")
        case ("viewDidLayoutSubviews", true): log.debug("[height] superview timing: present at viewDidLayoutSubviews")
        case ("viewDidLayoutSubviews", false): log.debug("[height] superview timing: absent at viewDidLayoutSubviews")
        default: log.debug("[height] superview timing: unknown point")
        }
    }

    /// 2026-08-09 (KNOWN-12): read-only diagnostic, added after a live syslog
    /// capture through an actual lockup repro caught UIKitCore logging the
    /// same `_UIHostedWindow`/`_UIViewServiceViewControllerOperator` object
    /// addresses across every reopen in the burst — the hosting window is
    /// never recreated, only a lightweight per-appearance session wrapper is.
    /// Everything this file has measured about the growth so far
    /// (`frameMonitor`, `superview: taller`) is this process's own inference
    /// from `view.bounds`/`superview.bounds` — never Apple's own authoritative
    /// value for what it thinks this window's frame actually is.
    ///
    /// 2026-08-09 (KNOWN-12): closes a real gap found on adversarial review of
    /// this file's own "the same window persists across reopens" conclusion.
    /// That conclusion was based on a printed hex address (`_UIHostedWindow:
    /// 0x105908000`) appearing identically across four log lines in one
    /// capture — real evidence, but not airtight: a memory allocator can hand
    /// the exact same freed address back to a genuinely *new* object, and a
    /// printed pointer alone cannot distinguish "the same object, still
    /// alive" from "a coincidentally identical address, different object."
    /// A `weak` Swift reference does not have this problem — ARC is
    /// guaranteed to zero a weak reference the instant its referent actually
    /// deallocates, *before* that memory can be reused for anything else, so
    /// comparing a weak reference held across appearances against the
    /// current window is dangling-pointer-proof in a way a printed address
    /// can never be. `static`, not instance-level, for the same
    /// instance-churn reason as every other cross-appearance marker in this
    /// file — an instance property would read as "no previous reference"
    /// almost every appearance regardless of what the window itself did.
    ///
    /// 2026-08-09, corrected same day: originally read `view.superview`, on
    /// the (wrong) assumption that the `_UIHostedWindow` sits exactly one
    /// level up. The very next on-device repro caught this directly —
    /// `view.superview`'s class logged as "other, not _UIHostedWindow" on
    /// all three appearances, and its own weak-reference check showed it
    /// genuinely being deallocated between appearances (a real, different,
    /// per-appearance wrapper view — not the persistent window this
    /// diagnostic exists to track). `view.window`, not `view.superview`, is
    /// what this file's own older `frameMonitorTimer` hypothesis checks
    /// already correctly use for this exact purpose ("matches own window
    /// height") — UIKit resolves `.window` by walking up however many
    /// superviews it takes to reach the real containing `UIWindow`, rather
    /// than assuming a fixed hierarchy depth the way reading `.superview`
    /// directly does. Should have reused that existing, already-correct
    /// pattern the first time; didn't. Fixed now.
    private static weak var previousAppearanceHostedWindow: AnyObject?
    private static var hasEverRecordedAnAppearance = false

    private func logHostedWindowIdentityAcrossAppearances() {
        guard Self.enableKnown12Diagnostics else { return }
        guard let hostedWindow = view.window else {
            log.debug("[height] hostedWindow identity: no window yet")
            return
        }
        if !Self.hasEverRecordedAnAppearance {
            log.debug("[height] hostedWindow identity vs previous appearance: first appearance ever, no baseline")
        } else if let previous = Self.previousAppearanceHostedWindow {
            if hostedWindow === previous {
                log.debug("[height] hostedWindow identity vs previous appearance: same object, weak ref survived")
            } else {
                log.debug("[height] hostedWindow identity vs previous appearance: different object, both alive")
            }
        } else {
            log.debug("[height] hostedWindow identity vs previous appearance: previous object was deallocated")
        }
        Self.previousAppearanceHostedWindow = hostedWindow
        Self.hasEverRecordedAnAppearance = true
    }

    /// 2026-08-09 (KNOWN-12): the second half of the same adversarial review
    /// — `logHostingHandleFrame()` below assumes `view.window` is a
    /// `_UIHostedWindow` instance. Cheap to check directly and worth knowing
    /// for certain, since a wrong assumption here would make every
    /// `hostingHandle`/`rootLayerFrame` reading silently meaningless (falling
    /// into `logHostingHandleFrame`'s own "does not respond" branches) without
    /// this making it visible *why* — exactly the failure mode the
    /// `view.superview`-based version of this same check actually caught on
    /// the very next repro (see `logHostedWindowIdentityAcrossAppearances`'s
    /// doc comment for the correction).
    private func logHostedWindowClassName() {
        guard Self.enableKnown12Diagnostics else { return }
        guard let hostedWindow = view.window else {
            log.debug("[height] hostedWindow class: no window yet")
            return
        }
        let className = NSStringFromClass(type(of: hostedWindow))
        switch className {
        case "_UIHostedWindow": log.debug("[height] hostedWindow class: _UIHostedWindow (expected)")
        case "UIWindow": log.debug("[height] hostedWindow class: plain UIWindow")
        default: log.debug("[height] hostedWindow class: other, not _UIHostedWindow")
        }
    }

    /// `_UIHostedWindow.hostingHandle` and `_UIHostedWindowHostingHandle
    /// .rootLayerFrame` are real, declared properties — confirmed via a real
    /// reverse-engineered header (`qingralf/iOS26-Runtime-Headers`,
    /// `_UIHostedWindow.h` / `_UIHostedWindowHostingHandle.h`, generated by
    /// RuntimeBrowser against this exact iOS version), not guessed selector
    /// names — so this reads through their real accessor methods rather than
    /// risking `valueForUndefinedKey:`. `responds(to:)` is checked at every
    /// step before any `value(forKey:)` call regardless, matching this
    /// file's established caution for private-API introspection (see
    /// `logNSISEngineTraceAvailability`) — so a wrong assumption about the
    /// object's actual class fails safely into a logged "does not respond"
    /// branch rather than crashing. Reads `view.window`, not
    /// `view.superview` — see `logHostedWindowIdentityAcrossAppearances`'s
    /// doc comment for why the first version of this diagnostic used the
    /// wrong one and how the very next repro caught it.
    /// 2026-08-09 (KNOWN-12): extracted from `logHostingHandleFrame()` so
    /// `startFrameMonitor()`'s 100ms timer can sample the same authoritative
    /// value continuously, not just once per clean dismissal — see that
    /// timer's own new block below for why this matters. Pure KVC read, same
    /// `responds(to:)` guards, no behavior change from the original.
    private func readHostingHandleHeight() -> CGFloat? {
        // 2026-08-11 (KNOWN-12): defensive — both callers are themselves
        // gated, but this is the single most hosting-adjacent read in the
        // file, so it refuses on its own too. See `enableKnown12Diagnostics`.
        guard Self.enableKnown12Diagnostics else { return nil }
        guard let hostedWindow = view.window as? NSObject else { return nil }
        let hostingHandleSelector = NSSelectorFromString("hostingHandle")
        guard hostedWindow.responds(to: hostingHandleSelector) else { return nil }
        guard let handle = hostedWindow.value(forKey: "hostingHandle") as? NSObject else { return nil }
        let rootLayerFrameSelector = NSSelectorFromString("rootLayerFrame")
        guard handle.responds(to: rootLayerFrameSelector) else { return nil }
        guard let boxed = handle.value(forKey: "rootLayerFrame") as? NSValue else { return nil }
        return boxed.cgRectValue.height
    }

    private func logHostingHandleFrame() {
        guard Self.enableKnown12Diagnostics else { return }
        guard let height = readHostingHandleHeight() else {
            log.debug("[height] hostingHandle: not readable")
            return
        }

        // Same 25pt-bucket resolution as `frameMonitor`, for direct
        // comparability against that diagnostic's own output.
        switch height {
        case ..<200: log.debug("[height] hostingHandle height: under 200")
        case 200..<300: log.debug("[height] hostingHandle height: 200-300")
        case 300..<400: log.debug("[height] hostingHandle height: 300-400")
        case 400..<600: log.debug("[height] hostingHandle height: 400-600")
        case 600..<900: log.debug("[height] hostingHandle height: 600-900")
        case 900..<1300: log.debug("[height] hostingHandle height: 900-1300")
        case 1300..<1800: log.debug("[height] hostingHandle height: 1300-1800")
        default: log.debug("[height] hostingHandle height: 1800 or more")
        }

        // The direct test this diagnostic exists for: does Apple's own
        // authoritative value climb appearance over appearance, the way the
        // lockup repro's object-identity evidence predicts it should — same
        // bucket shape as `vs previous appearance` above, for the same
        // reason (instance churn; `static`, not instance, state).
        if let previous = Self.lastHostingHandleHeight {
            let delta = height - previous
            switch delta {
            case ..<(-150): log.debug("[height] hostingHandle vs previous appearance: decreased, large")
            case ..<(-1): log.debug("[height] hostingHandle vs previous appearance: decreased, small")
            case (-1)...1: log.debug("[height] hostingHandle vs previous appearance: unchanged")
            case 1...150: log.debug("[height] hostingHandle vs previous appearance: increased, small")
            default: log.debug("[height] hostingHandle vs previous appearance: increased, large")
            }
        } else {
            log.debug("[height] hostingHandle vs previous appearance: first appearance, no baseline")
        }
        Self.lastHostingHandleHeight = height
    }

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
    /// Where the finger landed for the `.insert` key currently being activated.
    ///
    /// The tap trace records a character when it is actually INSERTED, not when
    /// the key is touched down. The two are not the same event: a commit runs
    /// in `didActivate` (punctuation commits the word BEFORE the mark is
    /// inserted), and a touch that starts on a key and slides off never
    /// activates at all. Recording at touch-down put the trace one character
    /// ahead exactly at a punctuation commit and left phantom entries after a
    /// slide-off, so the trace no longer described the word either time
    /// (2026-12-07 review findings 1 and 3).
    private var pendingInsertionPoint: TouchDecoder.Point?
    /// Whether the word committed by the previous space was refused (a
    /// mid-word caret, an untrusted caret, or nothing typed). Read by the
    /// double-space shortcut in `insertSpace`, which must not manufacture a
    /// sentence end inside a word Aura declined to touch.
    private var lastSpaceCommitDeclined = false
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
    /// Still not cleared from `selectionDidChange` — `insertText`'s own
    /// selection-change side effects cannot be ordered reliably without a
    /// device, and clearing there risks wiping the flag before the user can
    /// use it. Instead `prefixBeforeWord` closes the residual gap KNOWN-9
    /// recorded: it is the text before the corrected word at the moment the
    /// revert was armed, and `revertPlan` refuses unless the document still
    /// has exactly that prefix. A caret move always changes it, so an external
    /// move between the correction and the backspace can no longer revert a
    /// different occurrence of the word — the backspace falls through to one
    /// ordinary delete (gh#259).
    private var pendingRevertibleCorrection: (literal: String, corrected: String,
                                              prefixBeforeWord: String)?

    /// The most recent autocorrection that was applied and NOT yet reverted.
    /// If it survives to the next word-boundary commit (a space or
    /// word-ending punctuation committing the following word), the user kept
    /// it — the "the autocorrect was correct" signal — and it is recorded
    /// into the durable acceptance store (AcceptedCorrections.swift) at that
    /// boundary. Cleared on every revert path so a rejection is never counted
    /// as an acceptance, and on dismissal/field-reset/drag like its revert
    /// counterpart. In-memory only: the DURABLE copy lives in
    /// `acceptedCorrections`, written on the commit boundary, not per
    /// keystroke.
    private var pendingAcceptedCorrection: (literal: String, corrected: String)?

    /// The pre-correction literal offered as a bar chip right after an
    /// automatic correction — the subtle "a correction just happened" signal,
    /// and the tap-to-undo. Unlike `pendingRevertibleCorrection` (consumed by
    /// the very next key event for the backspace-revert), this survives until
    /// the user types the next character or interacts with the bar.
    private var barRevertOffer: (literal: String, corrected: String)?

    /// Generation stamp for background suggestion computes; a result whose
    /// stamp is stale by the time it reaches the main queue is dropped.
    private var suggestionGeneration: UInt64 = 0

    /// The last CORRECTION decision the background pass computed for the bar,
    /// keyed by (word, previous). The space press commits from this cache —
    /// the ~25k-word candidate scan must never run under the finger (latency
    /// audit finding #1); the bar computation already did it between
    /// keystrokes. On a miss (space outran the background pass) the commit
    /// path falls back to computing synchronously, which is exactly the
    /// pre-pipeline behaviour.
    ///
    /// Keyed by the typed word, the previous word AND the tap-trace fingerprint:
    /// the decision was computed from those taps, so a decision computed for a
    /// different trace (or for no taps at all) is not the same decision and must
    /// not be reused (gh#258).
    private var cachedCorrection: (word: String, previous: String?, taps: String,
                                   decision: CorrectionDecision)?

    /// Serial background queue for suggestion/correction scoring.
    private let suggestionQueue = DispatchQueue(label: "keyboard.suggestions", qos: .userInteractive)

    /// Collapses the textDidChange/selectionDidChange double-fire into ONE
    /// document sync per runloop turn. Most hosts fire both callbacks for a
    /// single `insertText`, which used to run the whole sync — buffer rewrite,
    /// mode event, relayout, suggestion pass — twice per keystroke (latency
    /// audit findings #1/#7/#8). Pure control flow: no value is ever derived
    /// from the text to compare (PG007).
    private var documentSyncScheduled = false

    // MARK: - Views

    private var keyboardView: KeyboardView!
    private var suggestionBar: SuggestionBarView!
    private var reflectCard: ReflectCardView?

    /// The kaomoji picker, while it is up. Covers the key grid exactly.
    private var kaomojiPanel: KaomojiPanelView?
    private var heightConstraint: NSLayoutConstraint?
    /// 2026-08-09 (KNOWN-12): the superview `rootViewPositionConstraints` was
    /// last installed against, so a reused controller instance whose
    /// superview identity changes between appearances (a fresh host-side
    /// `_UISizeTrackingView`/window, not just a fresh value) reinstalls
    /// rather than silently keeping constraints pinned to a detached view.
    /// See `installRootViewPositionConstraintsIfNeeded`.
    private weak var rootViewPositionSuperview: UIView?
    private var rootViewPositionConstraints: [NSLayoutConstraint] = []
    /// 2026-08-11 (KNOWN-12, arm B): `useContentDrivenHeightChain`'s
    /// constraint objects — created exactly once per controller instance in
    /// `installContentDrivenHeightChainIfNeeded()` and only ever mutated via
    /// `.constant` afterwards (never stripped and reinstalled — that pattern
    /// is implicated in the ratchet). The card-side objects live once per
    /// `ReflectCardView` instance instead: a fresh card is built on every
    /// `presentReflectCard()`, gets fresh constraints there, and both die
    /// together in `hideReflectCard`. All `nil`/empty whenever the toggle is
    /// `false`.
    private var contentDrivenKeyboardHeightConstraint: NSLayoutConstraint?
    private var contentDrivenBarHeightConstraint: NSLayoutConstraint?
    private var contentDrivenBarLeadingConstraint: NSLayoutConstraint?
    private var contentDrivenBarTrailingConstraint: NSLayoutConstraint?
    private var contentDrivenViewTopToBarConstraint: NSLayoutConstraint?
    private var contentDrivenCardHeightConstraint: NSLayoutConstraint?
    private var contentDrivenCardLeadingConstraint: NSLayoutConstraint?
    private var contentDrivenCardTrailingConstraint: NSLayoutConstraint?
    private var contentDrivenCardConstraints: [NSLayoutConstraint] = []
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
    private var lastRequestedHeight: CGFloat = 0 {
        didSet { Self.lastRequestedHeightStatic = lastRequestedHeight }
    }
    /// TEMP DIAGNOSTIC (2026-08-07 follow-up). `static` deliberately, not an
    /// instance property — a first version used an instance property and the
    /// very first capture with it showed 3 fresh `viewDidLoad` calls (3 brand
    /// new controller *instances*) inside one short manual test, meaning
    /// nearly every appearance gets a genuinely new instance even within the
    /// same process, not just across process restarts. An instance property
    /// resets to `nil` for each of those, so the comparison this exists for
    /// almost never had a previous value to compare against. `static` is
    /// process-lifetime, surviving instance churn, which is what this
    /// actually needs to test the founder's specific, confident claim: height
    /// keeps *adding* on every reopen within the same host app, no break,
    /// only resetting on an app switch — a materially different claim than
    /// "lands on a different wrong value each time" (what the coarse
    /// 150pt-wide frameMonitor buckets, compared across a same-process
    /// capture, actually showed: an alternating large/extreme pattern, not a
    /// clean monotonic climb). This compares each appearance's settled height
    /// directly against the previous one's, regardless of which controller
    /// instance either belongs to, which can't hide that ambiguity the way
    /// coarse buckets can.
    private static var lastAppearanceSettledHeight: CGFloat?
    /// 2026-08-09 (KNOWN-12): the previous appearance's reading from
    /// `logHostingHandleFrame()` — see that method's doc comment. `static`
    /// for the same instance-churn reason as `lastAppearanceSettledHeight`.
    private static var lastHostingHandleHeight: CGFloat?
    /// Gates the deferred height-constraint install to once per appearance —
    /// see `installOrRefreshHeightConstraint`'s doc comment (KNOWN-12,
    /// 2026-08-07) for why installing synchronously in `viewWillAppear` loses
    /// a priority race against iOS's own transient height constraint. Reset
    /// at the top of every `viewWillAppear`.
    private var hasInstalledHeightConstraintThisAppearance = false

    /// 2026-08-09 (KNOWN-12): incremented once per `viewWillAppear`, never
    /// reset. Guards the deferred `DispatchQueue.main.async` closure in
    /// `viewDidLayoutSubviews` against a real, previously-unexamined race
    /// found by a fresh code audit: this controller instance is frequently
    /// *reused* across appearances (documented repeatedly elsewhere in this
    /// file's `viewDidLoad`/`deinit` count comparisons), so a fast dismiss/
    /// reopen can start appearance N+1 on the same instance before appearance
    /// N's deferred closure has actually run. That closure was plain
    /// fire-and-forget with no cancellation and no way to tell "this belongs
    /// to an appearance that already ended" — so it could call
    /// `installOrRefreshHeightConstraint()` at a non-deterministic point
    /// relative to the *wrong* appearance's transient system constraint,
    /// appearance by appearance, unpredictably. This is a genuinely new
    /// mechanism, independent of every constraint-strategy experiment tried
    /// so far — all of them scheduled their first install through this exact
    /// same undguarded closure, which is consistent with all of them showing
    /// the identical 0-match failure pattern regardless of what happened
    /// inside `installOrRefreshHeightConstraint()` itself.
    private var appearanceGeneration = 0

    /// 2026-08-09 (KNOWN-12) — `static`, for the same reason every other
    /// cross-appearance marker in this file is: a fresh instance is common
    /// enough that an instance property would usually just read as empty.
    /// Snapshotted into `previousAppearanceRequestedHeight` at the top of
    /// `viewWillAppear`, before this appearance's own request overwrites it —
    /// see `useAlternatingHeightTest`'s doc comment for what this exists to
    /// test. Updated in parallel with `lastRequestedHeight` everywhere that
    /// property is set.
    private static var lastRequestedHeightStatic: CGFloat?

    /// What the *previous* appearance (any instance) last requested, frozen
    /// at the moment this appearance's `viewWillAppear` began. `nil` on a
    /// genuine first appearance this process.
    private static var previousAppearanceRequestedHeight: CGFloat?

    /// 2026-08-09 (KNOWN-12): `static` deliberately — shared across every
    /// instance in this process, holding whichever instance's `viewWillAppear`
    /// ran most recently. Added after external research found a real, shipping
    /// keyboard extension (`getdictus/dictus-ios`, issue #129/#130) whose
    /// outwardly identical symptom — height oscillating unpredictably across
    /// appearances, no relationship to what its own constraint requested —
    /// turned out to be caused by leaked `UIInputViewController` instances (19
    /// counted in one of their sessions) each still alive and independently
    /// reacting to events, racing each other's height mutations. Confirmed the
    /// same class of thing genuinely happens here, not just in principle: a
    /// live-instance-count analysis of this project's own capture logs (three
    /// independent captures, all instrumented with the existing `viewDidLoad`/
    /// `deinit` markers) found **two instances concurrently alive at once,
    /// multiple times per capture, in every capture checked** — this was never
    /// previously noticed because nothing before this counted concurrency, only
    /// the aggregate `viewDidLoad` vs. `deinit` totals (which a busy but
    /// non-overlapping churn pattern can satisfy just as well as a real
    /// overlap). Every height-mutation entry point now checks this token
    /// before acting — matching `dictus-ios`'s actual fix (PR #139) exactly:
    /// move the check to the point of action, not just to `viewDidLoad`/
    /// `deinit`, since a stale-but-not-yet-deallocated instance can still
    /// receive `viewDidLayoutSubviews`/`updateViewConstraints` calls.
    private static var activeControllerToken: ObjectIdentifier?

    /// `true` only for the instance whose `viewWillAppear` ran most recently
    /// in this process. See `activeControllerToken`.
    private var isActiveController: Bool {
        Self.activeControllerToken == ObjectIdentifier(self)
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()

        // REVERTED 2026-08-06: `view.translatesAutoresizingMaskIntoConstraints
        // = false` was tried here as a fix for KNOWN-12 (the growing bottom
        // gap). On-device it did not fix the gap, and it also left the root
        // view with no width/position constraints (only the explicit height
        // one below), which correlates with a new regression -- keys stopped
        // registering touches at all. Reverted. Diagnostic logging (below and
        // in `installOrRefreshHeightConstraint`) proved separately that our own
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
        logNSISEngineTraceAvailability()
        logSuperviewTiming(at: "viewDidLoad")

        // 2026-08-09 (KNOWN-12): REVERTED. This block used to unconditionally
        // read `self.inputView` here (even with `useInputViewAllowsSelfSizing`
        // left `false`) purely to log whether it was present. On-device this
        // measurably made KNOWN-12 worse — frameMonitor divergence samples
        // went 100% extreme/large (2902/1241, zero medium/small/matches) vs.
        // this same morning's baseline test (~8% extreme, mostly
        // medium/large), and the self-healing "system re-added its own
        // constraint" counter fired 87 times across only 8 appearances,
        // roughly 4x any previously observed rate. The mere act of *reading*
        // `self.inputView` this early (`viewDidLoad`) is the leading suspect —
        // it may force iOS to lazily attach its own input-view machinery
        // earlier than it otherwise would, ahead of this file's carefully-
        // timed deferred height-constraint install. Not re-attempting this
        // check, even read-only, without isolating it from every other change
        // and testing alone first. See KNOWN-ISSUES.md KNOWN-12 for the full
        // account — this is now itself a documented, real hazard, not a
        // neutral diagnostic.

        // 2026-08-09 (KNOWN-12) — visual mitigation, not a root-cause fix.
        // The 2026-08-09 alternating-height experiment proved decisively that
        // this extension's hosting *window* is sized by something entirely
        // outside this process's reach — declaring a different height (300pt
        // vs. 700pt, alternating every appearance) never once changed the
        // actual rendered size. Nothing in this file can fix that number.
        // What it can still do is stop *painting* the excess: `view` used to
        // be opaque (`theme.keyboardBackground`), so an oversized window
        // showed as a visible gray/dark box above the real content — exactly
        // the "container is too tall" visual the founder has been reporting.
        // `keyboardView` and `suggestionBar` were both `.clear`, relying
        // entirely on this color showing through them — now `view` is
        // `.clear` instead, and `keyboardView`/`suggestionBar` paint their
        // own real content areas opaque directly (see their own `init`/
        // `setTheme`/`applyTheme`). The area between the top band and the key
        // grid — the actual gap when the window is oversized — is now
        // genuinely transparent rather than a colored box. This does not
        // touch touch/hit-testing (deliberately deferred as a separate,
        // single-variable follow-up — see KNOWN-ISSUES.md KNOWN-12 for why).
        view.backgroundColor = .clear

        let idiom = DeviceIdiom(traitCollection.userInterfaceIdiom)
        let layout = KeyboardLayoutProvider.layout(for: modeMachine.mode, context: layoutContext)

        keyboardView = KeyboardView(layout: layout, theme: theme, idiom: idiom)
        keyboardView.delegate = self
        view.addSubview(keyboardView)
        // The delegate is set after init, so the globe control created during
        // init has not been reported yet. Ask for it explicitly.
        keyboardView.reportNextKeyboardControl()

        // TRIED TWICE, REVERTED TWICE (2026-08-07). Pinning `keyboardView`
        // with real Auto Layout constraints instead of a manually-assigned
        // frame was tried once, reverted after an apparent switch-back-to-
        // system-keyboard regression, then retried after fixing an unrelated
        // crash (`safeDocumentIdentifier()`) on the theory that the first
        // regression was actually that crash, not this change. The retry, on
        // a confirmed crash-free build (0 new crash reports across the whole
        // test), produced a *different and worse* failure: the Aura keyboard
        // didn't render at all, the system keyboard showed in its place
        // (raised too high), then a real switch-back followed. No new crash
        // report either time. That rules out the crash-confound theory
        // cleanly: this specific change is independently, reproducibly
        // harmful, twice, under two different confounding conditions. Not
        // attempting a third variant of "make keyboardView's constraints
        // real" without first getting actual visibility into *why* --
        // Xcode's View Debugger or LLDB (both blocked so far this session by
        // device/tooling access, not by lack of trying) would show directly
        // whether this produces a genuine Auto Layout conflict, an
        // unsatisfiable constraint the system resolves by hiding the view, or
        // something else -- rather than continuing to infer the mechanism
        // from symptoms alone. Reverted to a manually-assigned frame,
        // computed in `viewDidLayoutSubviews`, exactly as before either
        // attempt. See KNOWN-12 for the full history.
        suggestionBar = SuggestionBarView(theme: theme)
        suggestionBar.delegate = self
        view.addSubview(suggestionBar)

        loadSuggestionEngine()
        loadClassifier()
        loadLengthBaseline()
        loadScoreBaseline()

        // The height constraint itself is installed on the first real layout
        // pass of the first appearance, via `installOrRefreshHeightConstraint()`
        // — not here — see that method's doc comment for why.
    }

    /// Kill switch retained from the 2026-08-06/07 diagnostic pass — non-nil
    /// pins every requested height to a literal constant instead of computing
    /// it from content, useful again if a future regression needs to isolate
    /// "wrong value" from "mechanism broken" the way it did then. `nil` is
    /// the normal, shipped state: compute from content.
    private static let diagnosticFixedHeight: CGFloat? = nil

    /// 2026-08-09 (KNOWN-12): `false` is the shipped state (no effect — see
    /// `effectiveDiagnosticHeight()`). `true` tests a specific, well-evidenced
    /// external hypothesis directly: real research (this file, "state-based
    /// errors" pass) found three independent real keyboard-extension projects
    /// converging on "iOS transiently remembers/reapplies a keyboard's PRIOR
    /// appearance's height rather than always deriving fresh from what's
    /// currently declared" — `lime-ime/limeime`'s own probe-verified account
    /// ("iOS sizes the attaching view from its own memory... regardless of
    /// the declared constraint"), `getdictus/dictus-ios#137` (cross-confirmed
    /// in two more real shipping keyboards, Wispr Flow and Super Whisper —
    /// "inherits a stale inputView size from a previous... keyboard"), and
    /// `yuryu/ipa-keyboard-ios#203`, a live, still-open, independently-run
    /// investigation of this same bug class proposing the identical untested
    /// test this toggle implements. Alternating between two widely-separated
    /// requested heights each appearance turns "0% match, cause unknown" into
    /// a decisive, three-way falsifiable result: does the wrong value
    /// correlate with *this* appearance's request (rules the theory out),
    /// with the *previous* appearance's request (confirms it directly), or
    /// with neither (consistent with the window-height-match finding instead
    /// — an external cause uncorrelated with anything this extension ever
    /// declared, this or previously).
    private static let useAlternatingHeightTest = false

    /// Resolves to `diagnosticFixedHeight` unless `useAlternatingHeightTest`
    /// is on, in which case it alternates 300/700 by `appearanceGeneration`
    /// parity — two values far enough apart that "matches this appearance"
    /// and "matches the previous appearance" can never be confused with each
    /// other or with ordinary measurement noise.
    private func effectiveDiagnosticHeight() -> CGFloat? {
        guard Self.useAlternatingHeightTest else { return Self.diagnosticFixedHeight }
        return appearanceGeneration % 2 == 0 ? 300 : 700
    }

    /// Kill switch retained from the same diagnostic pass — `false` skips
    /// installing any explicit height constraint on `view`, relying purely on
    /// system default sizing. `true` is the normal, shipped state.
    private static let installCustomHeightConstraint = true

    /// 2026-08-08 (KNOWN-12): single-variable experiment lever, added after
    /// external research (docs/KNOWN-ISSUES.md KNOWN-12, "external research"
    /// entry) found an open-source keyboard (lime-ime/limeime) that
    /// probe-verified `999` losing a real race against iOS's own `.required`
    /// `UIView-Encapsulated-Layout-Height` constraint during live geometry
    /// changes, and moved to `.required` as the fix. A second, smaller
    /// open-source keyboard (RANGER-ALT823650/qwen3asrOnIpad) uses `999` — the
    /// same value Aura ships today — but with no evidence it was ever tested
    /// against the same scenarios, so this is a live disagreement between two
    /// real codebases, not a settled answer either way.
    ///
    /// `999` is the normal, shipped value (matches `installOrRefreshHeightConstraint`'s
    /// original reasoning: lose a transient tie against iOS's required
    /// constraint deterministically, rather than fight it). Flip to `.required`
    /// for exactly one on-device test of KNOWN-12's dismiss/reopen growth
    /// before considering anything more invasive (see KNOWN-ISSUES.md's
    /// "Recommended next experiment"). Revert to `999` if this is inconclusive
    /// or makes things worse — do not leave `.required` shipped without a
    /// positive on-device result: the 2026-08-07 rewrite immediately below
    /// chose `999` specifically because `getdictus/dictus-ios` found a
    /// same-priority `.required` constraint on our side *ties* with iOS's own
    /// `.required` `UIView-Encapsulated-Layout-Height` constraint (broken
    /// arbitrarily) rather than losing cleanly — that reasoning was never
    /// itself tested on Aura's device, which is exactly why this lever exists
    /// now instead of just changing the literal.
    private static let heightConstraintPriority = UILayoutPriority(999)

    /// 2026-08-08 (KNOWN-12): second, structurally different experiment lever
    /// from the same research pass — `false` is the normal, shipped state
    /// (today's strip-by-attribute-and-reinstall mechanism in
    /// `installOrRefreshHeightConstraint`, gated by `heightConstraintPriority`
    /// above). `true` switches to a different technique entirely, found in
    /// `rileytestut/Clip` (a real shipping app, source read directly via
    /// `gh api`): rather than picking a priority for *our* constraint and
    /// hoping it beats or ties the system's own `UIView-Encapsulated-Layout-
    /// Height` constraint, first demote every existing vertical constraint on
    /// `view` (including the system's) to `.defaultHigh`, then install ours
    /// at `.required` — so there is never a tie or a race to lose, only ever
    /// one `.required` constraint in play at a time. Done once, inside
    /// `updateViewConstraints()` (Apple's own lifecycle hook for exactly this,
    /// not `viewDidLoad`/`viewWillAppear`/`viewDidLayoutSubviews`, which is
    /// what every other technique tried in this file uses) — see
    /// `demoteThenInstallHeightConstraintIfNeeded()`. These two levers are
    /// mutually exclusive; only one may be `true`-relevant at a time, enforced
    /// by the guards in `viewDidLayoutSubviews` and `updateViewConstraints()`.
    /// Flip for exactly one on-device test; revert if inconclusive or worse.
    private static let useDemoteThenInstallTechnique = false

    /// 2026-08-09 (KNOWN-12): third experiment lever, lowest-confidence of the
    /// three — real evidence on this one is genuinely mixed, not just untested.
    ///
    /// 2026-12-07: this lever was **never wired**. The flag existed and its
    /// documentation described what flipping it would do, but no code read it,
    /// so any past experiment that flipped it changed nothing and any
    /// conclusion drawn from one was a conclusion about an inert constant.
    /// It is now applied in `viewWillAppear` (never `viewDidLoad` — reading
    /// `self.inputView` that early measurably worsened KNOWN-12, see
    /// `viewDidLoad`'s note), still `false` by default so landing this changes
    /// no behaviour. It is the lever the cold-launch shortfall most directly
    /// implicates: the host sizes the container from its own memory on a cold
    /// app's first input session, and `allowsSelfSizing` is the property that
    /// asks it to derive that size from the input view instead.
    /// `self.inputView` is a real `UIInputView`, which is the only object type
    /// `allowsSelfSizing` exists on.
    ///
    /// 2026-12-08: this comment used to say the input view is "distinct from
    /// `self.view`". On iOS 27 it is **the same object** — `self.inputView ===
    /// self.view`, measured on device by rendering both identities on screen
    /// (gh#276). That is why levers aimed at "the input view" changed nothing:
    /// they constrained the view the height chain already constrains. The host's
    /// container is outside this hierarchy entirely. `rileytestut/Clip` ships `self.inputView?.allowsSelfSizing = true`
    /// with no reported issue. `lime-ime/limeime` tried the identical call and
    /// found it actively harmful — "no effect on rotation, and it added a
    /// show-time height overshoot (keyboard momentarily reported 772 pt)".
    /// Apple DTS (per LimeIME's research, not independently re-verified here)
    /// says the property is documented for input *accessory* views, not
    /// keyboards. `false` is the shipped default — this line does nothing
    /// today. If flipped, it only ever sets a property on the object iOS
    /// already provides; it does not touch `view`'s constraint graph and is
    /// fully independent of `heightConstraintPriority`/
    /// `useDemoteThenInstallTechnique` above, so it is safe to combine with
    /// either — though testing it alone first, given LimeIME's concrete
    /// negative result, is the more informative order.
    private static let useInputViewAllowsSelfSizing = false

    /// Experiment lever (2026-12-08, gh#276), OFF by default.
    ///
    /// The host gives the first appearance after a cold app launch 216 pt and
    /// later appearances 242 pt, and it does not re-measure (measured on device;
    /// see `docs/fixes/height-diagnosis.md`). The suggestion band is 21.7 pt and
    /// the caps are 220.7 pt, so a 216 pt container cannot hold both at their
    /// designed sizes.
    ///
    /// This lever keeps the BAND at its full 21.7 pt — the founder's ask, that
    /// the suggestion bar have a consistent height — and fits the grid into what
    /// is left by giving up padding, then row spacing. Caps never shrink: their
    /// frames must stay stock-coincident for the hosting layer's forwarding map
    /// (#219). The keyboard therefore looks complete and slightly tighter in a
    /// short session, instead of losing the top of the band.
    private static let useFitKeyboardToContainer = true

    /// 2026-08-09 (KNOWN-12): `true` is the shipped attempt at the fix the
    /// 2026-08-09 window-height finding precisely implicates — see
    /// `installRootViewPositionConstraintsIfNeeded`'s doc comment for the
    /// full mechanism. Every prior constraint-based experiment in this file
    /// touched `view` or one of its subviews' *height*; none touched `view`'s
    /// own `translatesAutoresizingMaskIntoConstraints`, which is what
    /// actually ties `view` to its (externally, wrongly sized) superview in
    /// the first place — confirmed by the 2026-08-09 diagnostics showing
    /// `view.bounds.height` matches its window's height on 100% of samples,
    /// regardless of what this file requests.
    ///
    /// Flip to `false` to instantly revert to the previous behavior (`view`
    /// fully TAMIC, stretching to match its superview) if this causes any
    /// regression on-device — this file's established practice for every
    /// KNOWN-12 experiment lever. Test single-variable: dismiss/reopen
    /// repeatedly, check touch registration on **every** key first (the
    /// 2026-08-06 attempt at a related-but-incomplete version of this — TAMIC
    /// off with no replacement top/leading/trailing constraints — broke
    /// exactly that), then check whether the growing gap is gone or has moved
    /// outside `view` entirely (the expected, still-acceptable outcome if the
    /// window itself is still oversized: a gap belonging to the host's own
    /// `_UISizeTrackingView`, not to anything in this view hierarchy).
    /// 2026-08-14 (KNOWN-12): flipped to `false` alongside
    /// `useSystemHeightOffsetTrick`. See that flag's note for the counted-test
    /// evidence. Deliberately NOT single-variable: both levers exist to move
    /// `view` away from the frame the host gave it, and the new evidence
    /// indicts that whole class of behaviour rather than either instance, so
    /// the informative test is the null hypothesis — sit exactly where the
    /// system puts us and see whether touches stop falling through to the host.
    /// If drops vanish, the cosmetic regression that follows is a price worth
    /// paying and the right fix is to change what we ASK for, not where we move
    /// to after the fact.
    ///
    /// 2026-08-14, second thought, same day: back to `true` — but as part of a
    /// COHERENT trio this time, not alone. Flipping only this lever off left
    /// `useContentDrivenHeightChain`'s required-priority height claim running
    /// without the superview pins its own doc comment declares it requires.
    /// The externally-researched verdict (KeyboardKit 9.x source, Apple's
    /// keyboard docs, SO 26569476 et al.) is that the defensible posture is
    /// pin-all-edges-and-claim-nothing: this lever supplies the pins,
    /// `useCooperativeContainerFill` suppresses every height constraint, and
    /// the chain lever below is now off. TAMIC off with edge pins is not one
    /// of the height hacks — it is the ordinary Auto Layout attachment every
    /// working keyboard uses.
    private static let useRootViewPositionFix = true

    /// 2026-08-09 (KNOWN-12): seventh experiment lever, and the first
    /// genuinely *structural* one — every prior lever changed how Aura
    /// fights for control of `view.heightAnchor` (timing, priority,
    /// strip-and-reinstall vs demote-then-install); this one stops fighting
    /// for it at all. Motivated by a source-level architecture study of
    /// `KeyboardKit` (the dominant open-source keyboard framework), done in
    /// response to the founder's "think about how every different
    /// custom/non-Apple keyboard is built" request: KeyboardKit's
    /// `KeyboardHostingController.add(to:)` never installs a competing
    /// height constraint on its root view at all — it pins all four edges
    /// (leading/trailing/top/bottom) to its container at required priority,
    /// so the container's height, whatever it is, simply *wins*, always, by
    /// construction. There is no race to lose because no claim is ever
    /// made. When the OS gives it a wrong-sized container (the same
    /// underlying platform behavior this section has already proven Aura
    /// hits), the observable failure is purely cosmetic — KeyboardKit's own
    /// SwiftUI content is shaped to a hand-tuned target height and simply
    /// clips or leaves blank space, never a structural lockup, because
    /// nothing in its code depends on *winning* control of the height
    /// anchor to remain interactive.
    ///
    /// A broader ecosystem survey done alongside this (see KNOWN-ISSUES.md)
    /// found most *other* hand-rolled keyboards use Aura's own pattern
    /// (explicit height constraint on `view`) without reporting Aura's
    /// specific worst-case severity either — so pattern choice alone may
    /// not fully explain why Aura specifically reaches a full lockup where
    /// others only see a cosmetic flash. That honest caveat doesn't
    /// diminish the motivation here: going fully passive removes an entire
    /// category of failure (a lost priority race, a self-healing loop, an
    /// unsatisfied/ambiguous local constraint graph) that cannot possibly
    /// contribute to the lockup if it no longer exists, regardless of
    /// whether it was ever the actual cause.
    ///
    /// `true` is shipped for this round's test. When on:
    /// `installRootViewPositionConstraintsIfNeeded()` pins all four edges
    /// (adds the top pin the bottom-anchor fix deliberately omitted) instead
    /// of three, and `installOrRefreshHeightConstraint()` never installs a
    /// competing height constraint on `view` at all — `view.bounds.height`
    /// becomes entirely derived from its (possibly still-oversized)
    /// superview, exactly like KeyboardKit's root view. This should not
    /// change the *visible* result versus the current shipped fix:
    /// `keyboardView`/`suggestionBar`/`reflectCard` are already clamped to
    /// their own preferred heights and bottom-anchored inside `view` with a
    /// transparent gap above (the 2026-08-09 root-view-position fix), so an
    /// oversized `view` should look identical to today's oversized
    /// superview-with-correctly-sized-`view`-inside-it. What it tests is
    /// narrower and more specific: does removing Aura's own competing claim
    /// on the height anchor change whether the keyboard ever becomes
    /// functionally stuck, independent of whether the container's reported
    /// size itself changes (it is not expected to — that remains
    /// host-controlled regardless of what `view` does locally). Flip to
    /// `false` and revert if inconclusive or worse, per this file's
    /// established practice.
    ///
    /// 2026-08-11 (KNOWN-12, arm B): superseded while the chain lever is on —
    /// when `useContentDrivenHeightChain` (below) is `true`, it takes
    /// precedence over this toggle's top pin (the pin is not installed; the
    /// arm-B hypothesis is that this exact pin is what starves the host's
    /// correction path of a signal) and over
    /// `installOrRefreshHeightConstraint` entirely, so this toggle's branch
    /// in that method is never reached. With the chain lever `false`, this
    /// toggle behaves exactly as documented above, unchanged.
    private static let useCooperativeContainerFill = true

    /// 2026-08-11 (KNOWN-12, arm B): eighth experiment lever, and the first
    /// motivated by *numeric on-device evidence* rather than an external
    /// codebase. The 2026-08-11 arm-B capture showed the host's keyboard-
    /// height memory ratcheting +~195pt on every third-party-keyboard
    /// attach — and, decisively, that the host *corrects* (settles back)
    /// within ~30ms for a stock-template keyboard but never once for Aura.
    /// Hypothesis: the host's correction path keys on the extension's view
    /// hierarchy producing a definite, content-driven fitting size / a
    /// post-attach resize edge. Aura's live config (`useRootViewPositionFix`
    /// + `useCooperativeContainerFill`) pins `view` to all four superview
    /// edges, so its fitting size simply mirrors whatever oversized
    /// container the host hands it — no correction signal, ever, by
    /// construction.
    ///
    /// When `true`, `view`'s height is derivable ONLY from an internal,
    /// bottom-up constraint chain, never from its container:
    ///   • root `view`: TAMIC off with bottom/leading/trailing pinned to the
    ///     superview (`useRootViewPositionFix`'s arrangement) — but NO top
    ///     pin (this lever takes precedence over
    ///     `useCooperativeContainerFill`'s top pin, see that toggle) and NO
    ///     height constraint on `view` at all:
    ///     `installOrRefreshHeightConstraint` routes straight to
    ///     `updateContentDrivenHeightConstants()`, and
    ///     `viewDidLayoutSubviews`'s deferred-install and self-healing
    ///     branches are skipped entirely.
    ///   • `keyboardView`: TAMIC off, leading/trailing/bottom pinned to
    ///     `view`, height = a once-created constraint whose constant comes
    ///     only from `keyboardView.preferredHeight(forWidth:)`, with the
    ///     width read from the superview (falling back to
    ///     `UIScreen.main.bounds.width`) — never from any vertical bounds.
    ///     Both historical TAMIC attempts (docs/KNOWN-ISSUES.md, ~996-1174)
    ///     died on a self-referential clamp (`min(view.bounds.height - top,
    ///     preferredHeight)` — `view`'s own height read back into a
    ///     constraint that feeds `view`'s height); this mode never reads
    ///     `view`/superview/window *vertical* bounds into any constant,
    ///     anywhere, which is the load-bearing difference.
    ///   • top band: `suggestionBar` converted to constraints — leading/
    ///     trailing to `view` with the same safe-area side inset the manual
    ///     code applied, bottom = `keyboardView.top`, height = the same
    ///     38-68pt clamp `SuggestionBarView.preferredHeight()` already
    ///     computes from its own font metrics — and `view.top` pinned to
    ///     the top of the topmost visible band element, so top-band height
    ///     + keyboard height fully determines `view`'s height.
    ///     `reflectCard` IS part of the top band in the existing design
    ///     (`viewDidLayoutSubviews` swaps it in for the bar, hides the bar,
    ///     and sizes it content-driven via `preferredHeight(forWidth:)` /
    ///     `sizeThatFits` — it does not overlay), so it gets the same
    ///     treatment: its height constant comes from `sizeThatFits` at the
    ///     chain's width, and while it is presented `view.top` follows the
    ///     card (with the manual code's 8pt margins) instead of the bar.
    ///
    /// Mechanics kept deliberately ratchet-safe: every constraint object is
    /// created exactly once (per controller instance; per card instance for
    /// the card's five, since each `presentReflectCard()` builds a fresh
    /// `ReflectCardView`) and afterwards only ever mutated via `.constant`,
    /// from exactly the places content actually changes — safe-area change,
    /// width change, Dynamic Type change, reflect-card show/hide. Never
    /// stripped and reinstalled. The one exception to "never touch
    /// `.isActive` again" is the bar's `view.top` link, which is parked
    /// while a card is presented and reactivated on hide: both band
    /// elements exist in the hierarchy at once and a hidden view still
    /// participates in Auto Layout, so leaving both `view.top` links active
    /// would over-determine `view.top`. It is the same once-created object
    /// across every swap. Both `view.top` links sit at 999 — this file's
    /// established lose-transient-ties-deterministically priority — so a
    /// transient system `UIView-Encapsulated-Layout-Height` constraint
    /// appearing on `view` mid-transition degrades to today's cosmetic
    /// gap-above-the-band instead of an arbitrary break inside the chain.
    ///
    /// `true` is shipped for this experiment build. With it `false`, every
    /// path above is byte-for-byte today's behavior (cooperative fill,
    /// manual frames, `installOrRefreshHeightConstraint`, teardown
    /// frame-zeroing — all unchanged). Requires `useRootViewPositionFix ==
    /// true`: that lever supplies the bottom/leading/trailing superview
    /// pins this chain hangs from. Flip to `false` and revert if
    /// inconclusive or worse, per this file's established practice.
    /// 2026-08-14 (KNOWN-12): stays `true`, and the day's whiplash is worth
    /// recording. External research argued for the KeyboardKit posture
    /// (pin four edges, claim nothing) and against `.required`, and this flag
    /// was briefly flipped off on that basis — until the 2026-08-11 on-device
    /// record was re-read: with this chain, every attach settles to content
    /// height in ~30ms and the host's per-attach ratchet stops accumulating;
    /// with the cooperative-fill posture, the ratchet accumulated without
    /// bound until the keyboard locked up (the original KNOWN-12). Research
    /// generalization does not outrank an on-device measurement of this exact
    /// codebase. The `.required` objection also does not apply here: with
    /// `useRootViewPositionFix` supplying TAMIC-off edge pins and no top pin,
    /// the graph is fully determined and the device logs show ZERO
    /// unsatisfiable-constraint reports. The one variable deliberately
    /// changed for the next build is `useSystemHeightOffsetTrick` -> false.
    private static let useContentDrivenHeightChain = true

    /// 2026-08-09 (KNOWN-12): the lever the 2026-08-09 window-height finding
    /// newly and precisely implicates, and the one thing no attempt in this
    /// file's history has actually tried — see KNOWN-ISSUES.md KNOWN-12,
    /// "the one lever this newly and precisely implicates, not yet tried on
    /// the root view specifically". `view`'s default
    /// `translatesAutoresizingMaskIntoConstraints = true` synthesizes a
    /// very-high-priority, invisible-to-introspection height (and width/
    /// position) tie to `view.superview` — the host-mediated, private-XPC-
    /// controlled window this whole investigation has shown is sized
    /// independently of anything this class ever requests. That tie is very
    /// plausibly why `heightConstraint` (whatever priority it's given) has
    /// never mattered: it was never competing on equal terms with an ordinary
    /// constraint, it was losing to an autoresizing-mask-derived one that
    /// isn't even visible in `view.constraints`.
    ///
    /// The fix: disable TAMIC and replace it with an explicit bottom/leading/
    /// trailing pin to the superview — **deliberately never a top pin**,
    /// since a top+bottom pin would just reintroduce the exact stretch-to-
    /// fill behavior this exists to remove. Bottom, not top: this file's own
    /// screenshot evidence (KNOWN-ISSUES.md KNOWN-12, 2026-08-09 "direct
    /// visual confirmation") already established the window grows by
    /// extending its *top* edge further up the screen while its *bottom*
    /// edge stays pinned to the screen's own bottom — the first, top-pinned
    /// version of this fix floated `view` wherever the window's (moved-up)
    /// top edge happened to be, leaving a large dead gray zone between the
    /// correctly-sized keyboard and the actual bottom of the screen
    /// (confirmed on-device via founder screenshots; see that same doc entry
    /// for the correction). With `view` pinned to the superview's bottom
    /// instead, `view`'s height is decided solely by `heightConstraint`
    /// (`installOrRefreshHeightConstraint`), and any excess space the window
    /// still has ends up *above* `view` — the superview's own space, outside
    /// this process's view hierarchy, and (per the already-shipped
    /// transparency mitigation research) already known to render as a
    /// harmless system-owned backdrop rather than anything this file paints
    /// — while the keyboard itself stays docked to the screen's bottom edge,
    /// exactly where `keyboardView`'s own existing bottom-anchoring inside
    /// `view` already expects it to be.
    ///
    /// Timing is the other half of why this hasn't been tried correctly
    /// before: `logSuperviewTiming` proved `view.superview` is `nil` in
    /// `viewDidLoad`, every time this file has ever measured it (3/3, then
    /// 7/7) — pinning to a superview that doesn't exist yet is very plausibly
    /// why the 2026-08-06 attempt at a related change left `view`
    /// un-positioned and broke touch-input registration. `view.superview` is
    /// confirmed present by `viewWillAppear`, every time measured, so that is
    /// where this installs instead — never `viewDidLoad`.
    private func installRootViewPositionConstraintsIfNeeded() {
        guard Self.useRootViewPositionFix else { return }
        guard let superview = view.superview else {
            log.debug("[height] rootViewPosition: skipped (no superview yet)")
            return
        }
        guard superview !== rootViewPositionSuperview else { return }

        NSLayoutConstraint.deactivate(rootViewPositionConstraints)
        view.translatesAutoresizingMaskIntoConstraints = false
        var constraints = [
            view.bottomAnchor.constraint(equalTo: superview.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: superview.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: superview.trailingAnchor)
        ]
        // 2026-08-09 (KNOWN-12): `useCooperativeContainerFill`'s one
        // structural addition — see that toggle's doc comment. The top pin
        // is what makes `view`'s height entirely derived from its
        // superview rather than needing a competing explicit height
        // constraint to fully resolve its frame.
        // 2026-08-11 (KNOWN-12, arm B): `useContentDrivenHeightChain` takes
        // precedence — its whole hypothesis is that this exact top pin makes
        // `view`'s fitting size mirror the oversized container and starves
        // the host's correction path of a signal, so in that mode the top
        // edge is left to the internal chain instead.
        if Self.useCooperativeContainerFill && !Self.useContentDrivenHeightChain {
            constraints.append(view.topAnchor.constraint(equalTo: superview.topAnchor))
        }
        NSLayoutConstraint.activate(constraints)
        rootViewPositionConstraints = constraints
        rootViewPositionSuperview = superview
        log.debug("[height] rootViewPosition: installed")
    }

    /// 2026-08-09 (KNOWN-12): fifth experiment lever — external research
    /// (`docs/KNOWN-ISSUES.md` KNOWN-12, "let's continue all available
    /// attempts" pass) found a community fix on Apple Developer Forums
    /// thread 799003 for a related, milder variant of this bug: the poster
    /// traced their launch-time flicker to iOS's own transient
    /// `"UIView-Encapsulated-Layout-Height"` constraint settling at a
    /// device-dependent offset (~228pt in their case) above their real
    /// target, and pre-compensated by setting their own constraint to
    /// `target - systemOffset` before the view's first draw
    /// (`viewIsAppearing`, iOS 17+ — this file's deployment target is 17.0,
    /// so no availability guard is needed), then correcting to the true
    /// `target` once `viewDidAppear` fires.
    ///
    /// `false` is the shipped default. Given this file's own
    /// `useAlternatingHeightTest` result (0/984 correlation between ANY
    /// requested height and the actual rendered size — see that toggle's
    /// doc comment), this is expected to do nothing for the confirmed-
    /// unbounded worst case: if the rendered size doesn't respond to a 400pt
    /// swing in the declared value, it is very unlikely to respond to a
    /// ~228pt offset pre-compensation either. It is being tried anyway,
    /// once, single-variable, because it is cheap, mechanical, previously
    /// untried in this exact form, and the founder asked to exhaust every
    /// available attempt before filing Apple Feedback — a negative result
    /// here is real, useful evidence for that filing, not wasted effort.
    /// Flip to `false` and revert if inconclusive or worse, per this file's
    /// established practice for every KNOWN-12 experiment lever.
    ///
    /// 2026-08-09, reverted to `false` after one on-device round: the trick
    /// never actually engaged (`readSystemHeightConstraintConstant()` found
    /// no system constraint before install, 5/5 appearances) because it is
    /// structurally incompatible with this file's own deferred-install
    /// timing — see `viewIsAppearing`'s doc comment for the full account,
    /// including a real regression the first implementation attempt
    /// introduced and has since been fixed. Void result, not a negative
    /// one: this technique cannot be cleanly tested in this codebase
    /// without undoing a different, already-proven-necessary fix.
    /// 2026-08-14 (KNOWN-12): flipped to `false`. A counted device test finally
    /// measured the denominator this investigation never had: of 40 deliberate
    /// presses, only 18 reached this process, and system logs show every one of
    /// the missing 22 was delivered to the HOST APP (MobileNotes) instead. Our
    /// `hitTest` was never called for them, so the routing decision happens
    /// before this process sees anything. That is only possible if the region
    /// the host forwards to us does not cover where we draw the keys — and this
    /// trick, together with `useRootViewPositionFix`, is precisely what moves
    /// our content away from where the system placed it. Both go off together:
    /// the question is no longer which one wins the height race, it is whether
    /// fighting for the height at all is what puts the keys outside the
    /// forwardable region.
    private static let useSystemHeightOffsetTrick = false

    /// 2026-08-09 (KNOWN-12): sixth experiment lever, prepared alongside the
    /// offset trick but NOT run at the same time — this file's established
    /// practice is single-variable testing, one lever per on-device round.
    /// `false` until the offset trick above has a result.
    ///
    /// Modeled on `vkehfdl1/ios-moaki` PR #4 (GitHub, merged, reported fixed
    /// with no regressions since — the closest *reported-fixed* symptom
    /// match found in the entire "let's continue all available attempts"
    /// research pass: "keyboard got super large after switching app to
    /// background and revisit to foreground"). Their fix re-asserted the
    /// height constraint's `.constant`/`.isActive` unconditionally on every
    /// single appearance, not just the first install — subtly different
    /// from this file's existing self-healing reinstall
    /// (`viewDidLayoutSubviews`), which only reacts when it *detects* a
    /// second height-attribute constraint has appeared. This tests the
    /// unconditional version directly: reassert once more at
    /// `viewDidAppear`, after the presentation transition completes,
    /// regardless of whether self-healing ever fired during it.
    ///
    /// Important caveat, recorded so it isn't lost: none of ios-moaki's own
    /// diagnosis went through anything close to this investigation's rigor
    /// (no ARC weak-reference identity check, no `hostingHandle
    /// .rootLayerFrame` reading, no alternating-height falsifier) — it is
    /// very plausible their actual bug was a self-inflicted, code-level
    /// issue that merely *looked like* the platform bug, of exactly the
    /// kind this codebase already found and fixed in itself once before
    /// (the TAMIC-related `keyboardView`/`suggestionBar` issues). This is
    /// being tried anyway, single-variable, because it's cheap and the
    /// founder asked to exhaust every available attempt before filing.
    ///
    /// 2026-08-09: flipped to `true` now that the offset trick above has a
    /// (void) result and has been reverted — this file's established
    /// single-variable practice, one lever live per on-device round.
    ///
    /// 2026-08-09, reverted to `false` after one on-device round: fired
    /// correctly on 3/3 appearances (unlike the offset trick, this one had
    /// no timing precondition to fail on), and made no measurable
    /// difference — all 208 continuous samples across all 3 appearances
    /// still read `600-900` / `"at or above full screen height"`, identical
    /// to every capture before it, including appearance 1's very first
    /// sample. A clean negative result, exactly as the toggle's own doc
    /// comment predicted going in.
    private static let useUnconditionalReassertOnAppear = false

    /// 2026-08-11 (KNOWN-12): master kill switch for every diagnostic
    /// *instrument* in this file — see finding F3 of the 2026-08-11
    /// re-evaluation. The investigation has already proven that merely
    /// *reading* hosting-adjacent private state can perturb the bug under
    /// test (the read-only `self.inputView` access in `viewDidLoad`
    /// measurably worsened KNOWN-12 — see that reverted block's comment),
    /// and the 100ms KVC reads of `_UIHostedWindow.hostingHandle
    /// .rootLayerFrame` are in the same hosting-adjacent class, so none of
    /// this file's instruments can be assumed observer-neutral anymore.
    /// Flipping this to `false` branches out every KNOWN-12 diagnostic
    /// instrument at once — the `frameMonitor` timer (including all of its
    /// hypothesis checks and its 100ms `hostingHandle` KVC sampling), every
    /// `hostingHandle`/window KVC read (`readHostingHandleHeight`/
    /// `logHostingHandleFrame`), the window-identity weak-reference check
    /// (`logHostedWindowIdentityAcrossAppearances`), the window class check
    /// (`logHostedWindowClassName`), superview timing logging
    /// (`logSuperviewTiming`), the NSISEngine existence check
    /// (`logNSISEngineTraceAvailability`), and the settled-height
    /// vs-previous-appearance comparison in `viewWillDisappear` — so a
    /// device build can test KNOWN-12 with ZERO observer-effect risk.
    ///
    /// Deliberately NOT gated by this switch, because they change (or
    /// protect) real behavior rather than observe it: the root-view position
    /// fix (`useRootViewPositionFix`), the cooperative container fill
    /// (`useCooperativeContainerFill`), `safeDocumentIdentifier()` (a crash
    /// fix, not a diagnostic), all constraint install/teardown logic, and
    /// the static lifecycle markers (`"[height] lifecycle: ..."` — plain
    /// string logs that read no view/window state, kept so a control-build
    /// capture can still be aligned appearance by appearance).
    ///
    /// `true` is the normal, shipped state: current behavior unchanged,
    /// every instrument live. Flip to `false` for exactly the
    /// observer-effect control build; revert after, per this file's
    /// established single-variable practice.
    private static let enableKnown12Diagnostics = false

    /// Reads whichever height-attribute constraint on `view` is NOT Aura's
    /// own (matched by absence of the `"aura.heightConstraint"` identifier,
    /// not by guessing Apple's private identifier string, which this file
    /// has never confirmed directly) — the same transient system constraint
    /// `installOrRefreshHeightConstraint` strips on every install. Returns
    /// `nil` if none is present. Must be called *before* this appearance's
    /// own constraint is installed/reinstalled, since installation strips
    /// every height-attribute constraint including this one.
    private func readSystemHeightConstraintConstant() -> CGFloat? {
        view.constraints
            .first { $0.firstAttribute == .height && $0.identifier != "aura.heightConstraint" }
            .map { $0.constant }
    }

    /// 2026-08-07 rewrite (KNOWN-12). Real, shipped fix converged on from
    /// three independent sources during that day's research: Apple Developer
    /// Forums thread 738465 (this project's own exact symptom — "the OS
    /// gives me a rectangle that starts slightly higher each time"), a
    /// merged PR in `getdictus/dictus-ios`, and this project's own two
    /// disproven 2026-08-06 attempts (overwrite the system's
    /// `"UIView-Encapsulated-Layout-Height"` constraint's `.constant`, then
    /// deactivate it) — both failed because iOS keeps recreating/reactivating
    /// that constraint on its own, independent of anything this class does.
    ///
    /// This version differs from both disproven attempts in three ways:
    ///   1. It strips constraints **by attribute** (`firstAttribute ==
    ///      .height`), not by identifier — so it removes the system's own
    ///      constraint too, not just an out-of-date instance of ours, then
    ///      installs exactly one fresh constraint from scratch. Never
    ///      mutates an existing constraint's `.constant` in place, which is
    ///      the specific thing that lost the overwrite race on 2026-08-06.
    ///   2. The fresh constraint's priority is `999`, not `.required`.
    ///      `getdictus/dictus-ios` confirmed on-device that iOS installs its
    ///      own encapsulated height constraint at `.required` (1000) during
    ///      the show transition — a `.required` constraint on our side ties
    ///      with it instead of losing cleanly, and Auto Layout resolves a tie
    ///      by breaking one arbitrarily. `999` loses that specific transient
    ///      tie deterministically, then wins every pass afterward once the
    ///      caller has stripped the system's constraint away.
    ///   3. Callers defer the *first* install of each appearance by one
    ///      run-loop turn past the first real layout pass (see
    ///      `viewDidLayoutSubviews`), rather than installing synchronously in
    ///      `viewWillAppear` — installing before iOS's own first pass is
    ///      exactly what put our 2026-08-06 attempts on the losing side of
    ///      the priority-1000 transient constraint in the first place.
    private func installOrRefreshHeightConstraint() {
        // 2026-08-09 (KNOWN-12): see `activeControllerToken`'s doc comment —
        // a stale instance from an overlapping previous appearance must never
        // mutate height state again once a newer instance has taken over.
        guard isActiveController else {
            log.debug("[height] installHeightConstraint: skipped (stale instance)")
            return
        }
        // 2026-08-11 (KNOWN-12, arm B): `useContentDrivenHeightChain` takes
        // precedence over everything below — in that mode nothing may ever
        // install a height constraint on `view`, including the cooperative-
        // fill baseline bookkeeping. This method's existing call sites
        // (safe-area change, reflect-card show/hide, the deferred install —
        // though `viewDidLayoutSubviews` skips scheduling that one entirely
        // in chain mode) are exactly the set of places content actually
        // changes, so they route to the chain's constant refresh instead.
        if Self.useContentDrivenHeightChain {
            updateContentDrivenHeightConstants()
            log.debug("[height] installHeightConstraint: routed to content-driven chain")
            return
        }
        // 2026-08-08 (KNOWN-12): single dispatch point so every one of this
        // method's several call sites automatically routes to whichever
        // experiment lever is active, without needing each call site edited
        // individually — see `useDemoteThenInstallTechnique`'s doc comment.
        // `updateViewConstraints()` (triggered here via
        // `setNeedsUpdateConstraints()`) handles first install; every
        // subsequent call here just refreshes the constant.
        if Self.useDemoteThenInstallTechnique {
            if heightConstraint == nil {
                view.setNeedsUpdateConstraints()
            } else {
                updateDemoteThenInstallHeightConstraint()
            }
            return
        }
        // 2026-08-09 (KNOWN-12): `useCooperativeContainerFill` — see that
        // toggle's doc comment. Never installs a competing height
        // constraint on `view` at all; `frameMonitor` still needs a
        // baseline to compare against, same as the diagnostic-off branch
        // just below, so this shares that computation without sharing the
        // install.
        if Self.useCooperativeContainerFill {
            let width = view.bounds.width > 0 ? view.bounds.width : UIScreen.main.bounds.width
            lastRequestedHeight = effectiveDiagnosticHeight()
                ?? (topBandHeight(forWidth: width) + keyboardView.preferredHeight(forWidth: width))
            log.debug("[height] installHeightConstraint: skipped (cooperative fill)")
            return
        }
        guard Self.installCustomHeightConstraint else {
            // frameMonitor still needs a sensible baseline to compare
            // against, even with no constraint of ours in play.
            let width = view.bounds.width > 0 ? view.bounds.width : UIScreen.main.bounds.width
            lastRequestedHeight = effectiveDiagnosticHeight()
                ?? (topBandHeight(forWidth: width) + keyboardView.preferredHeight(forWidth: width))
            log.debug("[height] installHeightConstraint: skipped (diagnostic)")
            return
        }
        guard keyboardView != nil, view.bounds.width > 0 else { return }

        for constraint in view.constraints where constraint.firstAttribute == .height {
            view.removeConstraint(constraint)
        }
        let width = view.bounds.width
        let target = effectiveDiagnosticHeight()
            ?? (topBandHeight(forWidth: width) + keyboardView.preferredHeight(forWidth: width))
        let constraint = view.heightAnchor.constraint(equalToConstant: target)
        constraint.priority = Self.heightConstraintPriority
        constraint.identifier = "aura.heightConstraint"
        constraint.isActive = true
        heightConstraint = constraint
        lastRequestedHeight = target
        log.debug("[height] installHeightConstraint: installed")
    }

    /// 2026-08-11 (KNOWN-12, arm B): builds `useContentDrivenHeightChain`'s
    /// internal constraint chain, exactly once per controller instance — see
    /// that toggle's doc comment for the structure and the evidence. The
    /// card-side constraints are NOT built here; each fresh `ReflectCardView`
    /// gets its own in `presentReflectCard()`. No superview dependency (every
    /// item is `view` or one of its subviews), so this is safe from
    /// `viewWillAppear` and idempotently backstopped from
    /// `viewDidLayoutSubviews`.
    private func installContentDrivenHeightChainIfNeeded() {
        guard Self.useContentDrivenHeightChain else { return }
        guard contentDrivenKeyboardHeightConstraint == nil else { return }
        guard keyboardView != nil, suggestionBar != nil else { return }

        keyboardView.translatesAutoresizingMaskIntoConstraints = false
        suggestionBar.translatesAutoresizingMaskIntoConstraints = false

        let superviewWidth = view.superview?.bounds.width ?? 0
        let width = superviewWidth > 0 ? superviewWidth : UIScreen.main.bounds.width
        let sideInset = max(view.safeAreaInsets.left, view.safeAreaInsets.right)

        let keyboardHeight = keyboardView.heightAnchor.constraint(
            equalToConstant: keyboardView.preferredHeight(forWidth: width))
        keyboardHeight.identifier = "aura.contentChain.keyboardHeight"
        let barHeight = suggestionBar.heightAnchor.constraint(
            equalToConstant: suggestionBar.preferredHeight())
        barHeight.identifier = "aura.contentChain.barHeight"
        let barLeading = suggestionBar.leadingAnchor.constraint(
            equalTo: view.leadingAnchor, constant: sideInset)
        let barTrailing = suggestionBar.trailingAnchor.constraint(
            equalTo: view.trailingAnchor, constant: -sideInset)
        // The chain's top link. 999, not `.required` — see the toggle's doc
        // comment: a transient system height constraint on `view` must lose
        // against this one deterministically, not force an arbitrary break
        // somewhere inside the chain.
        let viewTopToBar = suggestionBar.topAnchor.constraint(equalTo: view.topAnchor)
        viewTopToBar.priority = UILayoutPriority(999)

        // ARM B of the delivery fight (working-keyboard invariant: granted
        // window == visible content). A REQUIRED height on the root view —
        // the arrangement tasty-imitation-keyboard ships at priority 1000.
        // The historical reason to stay at 999 (a tie against the system's
        // UIView-Encapsulated-Layout-Height) was believed documented-removed
        // for new-SDK builds via iOS 26 release note 157208725 — but that
        // note, read in full on 2026-08-14, is scoped to UISearchController
        // presentation under UIKit "Known Issues" and says nothing about
        // input views. The premise for .required here was FALSE. If the window
        // settles to this height, the 486/258 anomaly — the last structural
        // difference from every keyboard that receives every touch — is gone.
        let viewHeight = view.heightAnchor.constraint(
            equalToConstant: barHeight.constant + keyboardHeight.constant)
        viewHeight.identifier = "aura.armB.viewHeight"
        viewHeight.priority = .required

        NSLayoutConstraint.activate([
            viewHeight,
            keyboardView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyboardView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            keyboardView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            keyboardHeight,
            barLeading,
            barTrailing,
            suggestionBar.bottomAnchor.constraint(equalTo: keyboardView.topAnchor),
            barHeight,
            viewTopToBar
        ])
        contentDrivenKeyboardHeightConstraint = keyboardHeight
        contentDrivenBarHeightConstraint = barHeight
        contentDrivenBarLeadingConstraint = barLeading
        contentDrivenBarTrailingConstraint = barTrailing
        contentDrivenViewTopToBarConstraint = viewTopToBar
        contentDrivenViewHeightConstraint = viewHeight
        lastRequestedHeight = barHeight.constant + keyboardHeight.constant
        log.debug("[height] contentDrivenChain: installed")
    }

    private var contentDrivenViewHeightConstraint: NSLayoutConstraint?

    /// The iOS 26 height-settle protocol ("offset trick", Apple Dev Forums
    /// 799003 — a COMMUNITY post in that thread, not DTS: what DTS actually
    /// confirmed there, 2026-08-14 re-read, is only that the launch resize
    /// flash is unavoidable and to file feedback; the community recipe also
    /// uses priority 999, not .required): the system pins the root view with a
    /// hidden `UIView-Encapsulated-Layout-Height` constraint and only accepts
    /// a height change AFTER first draw. Protocol: in `viewIsAppearing` read
    /// the system constraint's constant and set our height to
    /// `target − systemDefault` (the shim); in `viewDidAppear` set it to the
    /// real target — the registered change makes the window settle to content,
    /// the invariant every working keyboard satisfies. The reasoned delivery
    /// mechanism: an unsettled window leaves the window-server-side hit-test
    /// region misaligned with key geometry, culling boundary touches upstream
    /// (docs/research/gboard-extension-internals.md).
    private var offsetTrickPending = false


    /// 2026-08-11 (KNOWN-12, arm B): the chain's ONLY mutation path — every
    /// constant recomputed from content (`preferredHeight` /
    /// `sizeThatFits`-derived) and environment (safe-area *side* insets),
    /// then written via `.constant` only when it actually changed, so a
    /// no-change call never dirties layout. Reached from exactly the places
    /// content actually changes: the existing
    /// `installOrRefreshHeightConstraint` call sites (safe-area change,
    /// reflect-card show/hide), `viewDidLayoutSubviews`'s idempotent
    /// per-pass refresh (which is what catches width changes and the
    /// one-pass-late safe-area propagation into `keyboardView`), and
    /// `handleTraitChange`'s Dynamic Type branch. NEVER reads any
    /// vertical bounds of `view`/superview/window — the self-referential
    /// read that killed both historical TAMIC attempts (docs/KNOWN-ISSUES.md
    /// ~996-1174). Width reads only.
    private func updateContentDrivenHeightConstants() {
        guard Self.useContentDrivenHeightChain else { return }
        guard contentDrivenKeyboardHeightConstraint != nil,
              keyboardView != nil, suggestionBar != nil else { return }

        let superviewWidth = view.superview?.bounds.width ?? 0
        let width = superviewWidth > 0 ? superviewWidth : UIScreen.main.bounds.width
        let sideInset = max(view.safeAreaInsets.left, view.safeAreaInsets.right)

        var wroteAnyConstant = false
        // The design height, with any previous fit cleared: every decision below
        // compares against this, so a fit can never feed back into itself.
        keyboardView.heightBudget = nil
        let keyboardTarget = keyboardView.preferredHeight(forWidth: width)
        wroteAnyConstant = setChainConstant(contentDrivenKeyboardHeightConstraint, to: keyboardTarget) || wroteAnyConstant
        let barTarget = suggestionBar.preferredHeight()
        wroteAnyConstant = setChainConstant(contentDrivenBarHeightConstraint, to: barTarget) || wroteAnyConstant
        wroteAnyConstant = setChainConstant(contentDrivenBarLeadingConstraint, to: sideInset) || wroteAnyConstant
        wroteAnyConstant = setChainConstant(contentDrivenBarTrailingConstraint, to: -sideInset) || wroteAnyConstant

        // WHATEVER IS CURRENTLY OCCUPYING THE BAND ABOVE THE KEYS. The bar
        // normally; the reflect card while one is up, and the card is several
        // times taller. This has to be computed BEFORE the view's height is
        // written, which is the bug that made the card unreadable:
        //
        // the height was written first, always as `bar + keyboard`, and the
        // card's contribution was computed afterwards into `topBandTarget` and
        // then used only for a diagnostic. So the root view stayed REQUIRED at
        // the height of a 45pt bar — a bar that is hidden while a card is up —
        // while the chain simultaneously demanded 8 + card + 8 + keyboard.
        // Auto Layout resolved that by breaking the one link in the chain that
        // is not required, `viewTopToCard` at 999. The card then hung from its
        // bottom anchor alone, grew upward out of the view's bounds, and was
        // clipped to whatever sliver fit above the keys — which is exactly what
        // it looked like on the device: keys in their normal place, a band of
        // cut-off card above them. Deterministic, every single time, no race.
        var cardTarget: CGFloat?
        if let card = reflectCard, card.superview != nil {
            // Same width arithmetic the manual layout used — the card's own
            // 8pt margin plus the safe-area side inset, both horizontal.
            let cardInset = 8 + sideInset
            let cardHeight = card.preferredHeight(forWidth: max(0, width - 2 * cardInset))
            wroteAnyConstant = setChainConstant(contentDrivenCardHeightConstraint, to: cardHeight) || wroteAnyConstant
            wroteAnyConstant = setChainConstant(contentDrivenCardLeadingConstraint, to: cardInset) || wroteAnyConstant
            wroteAnyConstant = setChainConstant(contentDrivenCardTrailingConstraint, to: -cardInset) || wroteAnyConstant
            cardTarget = cardHeight
        }

        // The root view is exactly its content: the band plus the keys. One
        // expression, used both for the constraint the layout obeys and for the
        // diagnostic below, so the two can no longer disagree about how tall
        // this keyboard is supposed to be. The arithmetic itself lives in
        // `KeyboardBandHeight`, where a Linux test can hold it.
        let contentHeight = KeyboardBandHeight.contentHeight(
            bar: barTarget, card: cardTarget, keyboard: keyboardTarget)

        // A container shorter than the content: keep the BAND whole and fit the
        // grid into the rest, so the suggestion bar has the same height on
        // every appearance and nothing is clipped. See
        // `useFitKeyboardToContainer`.
        //
        // The comparison is against the NATURAL content — with any previous fit
        // cleared first — and never against our own last answer. That is the
        // difference between a stable rule and a loop: fitted to 216, our own
        // request becomes 216, so a rule that compared the container with the
        // *fitted* height would conclude the container is no longer short, drop
        // the fit, ask for 242 again, and start over — which is exactly the
        // flicker and the bar-sitting-on-the-keys the founder saw on the
        // 2026-12-08 build.
        var finalContentHeight = contentHeight
        if Self.useFitKeyboardToContainer {
            let containerHeight = view.superview?.bounds.height ?? 0
            if containerHeight > 0, containerHeight < contentHeight - 0.5 {
                let bandHeight = KeyboardBandHeight.band(bar: barTarget, card: cardTarget)
                let gridBudget = containerHeight - bandHeight
                if gridBudget > 0 {
                    keyboardView.heightBudget = gridBudget
                    let fittedGrid = keyboardView.preferredHeight(forWidth: width)
                    if abs(fittedGrid - keyboardTarget) > 0.01 {
                        wroteAnyConstant = setChainConstant(contentDrivenKeyboardHeightConstraint,
                                                            to: fittedGrid) || wroteAnyConstant
                    }
                    finalContentHeight = bandHeight + fittedGrid
                    log.debug("[height] fitToContainer")
                }
            }
        }

        // While the iOS 26 offset trick holds its pre-first-draw shim, the
        // per-pass refresh must not clobber it (see `offsetTrickPending`).
        if !offsetTrickPending {
            wroteAnyConstant = setChainConstant(contentDrivenViewHeightConstraint,
                                                to: finalContentHeight) || wroteAnyConstant
        }
        lastRequestedHeight = effectiveDiagnosticHeight() ?? contentHeight
        // Logged only when a constant genuinely moved, so a capture shows
        // real content changes rather than one line per layout pass.
        if wroteAnyConstant {
            log.debug("[height] contentDrivenChain: constants refreshed")
        }
    }

    /// Idempotent `.constant` write for the chain — sub-half-point deltas are
    /// measurement noise, not content changes, and must not dirty layout.
    /// Returns whether it actually wrote.
    @discardableResult
    private func setChainConstant(_ constraint: NSLayoutConstraint?, to target: CGFloat) -> Bool {
        guard let constraint, abs(constraint.constant - target) > 0.5 else { return false }
        constraint.constant = target
        return true
    }

    /// 2026-08-08 (KNOWN-12) — see `useDemoteThenInstallTechnique`'s doc
    /// comment for the full reasoning; this is `rileytestut/Clip`'s technique
    /// ported as closely as this codebase's structure allows. Only called
    /// when that toggle is `true`; `installOrRefreshHeightConstraint` and this
    /// method never both run.
    ///
    /// Deliberately mirrors Clip's shape rather than reusing this file's own
    /// strip-by-attribute-and-reinstall pattern: the whole point of this
    /// technique is to demote every pre-existing vertical constraint
    /// (including the system's) exactly once, then install ours at
    /// `.required` and never touch either again except this constraint's own
    /// `.constant` — repeatedly stripping and reinstalling (as
    /// `installOrRefreshHeightConstraint` does) would re-create the exact tie
    /// this technique exists to avoid, on every reinstall.
    private func demoteThenInstallHeightConstraintIfNeeded() {
        guard heightConstraint == nil else { return }
        guard keyboardView != nil, view.bounds.width > 0 else { return }

        for constraint in view.constraintsAffectingLayout(for: .vertical) {
            constraint.priority = .defaultHigh
        }
        let width = view.bounds.width
        let target = effectiveDiagnosticHeight()
            ?? (topBandHeight(forWidth: width) + keyboardView.preferredHeight(forWidth: width))
        let constraint = view.heightAnchor.constraint(equalToConstant: target)
        constraint.identifier = "aura.heightConstraint"
        constraint.isActive = true
        heightConstraint = constraint
        lastRequestedHeight = target
        log.debug("[height] demoteThenInstall: installed")
    }

    /// Companion to `demoteThenInstallHeightConstraintIfNeeded()` — once the
    /// constraint exists, every subsequent pass only ever updates its
    /// `.constant`, matching Clip's `viewWillLayoutSubviews` exactly (a cheap
    /// write to an existing constraint, not a strip/reinstall).
    private func updateDemoteThenInstallHeightConstraint() {
        guard let constraint = heightConstraint, view.bounds.width > 0 else { return }
        let width = view.bounds.width
        let target = effectiveDiagnosticHeight()
            ?? (topBandHeight(forWidth: width) + keyboardView.preferredHeight(forWidth: width))
        if abs(constraint.constant - target) > 0.5 {
            constraint.constant = target
            lastRequestedHeight = target
            log.debug("[height] demoteThenInstall: constant updated")
        }
    }

    override func updateViewConstraints() {
        super.updateViewConstraints()
        guard Self.useDemoteThenInstallTechnique, isActiveController else { return }
        demoteThenInstallHeightConstraintIfNeeded()
    }

    /// Fast-tap delivery fix, part three: formally ask the system to defer its
    /// bottom-edge gestures over the keyboard so the gesture gate has less
    /// claim on key-area touches (community keyboard-extension recipe — see
    /// `neutralizeForeignRecognizerDelays`). The home indicator stays usable:
    /// deferral means the first swipe shows the indicator, a second activates.
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .bottom }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        log.debug("[height] lifecycle: viewWillAppear")
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        neutralizeForeignRecognizerDelays()
        logSuperviewTiming(at: "viewWillAppear")
        logHostedWindowClassName()
        logHostedWindowIdentityAcrossAppearances()
        installRootViewPositionConstraintsIfNeeded()
        // 2026-08-11 (KNOWN-12, arm B): the internal chain has no superview
        // dependency, but installing it here — immediately after the root
        // view's own TAMIC-off position pins — keeps the window in which
        // `view` is TAMIC-on with an active internal chain as small as
        // possible. Idempotent; `viewDidLayoutSubviews` backstops it.
        installContentDrivenHeightChainIfNeeded()
        // Experiment lever, inert unless the flag is flipped: ask the host to
        // size its container from this input view rather than from its own
        // remembered default. See `useInputViewAllowsSelfSizing` — the flag was
        // dead code until 2026-12-07. Deliberately here and not in
        // `viewDidLoad`: reading `self.inputView` that early is a documented
        // hazard in this file (KNOWN-12, 2026-08-09).
        if Self.useInputViewAllowsSelfSizing {
            inputView?.allowsSelfSizing = true
        }

        // 2026-08-09 (KNOWN-12): freeze before this appearance's own request
        // overwrites it — see `previousAppearanceRequestedHeight`'s doc
        // comment and `useAlternatingHeightTest`'s.
        Self.previousAppearanceRequestedHeight = Self.lastRequestedHeightStatic

        // 2026-08-09 (KNOWN-12): set first, before anything else this method
        // does — see `activeControllerToken`'s doc comment. This instance
        // becomes "the" active one the moment its own appearance starts; any
        // other instance still alive from an overlapping previous appearance
        // is immediately demoted and its own height-mutation entry points
        // become no-ops from this point on.
        Self.activeControllerToken = ObjectIdentifier(self)

        // Snapshot capabilities once per appearance. The user cannot toggle
        // Full Access without leaving for Settings, which tears this down.
        capabilities = FullAccessGate.capabilities(for: self)
        configureForCapabilities()

        // Unconditional, every appearance — §0.1 S3 measures authorship "since
        // the field gained focus", and nothing typed into the previous field
        // may survive into this one.
        resetForNewField()
        documentIdentifier = safeDocumentIdentifier()

        readHostFieldTraits()
        refreshTheme()
        resetModeFromDocument()
        rebuildLayout()

        // `resetForNewField()` above empties the suggestion bar, and the only
        // thing that refills it is a document sync. Until 2026-12-07 nothing
        // here asked for one: the appearance relied on the host sending
        // `textDidChange`/`selectionDidChange` afterwards. When the engine
        // finished loading *before* this reset — which is exactly what happens
        // on a cold app launch against an already-warm keyboard extension,
        // because the lexicon and model are process-cached — the load
        // completion's own `scheduleDocumentSync()` had come and gone, the bar
        // was emptied by the reset, and nothing repopulated it until the next
        // keystroke. That is "the suggestions did not show up at all when I
        // first opened the app" (founder report, 2026-12-07, on the
        // `allowsSelfSizing` experiment build; the race is independent of that
        // lever). One coalesced sync per appearance costs nothing and removes
        // the window by construction.
        scheduleDocumentSync()

        // The real constraint install is deferred to the first real layout
        // pass (see `viewDidLayoutSubviews`) — see
        // `installOrRefreshHeightConstraint`'s doc comment for why. In
        // diagnostic-off mode there's no constraint work to defer, so run it
        // now purely to keep `frameMonitor`'s baseline current from the
        // start of the appearance.
        hasInstalledHeightConstraintThisAppearance = false
        appearanceGeneration += 1
        if !Self.installCustomHeightConstraint {
            installOrRefreshHeightConstraint()
        }

        // 2026-08-09 (KNOWN-12): moved here from `viewDidAppear`, per an
        // adversarial re-read of this whole investigation's methodology.
        // `viewDidAppear` fires only *after* UIKit's presentation transition
        // animation completes — but every external source this investigation
        // has found describes the common platform bug as a **sub-second**
        // flicker (Apple Developer Forums 813579 measured it at well under
        // 400ms; KeyboardKit's maintainer describes the same transient-then-
        // settle shape). Starting the monitor from `viewDidAppear` means it
        // was structurally unable to ever observe that window — every "0
        // matches, always diverged" result to date could have been measuring
        // *after* the point where the height (if Aura's behavior is really no
        // different from the common platform hiccup) had already settled
        // correctly and then, separately, drifted wrong again — or it could
        // never have been correct even in that earlier window. Starting from
        // `viewWillAppear` instead is the only way to actually distinguish
        // those two possibilities rather than continuing to assume the
        // second.
        startFrameMonitor()
    }

    /// 2026-08-09 (KNOWN-12): the `viewIsAppearing`/`viewDidAppear` half of
    /// `useSystemHeightOffsetTrick` — see that toggle's doc comment for the
    /// full reasoning. `viewIsAppearing` (iOS 17+) is Apple's own documented
    /// point at which the view has accurate, final-for-this-pass geometry
    /// but has not yet been drawn on screen — the exact moment thread
    /// 799003's community fix presets its pre-compensated value at.
    ///
    /// 2026-08-09, corrected same day: the first version of this method
    /// force-installed `heightConstraint` here (`if heightConstraint == nil
    /// { installOrRefreshHeightConstraint() }`) if it didn't already exist,
    /// in order to have something to read the system offset against. That
    /// directly contradicts this file's own established, hard-won finding —
    /// see `installOrRefreshHeightConstraint`'s own doc comment — that
    /// installing before iOS's first real layout pass loses a priority race
    /// against iOS's own `.required` transient constraint, which is exactly
    /// why every other call site defers. On-device, this fired on every
    /// single appearance (`heightConstraint` is always nil this early —
    /// this file's own established timing has never installed it before
    /// `viewDidLayoutSubviews`), meaning the "trick" silently reintroduced a
    /// known-bad early-install on every appearance while never actually
    /// finding a system constraint to subtract (it logged "system
    /// constraint not found before install" 5/5 times) — a real regression
    /// risk for zero test value. Fixed: no longer force-installs. If
    /// `heightConstraint` doesn't exist yet, the trick is skipped this
    /// appearance rather than forcing one into existence early. In
    /// practice, given the deferred-install timing never has a constraint
    /// this early, this technique is structurally incompatible with Aura's
    /// own already-proven-necessary install timing — properly testing it
    /// would require undoing that fix, which is a worse trade than the
    /// technique is worth given it's independently expected to fail anyway
    /// (see the toggle's own doc comment). `useSystemHeightOffsetTrick` is
    /// reverted to `false` alongside this fix — see KNOWN-ISSUES.md for the
    /// full account.
    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        log.debug("[height] lifecycle: viewIsAppearing")
        guard Self.useSystemHeightOffsetTrick, isActiveController else { return }

        guard let constraint = heightConstraint ?? contentDrivenViewHeightConstraint else {
            log.notice("[height] offsetTrick: no height constraint to adjust")
            return
        }
        // Read the system's transient constraint BEFORE any install/
        // refresh of our own — `installOrRefreshHeightConstraint` strips
        // every height-attribute constraint on `view`, including this one.
        guard let systemOffset = readSystemHeightConstraintConstant() else {
            log.notice("[height] offsetTrick: system constraint not found before install")
            return
        }
        constraint.constant -= systemOffset
        offsetTrickPending = true
        log.notice("[height] offsetTrick: preset to target minus system offset")
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        log.debug("[height] lifecycle: viewDidAppear")

        // Memory, UNCONDITIONALLY, because memory has nothing to do with
        // flagging. The first version of this logged only from `sampleOnce`,
        // which needs Full Access and content analysis and a long enough
        // message — so a keyboard with any of those off reported nothing at
        // all, and silence read identically to "the keyboard never ran". It
        // cost a device test to discover that.
        //
        // Twice: once now, and once after the lexicon and language model have
        // finished loading in the background, because the second is the figure
        // an embedding model would actually have to fit beside.
        noteMemoryBucket(stage: .onAppear)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            self?.noteMemoryBucket(stage: .settled)
        }

        // gh#256 SPIKE (diagnostic build only — remove the flag when the
        // spike reports). Once per process, a few seconds after the keyboard
        // settles, run the Foundation Models probe and stream its counters
        // into the suggestion bar. Synthetic corpus only; see
        // FoundationModelsSpike.swift. Typing overwrites the bar — the test
        // protocol is "open the keyboard, do not type, photograph the bar".
        #if canImport(FoundationModels)
        if Self.runFoundationModelsSpike, !Self.foundationModelsSpikeLaunched,
           #available(iOS 26.0, *) {
            Self.foundationModelsSpikeLaunched = true
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                await FoundationModelsSpike.run { line in
                    self?.suggestionBar.setSuggestions([Suggestion(text: line, kind: .literal)])
                }
                self?.noteMemoryBucket(stage: .settled)   // footprint after the batch
            }
        }
        #else
        // gh#256, build-2 probe: this branch compiling at all — on an Xcode 26
        // toolchain whose SDK certainly CONTAINS the framework — means the
        // module cannot be imported in an app-extension target, which answers
        // the spike's core question at compile time. Constant string, in both
        // the binary (strings-greppable) and the syslog.
        if Self.runFoundationModelsSpike, !Self.foundationModelsSpikeLaunched {
            Self.foundationModelsSpikeLaunched = true
            log.notice("[fmspike] canImport(FoundationModels) is FALSE in the keyboard target")
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                self?.suggestionBar.setSuggestions(
                    [Suggestion(text: "FM2 no-import-in-extension", kind: .literal)])
            }
        }
        #endif

        // 2026-08-09 (KNOWN-12): the correction half of
        // `useSystemHeightOffsetTrick` — thread 799003's fix corrects to the
        // true target here, once the presentation transition has completed
        // and the pre-compensation from `viewIsAppearing` has done whatever
        // it was going to do to the first-drawn frame.
        if Self.useSystemHeightOffsetTrick, isActiveController,
           let constraint = heightConstraint ?? contentDrivenViewHeightConstraint {
            constraint.constant = lastRequestedHeight
            offsetTrickPending = false
            log.notice("[height] offsetTrick: corrected to true target")
        }

        // 2026-08-09 (KNOWN-12): `useUnconditionalReassertOnAppear` — see
        // that toggle's doc comment. Mutually exclusive with the offset
        // trick above in practice (only one lever is ever `true` at a time)
        // but not written as a hard `else` — both read `heightConstraint`
        // independently and there is no harm if a future round ever wants
        // both active together.
        if Self.useUnconditionalReassertOnAppear, isActiveController, let constraint = heightConstraint {
            constraint.constant = lastRequestedHeight
            constraint.isActive = true
            log.debug("[height] unconditionalReassert: reasserted on viewDidAppear")
        }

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
        neutralizeForeignRecognizerDelays()
    }

    /// Part two of the fast-tap delivery fix (part one: `KeyboardView.
    /// gestureRecognizerShouldBegin` veto). The system's host window carries
    /// recognizers with `delaysTouchesBegan = true` — the withholding that
    /// swallowed fast taps outright (docs/research/touch-delivery-loss.md; the
    /// community keyboard-extension recipe, Apple forums 128501/654645, ships
    /// exactly this). Turning the delay/cancel flags off on FOREIGN recognizers
    /// means touches deliver to the keys immediately instead of after the
    /// gate's deliberation — removing both the loss path and the latency it
    /// added. Public properties, re-applied each appearance in case the system
    /// rebuilds its wrapper.
    private func neutralizeForeignRecognizerDelays() {
        var node: UIView? = view
        while let current = node {
            for recognizer in current.gestureRecognizers ?? [] {
                if recognizer.delaysTouchesBegan { recognizer.delaysTouchesBegan = false }
                if recognizer.delaysTouchesEnded { recognizer.delaysTouchesEnded = false }
                if recognizer.cancelsTouchesInView { recognizer.cancelsTouchesInView = false }
            }
            node = current.superview
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        log.debug("[height] lifecycle: viewWillDisappear")

        // TEMP DIAGNOSTIC (2026-08-07 follow-up) — see
        // `lastAppearanceSettledHeight`'s doc comment. Deliberately here, not
        // in `teardownForDismissal()`: that method also runs from
        // `viewDidDisappear` as a belt-and-braces backup, and logging this
        // comparison from both call sites was comparing the settled height
        // against itself milliseconds later on the second call, which is why
        // an earlier capture showed a suspicious run of "unchanged" results.
        // `viewWillDisappear` fires exactly once per real dismissal in normal
        // operation, which this comparison needs.
        if Self.enableKnown12Diagnostics {
            let settledHeight = view.bounds.height
            if let previous = Self.lastAppearanceSettledHeight {
                let delta = settledHeight - previous
                switch delta {
                case ..<(-150): log.debug("[height] vs previous appearance: decreased, large")
                case ..<(-1): log.debug("[height] vs previous appearance: decreased, small")
                case (-1)...1: log.debug("[height] vs previous appearance: unchanged")
                case 1...150: log.debug("[height] vs previous appearance: increased, small")
                default: log.debug("[height] vs previous appearance: increased, large")
                }
            } else {
                log.debug("[height] vs previous appearance: first appearance, no baseline")
            }
            Self.lastAppearanceSettledHeight = settledHeight

            // 2026-08-09 (KNOWN-12): same call site, same reasoning — once
            // per real dismissal, reading the settled state right before it
            // tears down. See `logHostingHandleFrame`'s doc comment.
            logHostingHandleFrame()
        }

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
        // TEMP DIAGNOSTIC (KNOWN-12 follow-up, 2026-08-07). Compared against
        // "[height] lifecycle: viewDidLoad" counts in the same capture, this
        // directly tests the leaked-instance hypothesis from that day's
        // research (a real, shipped app's bug where old controller instances
        // were never deallocated across appearances, each independently
        // fighting over the same constraint): if `deinit` fires once for
        // every `viewDidLoad`, instances are not leaking. If `viewDidLoad`
        // outnumbers `deinit`, they are.
        log.debug("[height] lifecycle: deinit")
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
        // 2026-08-11 (KNOWN-12): the timer body is pure observation — every
        // branch only logs; nothing downstream consumes anything it computes
        // — so branching the whole monitor out is behavior-neutral. See
        // `enableKnown12Diagnostics`.
        guard Self.enableKnown12Diagnostics else { return }
        frameMonitorTimer?.invalidate()
        frameMonitorTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self else { return }
            let diff = self.view.bounds.height - self.lastRequestedHeight
            // TEMP DIAGNOSTIC (KNOWN-12 follow-up) — magnitude buckets, not
            // the value itself (PG008 still applies — every branch below is a
            // static string literal, never an interpolation of `diff` or any
            // other runtime value). A plain yes/no divergence flag can't
            // distinguish "jumped once, holding at a wrong-but-stable height"
            // from "still climbing tick over tick". Which bucket fires
            // *changing* across consecutive ticks answers that without ever
            // naming the actual number.
            //
            // 2026-08-09: narrowed from 6 buckets to 20, 25pt-wide from 0-500
            // then a final catch-all — the last several captures landed
            // almost entirely in one coarse "150...400" bucket, which can't
            // distinguish "consistently ~160pt off" from "consistently
            // ~390pt off" or anything in between. This resolution is
            // specifically to find out whether the settled-wrong value is
            // itself consistent (same 25pt bucket every appearance — would
            // suggest a fixed, discoverable offset, e.g. matching some other
            // UI element's height almost exactly) or genuinely varies.
            switch diff {
            case ..<(-150): self.log.debug("[height] frameMonitor: far shorter than requested")
            case ..<(-1): self.log.debug("[height] frameMonitor: shorter than requested")
            case (-1)...1: self.log.debug("[height] frameMonitor: matches")
            case 1..<25: self.log.debug("[height] frameMonitor: +1-25")
            case 25..<50: self.log.debug("[height] frameMonitor: +25-50")
            case 50..<75: self.log.debug("[height] frameMonitor: +50-75")
            case 75..<100: self.log.debug("[height] frameMonitor: +75-100")
            case 100..<125: self.log.debug("[height] frameMonitor: +100-125")
            case 125..<150: self.log.debug("[height] frameMonitor: +125-150")
            case 150..<175: self.log.debug("[height] frameMonitor: +150-175")
            case 175..<200: self.log.debug("[height] frameMonitor: +175-200")
            case 200..<225: self.log.debug("[height] frameMonitor: +200-225")
            case 225..<250: self.log.debug("[height] frameMonitor: +225-250")
            case 250..<275: self.log.debug("[height] frameMonitor: +250-275")
            case 275..<300: self.log.debug("[height] frameMonitor: +275-300")
            case 300..<325: self.log.debug("[height] frameMonitor: +300-325")
            case 325..<350: self.log.debug("[height] frameMonitor: +325-350")
            case 350..<375: self.log.debug("[height] frameMonitor: +350-375")
            case 375..<400: self.log.debug("[height] frameMonitor: +375-400")
            case 400..<425: self.log.debug("[height] frameMonitor: +400-425")
            case 425..<450: self.log.debug("[height] frameMonitor: +425-450")
            case 450..<475: self.log.debug("[height] frameMonitor: +450-475")
            case 475..<500: self.log.debug("[height] frameMonitor: +475-500")
            default: self.log.debug("[height] frameMonitor: +500 or more")
            }

            // 2026-08-09 (KNOWN-12) — targeted hypothesis checks, not generic
            // buckets: is the actual rendered height suspiciously close to
            // something specific and nameable, rather than just "wrong by
            // some amount"? Each branch tests one named hypothesis and logs
            // only whether it held, never a number (PG008). If any of these
            // fires consistently across appearances, that's a specific,
            // discoverable mechanism, not a diffuse "iOS ignores us."
            let screenHeight = UIScreen.main.bounds.height
            let actual = self.view.bounds.height
            let requested = self.lastRequestedHeight
            if abs(actual - screenHeight) <= 2 {
                self.log.debug("[height] hypothesis: matches full screen height")
            }
            if requested > 0, abs(actual - requested * 2) <= 5 {
                self.log.debug("[height] hypothesis: matches 2x requested height")
            }
            if requested > 0, abs(actual - screenHeight + requested) <= 5 {
                self.log.debug("[height] hypothesis: matches (screen - requested)")
            }
            if let window = self.view.window, abs(actual - window.bounds.height) <= 2 {
                self.log.debug("[height] hypothesis: matches own window height")
            }
            // 2026-08-09 (KNOWN-12) — see `useAlternatingHeightTest`'s doc
            // comment. Only meaningful (and only logged) when that toggle is
            // on, since with it off, consecutive appearances often request
            // similar values anyway and a "match" here would be noise, not
            // signal. `previous` is a real, frozen number from this same
            // process, not a guess.
            if Self.useAlternatingHeightTest, let previous = Self.previousAppearanceRequestedHeight {
                if abs(actual - previous) <= 5 {
                    self.log.debug("[height] hypothesis: matches PREVIOUS appearance's requested height")
                } else if requested > 0, abs(actual - requested) <= 5 {
                    self.log.debug("[height] hypothesis: matches THIS appearance's requested height")
                } else {
                    self.log.debug("[height] hypothesis: matches neither this nor previous request")
                }
            }

            // 2026-08-09 (KNOWN-12) — since the actual rendered height is now
            // proven independent of anything this extension declares, the
            // next question is whether it matches a value *iOS itself*
            // already knows about for this device: the system keyboard's own
            // real, on-device height. Reference values are `signalapp/
            // Signal-iOS`'s real, shipped, device-specific constants
            // (`SignalUI/Views/CustomKeyboard.swift`, `estimatedKeyboardHeight()`,
            // measured on real hardware by that team) — not guessed. This
            // device is iPhone15,4, a notched, non-Plus-size iPhone, so 335 is
            // the specific expected value if this hypothesis holds; the other
            // three are included as adjacent device classes in case the
            // classification is off by one category. Each fires only its own
            // static string — PG008 compliant, no interpolation.
            if abs(actual - 208) <= 3 {
                self.log.debug("[height] hypothesis: matches system keyboard height (compact/landscape)")
            }
            if abs(actual - 260) <= 3 {
                self.log.debug("[height] hypothesis: matches system keyboard height (older non-notch)")
            }
            if abs(actual - 335) <= 3 {
                self.log.debug("[height] hypothesis: matches system keyboard height (notched, non-plus)")
            }
            if abs(actual - 345) <= 3 {
                self.log.debug("[height] hypothesis: matches system keyboard height (notched, plus)")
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

            // TEMP DIAGNOSTIC (2026-08-07 follow-up). Direct test of a new
            // hypothesis: is `view` itself silently accumulating extra
            // subviews across appearances -- e.g. a stale `keyboardView` or
            // `reflectCard` from a leaked prior instance still attached
            // somewhere reachable, or `presentReflectCard`/`hideReflectCard`
            // failing to clean up under some real-world ordering this file's
            // own review didn't catch -- rather than the container's real,
            // one-view height simply being told the wrong number by the
            // system. Exactly one `KeyboardView` should ever exist as a
            // subview of `view` for the entire life of one controller
            // instance; more than one is direct, unambiguous proof of
            // accumulation, not inference from bucketed height alone.
            let keyboardViewSubviewCount = self.view.subviews.filter { $0 is KeyboardView }.count
            switch keyboardViewSubviewCount {
            case 1: self.log.debug("[height] keyboardView subviews: exactly one")
            case 0: self.log.debug("[height] keyboardView subviews: none")
            default: self.log.debug("[height] keyboardView subviews: more than one")
            }
            switch self.view.subviews.count {
            case ..<3: self.log.debug("[height] view subview count: low")
            case 3...4: self.log.debug("[height] view subview count: normal")
            case 5...8: self.log.debug("[height] view subview count: elevated")
            default: self.log.debug("[height] view subview count: high")
            }

            // 2026-08-09 (KNOWN-12): closes a real, structural blind spot
            // found this round. `logHostingHandleFrame()` — Apple's own
            // authoritative frame value — only ever fires from
            // `viewWillDisappear`. A repro that actually reaches the
            // reported terminal state (grown to cover the whole screen,
            // undismissable) can, by definition, never trigger a clean
            // dismissal — so that one diagnostic has never once been able to
            // observe the exact moment it exists to explain, no matter how
            // many times a repro is captured. This timer already runs
            // continuously, independent of dismissal, so it is sampled here
            // too: every 100ms, for as long as the process is alive, whether
            // or not the keyboard can still be dismissed normally. Same
            // 25pt-bucket resolution as `logHostingHandleFrame` for direct
            // comparability, plus one explicit, named hypothesis check for
            // the specific claim a lockup repro is expected to confirm.
            if let hostingHandleHeight = self.readHostingHandleHeight() {
                switch hostingHandleHeight {
                case ..<200: self.log.debug("[height] frameMonitor hostingHandle: under 200")
                case 200..<300: self.log.debug("[height] frameMonitor hostingHandle: 200-300")
                case 300..<400: self.log.debug("[height] frameMonitor hostingHandle: 300-400")
                case 400..<600: self.log.debug("[height] frameMonitor hostingHandle: 400-600")
                case 600..<900: self.log.debug("[height] frameMonitor hostingHandle: 600-900")
                case 900..<1300: self.log.debug("[height] frameMonitor hostingHandle: 900-1300")
                case 1300..<1800: self.log.debug("[height] frameMonitor hostingHandle: 1300-1800")
                default: self.log.debug("[height] frameMonitor hostingHandle: 1800 or more")
                }
                if hostingHandleHeight >= screenHeight - 5 {
                    self.log.debug("[height] frameMonitor hostingHandle: at or above full screen height")
                }
            } else {
                self.log.debug("[height] frameMonitor hostingHandle: not readable")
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
        pendingAcceptedCorrection = nil
        barRevertOffer = nil
        cachedCorrection = nil
        // The next appearance's first sync belongs to a different field, so a
        // comparison against this appearance's last reading would be a false
        // "the caret jumped".
        lastSyncedPrecedingText = nil

        // 2026-08-07 (KNOWN-12): on-device evidence shows this extension's
        // controller instance is frequently *reused* across separate
        // appearances rather than recreated (far fewer `viewDidLoad` markers
        // than appearances in the same capture) — so `keyboardView`/
        // `suggestionBar`'s frames from the appearance that's ending would
        // otherwise still be sitting on those views the next time
        // `viewWillAppear` runs, before the next `viewDidLayoutSubviews` pass
        // has a chance to recompute them from the current (possibly
        // different) `view.bounds`. Zeroing them here means a reused instance
        // always starts its next appearance from a clean, known frame instead
        // of one carried over from whatever the previous appearance's
        // transition last left it at.
        //
        // 2026-08-11 (KNOWN-12, arm B): skipped in chain mode — both views
        // are constraint-managed there, so zeroing their frames would only
        // fight the engine's next pass, and the stale-frame problem this
        // zeroing solves does not exist: the chain re-derives every frame
        // from once-created constraints whose constants come from content,
        // not from whatever frame the last appearance left behind.
        if !Self.useContentDrivenHeightChain {
            keyboardView?.frame = .zero
            suggestionBar?.frame = .zero
        }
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
        pendingAcceptedCorrection = nil
        barRevertOffer = nil
        cachedCorrection = nil
        tapBuffer.removeAll()
        pendingInsertionPoint = nil
        lastSyncedPrecedingText = nil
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

    /// Load the 82k lexicon AND the 1.3 MB n-gram tables on a background queue.
    /// Both used to parse on the main thread — the lexicon in `viewDidLoad`
    /// (~300–800 ms, felt as "the keyboard takes a beat to come up") and the LM
    /// lazily inside the first space-bar press (latency audit findings #2/#3).
    /// Until the load lands, typing works with suggestions/corrections off; the
    /// first keystrokes must never wait on a parse. Sequential on one utility
    /// hop so launch isn't fighting itself for CPU.
    /// Process-wide cache of the parsed language assets. The extension process
    /// is frequently REUSED across keyboard appearances but with a fresh
    /// controller each time — reparsing ~2 MB per appearance meant ~0.8 s of
    /// degraded corrections after every focus change (the founder's "missing a
    /// beat and losing words" report). Parse once per process lifetime.
    private static var cachedAssets: (lexicon: Lexicon,
                                      model: ContextLanguageModel,
                                      predictor: NextWordPredictor?)?

    // MARK: Learned personal vocabulary (pre-flight/03 §"Learned vocabulary")

    /// The user's own words, learned on-device so autocorrect stops fighting
    /// them. Lives in THIS process's sandbox only — the host never sees typed
    /// text, so its wipe button raises a token in shared defaults instead of
    /// touching the file (see AuraWire.learnedWordsWipeRequestKey).
    private var learnedWords = LearnedWordsStore()
    private let learnedWordsQueue = DispatchQueue(label: "aura.learnedWords", qos: .utility)

    private func persistLearnedWords() {
        let snapshot = learnedWords
        learnedWordsQueue.async { LearnedWordsFile.save(snapshot) }
    }

    /// Load off the keystroke path, honour any pending host wipe, and only
    /// then expose the store to the correctors. Private to the keyboard
    /// process — the host never sees typed text (pre-flight/03 §"Learned
    /// vocabulary", AcceptedCorrections.swift header).
    private func loadLearnedWords() {
        let bundle = Bundle(for: AuraKeyboardController.self)
        learnedWordsQueue.async { [weak self] in
            let blockText = bundle.url(forResource: "lexicon-blocklist", withExtension: "txt")
                .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
            var store = LearnedWordsFile.load(
                blockedWords: LearnedWordsStore.parseBlocklist(blockText))
            let requested = (UserDefaults(suiteName: AuraWire.sharedContainerIdentifier)?
                .object(forKey: AuraWire.learnedWordsWipeRequestKey) as? NSNumber)?
                .uint64Value ?? 0
            if store.honourWipeToken(requested) {
                LearnedWordsFile.save(store)
            }
            DispatchQueue.main.async { self?.learnedWords = store }
        }
    }

    // MARK: Accepted corrections (the "autocorrect was right" record)

    /// Corrections the user kept — the durable half of the system knowing an
    /// autocorrection was correct. Same privacy class as `learnedWords`; see
    /// AcceptedCorrections.swift. The host's existing "clear learned words"
    /// wipe token clears this too (both are learning of typed text).
    private var acceptedCorrections = AcceptedCorrectionsStore()
    private let acceptedCorrectionsQueue = DispatchQueue(label: "aura.acceptedCorrections", qos: .utility)

    private func persistAcceptedCorrections() {
        let snapshot = acceptedCorrections
        acceptedCorrectionsQueue.async { AcceptedCorrectionsFile.save(snapshot) }
    }

    private func loadAcceptedCorrections() {
        let bundle = Bundle(for: AuraKeyboardController.self)
        acceptedCorrectionsQueue.async { [weak self] in
            let blockText = bundle.url(forResource: "lexicon-blocklist", withExtension: "txt")
                .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
            var store = AcceptedCorrectionsFile.load(
                blockedWords: AcceptedCorrectionsStore.parseBlocklist(blockText))
            let requested = (UserDefaults(suiteName: AuraWire.sharedContainerIdentifier)?
                .object(forKey: AuraWire.learnedWordsWipeRequestKey) as? NSNumber)?
                .uint64Value ?? 0
            if store.honourWipeToken(requested) {
                AcceptedCorrectionsFile.save(store)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.acceptedCorrections = store
                self.seedEngineAcceptedCorrections()
            }
        }
    }

    /// Reflect the durable accepted-corrections into the suggestion engine's
    /// in-memory session table, so `autocorrection(for:)` converges on the
    /// accepted form. Idempotent; safe to call any time the store or the
    /// engine is (re)assigned. Never touches the keystroke path.
    private func seedEngineAcceptedCorrections() {
        for pair in acceptedCorrections.acceptedPairs {
            suggestionEngine?.rememberAcceptedCorrection(literal: pair.literal, corrected: pair.corrected)
        }
    }

    /// Graduate a kept autocorrection: a correction that survived to the next
    /// word boundary (a space, word-ending punctuation, or a bar selection)
    /// without a revert is an ACCEPTED one — the "the autocorrect was right"
    /// signal. Writes the durable store (off the keystroke path) and the
    /// engine's session table. Idempotent; one-shot via `pendingAcceptedCorrection`.
    private func commitAcceptedCorrection() {
        guard let pending = pendingAcceptedCorrection else { return }
        pendingAcceptedCorrection = nil
        if acceptedCorrections.recordAcceptance(pending.literal, pending.corrected) {
            persistAcceptedCorrections()
        }
        suggestionEngine?.rememberAcceptedCorrection(literal: pending.literal, corrected: pending.corrected)
    }

    private func loadSuggestionEngine() {
        guard !languageAssetsLoadStarted else { return }
        languageAssetsLoadStarted = true
        loadLearnedWords()
        loadAcceptedCorrections()

        if let cached = Self.cachedAssets {
            suggestionEngine = LexiconSuggestionEngine(lexicon: cached.lexicon)
            contextLanguageModel = cached.model
            nextWordPredictor = cached.predictor
            requestLexiconFromSystem()
            seedEngineAcceptedCorrections()
            scheduleDocumentSync()
            return
        }

        let bundle = Bundle(for: AuraKeyboardController.self)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let lexicon = LexiconLoader.load(in: bundle)
            let assets = LanguageModelLoader.loadWithPredictor(in: bundle)
            DispatchQueue.main.async {
                guard let self else { return }
                // Back the model with the lexicon's ranks: the unigram table
                // holds 10k words, the lexicon 82,874, and every word in that
                // 72k gap otherwise scored the same as gibberish — which is why
                // "awsome" preferred "assume" (in the table) over "awesome"
                // (not). Rank is only ever consulted for words the model has
                // genuinely never seen.
                let model = LexiconBackedLanguageModel(base: assets.model, lexicon: lexicon)
                Self.cachedAssets = (lexicon: lexicon, model: model,
                                     predictor: assets.predictor)
                self.suggestionEngine = LexiconSuggestionEngine(lexicon: lexicon)
                self.contextLanguageModel = model
                self.nextWordPredictor = assets.predictor
                self.seedEngineAcceptedCorrections()
                if lexicon.isEmpty {
                    self.log.notice("lexicon empty — suggestions degraded, typing unaffected")
                }
                // The system lexicon absorb was deferred behind the engine.
                self.requestLexiconFromSystem()
                // The bar may have been cleared for the whole pre-load window —
                // repopulate from the current document state now.
                self.scheduleDocumentSync()
            }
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

        // The band's collapse state is per-FIELD, but it had exactly one writer:
        // `updateSuggestions`, reached only through a document sync, and
        // `resetForNewField` did not reset it. A controller reused across
        // appearances therefore carried the previous field's collapse into the
        // next one until the first keystroke — 21.7 pt of missing band, which is
        // the "top edge sits lower than usual" signature (gh#261).
        //
        // Deciding it here, where the traits that decide it are read, removes
        // that window by construction. The update below is still the authority
        // once a sync runs; this only stops the first frame disagreeing with it.
        let collapsed = !fieldTraits.permitsTextAssistance
        if suggestionBar?.isCollapsed != collapsed {
            suggestionBar?.isCollapsed = collapsed
            view.setNeedsLayout()
            if !Self.useContentDrivenHeightChain { installOrRefreshHeightConstraint() }
        }

        layoutContext.returnKeyTitle = presentation.title
        layoutContext.returnKeyIsAccent = presentation.isAccent
        layoutContext.showsDismissKey = traitCollection.userInterfaceIdiom == .pad
        layoutContext.isEmailField = (keyboardType == .emailAddress)
        layoutContext.isURLField = (keyboardType == .URL || keyboardType == .webSearch)

        modeMachine.autocapitalization =
            AutocapitalizationStyle(ProxyTraits.autocapitalizationType(of: proxy))
    }

    // The field-assistance diagnostic that lived here is gone, having done its
    // job: it identified the search fields the founder reported as missing
    // autocorrect, fixed in 6e8de8b. It logged only UIKit trait constants, never
    // text — but "logs a composed runtime string from the keyboard target" is a
    // shape the privacy guard refuses on principle rather than on contents, and
    // the principle is worth more than a diagnostic nobody needs any more.

    private func refreshTheme() {
        let style = KeyboardTheme.resolveStyle(
            userInterfaceStyle: traitCollection.userInterfaceStyle,
            keyboardAppearance: hostKeyboardAppearance
        )
        theme = KeyboardTheme.theme(for: style)
        // 2026-08-09 (KNOWN-12): see the doc comment on `view.backgroundColor
        // = .clear` in `viewDidLoad` for why this is `.clear`, not
        // `theme.keyboardBackground`, now. `keyboardView`/`suggestionBar`
        // paint their own backgrounds (below) — this call used to be the only
        // place any of the three did.
        view.backgroundColor = .clear
        keyboardView?.setTheme(theme)
        suggestionBar?.applyTheme(theme)
        reflectCard?.applyTheme(theme)
        kaomojiPanel?.applyTheme(theme)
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
            // 2026-08-11 (KNOWN-12, arm B): a Dynamic Type change moves the
            // bar's 38-68pt clamped height and the card's wrapped-text
            // height — a genuine content change. The manual layout absorbed
            // it implicitly by recomputing frames every pass; the chain's
            // constants must be told. No-op with the chain lever off.
            if Self.useContentDrivenHeightChain {
                updateContentDrivenHeightConstants()
            }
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
        installOrRefreshHeightConstraint()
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
        // 2026-08-07 (KNOWN-12): no longer touches the height constraint here.
        // This ran on *every single layout pass*, and mutating a constraint's
        // `.constant` that often, right alongside whatever iOS itself was
        // doing to its own encapsulated height constraint on the same passes,
        // is exactly the "two things writing the same property within
        // milliseconds" pattern that on-device logging caught in the two
        // disproven 2026-08-06 attempts. Real, content-driven height changes
        // now go through `installOrRefreshHeightConstraint()` from the
        // specific places content actually changes (reflect card show/hide,
        // safe-area change, the deferred first-layout-pass install below) —
        // not unconditionally, every pass, forever.
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Defensive backstop: `logSuperviewTiming` has only ever measured
        // `view.superview` present by `viewWillAppear`, never absent — this
        // is a cheap, idempotent no-op in that expected case, and a real
        // catch if some future appearance ever proves that timing wrong.
        installRootViewPositionConstraintsIfNeeded()
        guard view.bounds.width > 0 else { return }

        // 2026-08-11 (KNOWN-12, arm B): in chain mode, constraints own every
        // view this method used to frame by hand (`keyboardView`,
        // `suggestionBar`, and `reflectCard` while presented), and no height
        // constraint is ever installed on `view` — so both the deferred-
        // install/self-healing block and the manual-frame code below are
        // skipped entirely. See `useContentDrivenHeightChain`. The only work
        // left for a layout pass is the idempotent constant refresh below.
        if Self.useContentDrivenHeightChain {
            installContentDrivenHeightChainIfNeeded()
            // Idempotent refresh, not a per-pass mutation: `setChainConstant`
            // only ever writes a constant that genuinely changed, so this
            // settles instead of looping — and it is what catches the two
            // content inputs whose arrival outruns any single callback: the
            // safe-area inset propagating into `keyboardView` one pass after
            // the controller's own `viewSafeAreaInsetsDidChange`, and a
            // width change (rotation, iPad pane resize).
            updateContentDrivenHeightConstants()
            log.debug("[height] viewDidLayoutSubviews")
            return
        }

        if Self.installCustomHeightConstraint {
            if !hasInstalledHeightConstraintThisAppearance {
                hasInstalledHeightConstraintThisAppearance = true
                logSuperviewTiming(at: "viewDidLayoutSubviews")
                // Deferred one run-loop turn past this, the *first*, layout
                // pass of the appearance — see
                // `installOrRefreshHeightConstraint`'s doc comment for why
                // installing synchronously here loses a priority race against
                // iOS's own transient height constraint.
                //
                // 2026-08-09 (KNOWN-12): guarded by `appearanceGeneration` —
                // see that property's doc comment. This closure is
                // fire-and-forget and this instance is frequently reused
                // across appearances, so without this guard a fast dismiss/
                // reopen could let a stale closure from appearance N call
                // `installOrRefreshHeightConstraint()` during appearance N+1,
                // at a point uncorrelated with N+1's own transient system
                // constraint window.
                let expectedGeneration = appearanceGeneration
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.appearanceGeneration == expectedGeneration else {
                        self?.log.debug("[height] installHeightConstraint: stale closure dropped")
                        return
                    }
                    self.installOrRefreshHeightConstraint()
                }
            } else if !Self.useDemoteThenInstallTechnique
                        && view.constraints.filter({ $0.firstAttribute == .height }).count > 1 {
                // Self-healing: the system re-added its own height constraint
                // alongside ours later in this same appearance. Re-run the
                // strip-and-reinstall rather than mutating a constraint's
                // `.constant` in place on every pass — see
                // `viewWillLayoutSubviews` above for why that specific
                // pattern was removed. Not applicable under
                // `useDemoteThenInstallTechnique`: there, the system's height
                // constraint is deliberately left active (just demoted to
                // `.defaultHigh`), so more than one `.height`-attribute
                // constraint on `view` is the expected steady state, not a
                // signal to strip-and-reinstall — doing so anyway would
                // re-create the exact tie this technique exists to avoid.
                log.debug("[height] installHeightConstraint: system re-added, reinstalled")
                installOrRefreshHeightConstraint()
            }
        }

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

        // 2026-08-07 (KNOWN-12): bottom-anchored and clamped to the key
        // grid's own preferred height, not stretched to fill whatever height
        // `view.bounds` currently reports. iOS's height negotiation for
        // keyboard extensions is documented (2026-08-07 research — KeyboardKit
        // maintainer's own on-device comparison, Apple Developer Forums
        // reports) to be flaky in-flight even for shipped, well-known
        // keyboards; the working theory for why Aura's version of that same
        // platform flakiness reads as "unusable, covers the screen" while
        // Gboard's reads as "a tiny harmless sliver" is that Gboard never lets
        // its key grid stretch to fill an over-tall container the way this
        // line used to. An over-tall `view.bounds.height` now shows up as a
        // gap between the top band and the key grid — cosmetically imperfect,
        // still fully usable — instead of stretched, mispositioned keys.
        let available = max(0, view.bounds.height - top)
        let keyboardHeight = min(available, keyboardView.preferredHeight(forWidth: width))
        keyboardView.frame = CGRect(x: 0, y: view.bounds.height - keyboardHeight,
                                    width: width, height: keyboardHeight)
        // The panel stands in for the key grid, so it takes the grid's frame.
        kaomojiPanel?.frame = keyboardView.frame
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
                // A COMPLETED message is one observation of how long this
                // person's messages are. Recorded here and nowhere else:
                // sampling a half-typed one would fill the baseline with
                // prefixes of itself and teach the detector that this user
                // writes short, which is exactly backwards.
                let finished = buffer.snapshot().count
                if finished > 0 {
                    lengthBaseline.record(length: finished)
                    saveLengthBaseline()
                }
                // Message sent / field cleared: drop the text and re-arm the card.
                buffer.clear()
                nudge.reset()
                // A cleared document is a new composition, so authorship starts over.
                // Without this, characters typed into the previous message would be
                // credited against the next one — which is the direction that lets
                // pasted text through S3.
                authorship.reset()
                composeMetrics.reset()
            } else {
                buffer.replace(with: before + after)
            }
        }

        // A caret move the keyboard never saw as a keystroke leaves per-word
        // state describing the word the user was typing before they moved
        // (gh#258). `documentContextBeforeInput` is the only cheap evidence of
        // that: if what precedes the caret is no longer the previous reading
        // grown or shrunk at its end, the caret moved somewhere the document's
        // own edits cannot explain, so the trace and the decision derived from
        // it are dropped. Fail-safe in one direction only — clearing state can
        // cost a correction, never corrupt one.
        if Self.useContextCorrector,
           let previous = lastSyncedPrecedingText,
           !TextEditing.isContiguousChange(previous: previous, current: before) {
            tapBuffer.removeAll()
            cachedCorrection = nil
        }
        lastSyncedPrecedingText = before

        // A witnessed caret move ends the revert affordance (KNOWN-9). The
        // proxy cannot attribute selection changes to us or to the host, so the
        // evidence used here is the document: the text that preceded the
        // corrected word when the revert was armed must still precede the
        // caret. If it does not, the caret moved somewhere before that word and
        // a backspace is no longer an undo of it. Only that direction is
        // cleared here — the exact-position check lives in
        // `TextEditing.revertPlan(…prefixBeforeWord:)`, at the moment the
        // backspace is actually pressed, where a stale read cannot fire it.
        if let pending = pendingRevertibleCorrection,
           !before.hasPrefix(pending.prefixBeforeWord) {
            pendingRevertibleCorrection = nil
        }

        modeMachine.handle(.contextChanged(precedingText: before))
        rebuildLayout()
        updateSuggestions(precedingText: before)
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        scheduleDocumentSync()
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        // The old implementation had no hook here at all, so moving the cursor
        // left the buffer describing a document that no longer existed.
        scheduleDocumentSync()
    }

    /// One sync per runloop turn, however many delegate callbacks a single edit
    /// produces (see `documentSyncScheduled`). The async hop also moves the
    /// sync off the tail of the `insertText` call stack, so the touch event
    /// finishes — and the key highlight commits — before the buffer/suggestion
    /// work runs.
    /// TEMPORARY DIAGNOSTIC (delivery backpressure test): true = the keyboard
    /// does NOTHING per keystroke except insert the character and fire feedback
    /// — no document sync, no suggestion bar, no classifier sampling. Apple's
    /// keyboard runs in-process with the host; ours crosses a process boundary,
    /// and if our per-keystroke work back-pressures the hosted-window event
    /// pipe, rapid touches could be dropped upstream. If fast-typing delivery
    /// hits ~100% in this mode, the residual ~12% loss is OUR load and the work
    /// moves off the critical window; if not, the loss is conclusively
    /// external. Test result 2026-08-12: quiet mode delivered 125/~176 — the
    /// same loss with the process near-idle. Our load is NOT the cause.
    static let diagnosticQuietMode = false

    private func scheduleDocumentSync() {
        guard !Self.diagnosticQuietMode else { return }
        guard !documentSyncScheduled else { return }
        documentSyncScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.documentSyncScheduled = false
            self.syncFromDocument()
        }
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
        let identifier = safeDocumentIdentifier()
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
        // Any new document state invalidates whatever background pass is in
        // flight, whether or not a new one is scheduled below.
        suggestionGeneration &+= 1

        // Fields where the system keyboard shows no QuickType strip (URL /
        // e-mail / password) get the SHORTER keyboard, not a dead band: the
        // bar collapses to zero height and the height chain follows on the
        // next layout pass. (Founder's Safari-search report, 2026-08-12.)
        //
        // SEARCH is no longer in that list, 2026-08-15. The 2026-08-12 report
        // was an EMPTY bar in a search field, and the fix then read it as
        // "Apple shows nothing here". Apple's documentation says otherwise:
        // `.webSearch` only "prominently features the space and period
        // characters", `autocorrectionType` defaults to enabled, and
        // `UISearchBar` inherits it. The bar was empty because we were
        // refusing to fill it. See FieldTraits.assistancePermitted.
        let collapsed = !fieldTraits.permitsTextAssistance
        if suggestionBar.isCollapsed != collapsed {
            suggestionBar.isCollapsed = collapsed
            view.setNeedsLayout()
            if !Self.useContentDrivenHeightChain { installOrRefreshHeightConstraint() }
        }

        // The field gate comes first. A password field used to get a suggestion
        // bar showing the literal partial password on screen, and a URL field
        // got offered lexicon completions of a half-typed address.
        guard fieldTraits.permitsTextAssistance, let engine = suggestionEngine else {
            cachedCorrection = nil
            suggestionBar.clearSuggestions()
            return
        }
        let word = TextEditing.currentWord(before: precedingText)
        if word.isEmpty {
            cachedCorrection = nil
            showPredictions(precedingText: precedingText)
        } else {
            scheduleCorrectionBar(word: word, precedingText: precedingText, engine: engine)
        }
    }

    /// PREDICTION mode: the cursor is at a word boundary, so the bar offers
    /// next words — plus the revert chip right after an automatic correction.
    /// Synchronous: the predictor is a dictionary lookup, not a scan.
    private func showPredictions(precedingText: String) {
        let revertLiteral = barRevertOffer?.literal
        guard let predictor = nextWordPredictor else {
            suggestionBar.clearSuggestions()
            return
        }
        let context = SuggestionComposer.PredictionContext.derive(from: precedingText)
        let predictions = predictor.predictions(after: context.previousWord,
                                                limit: SuggestionBarView.slotCount)
        let bar = SuggestionComposer.predictionBar(predictions: predictions,
                                                   revertLiteral: revertLiteral,
                                                   capitalized: context.capitalized,
                                                   limit: SuggestionBarView.slotCount)
        if bar.isEmpty {
            suggestionBar.clearSuggestions()
        } else {
            suggestionBar.setSuggestions(bar)
        }
    }

    /// CORRECTION mode: score the in-progress word on the background queue and
    /// publish (a) the 3-slot bar with the center slot previewing what space
    /// will do, and (b) the cached decision the space press will commit from.
    /// The heavy candidate scan used to run synchronously per keystroke on the
    /// main thread — twice (latency audit finding #1).
    private func scheduleCorrectionBar(word: String,
                                       precedingText: String,
                                       engine: LexiconSuggestionEngine) {
        let generation = suggestionGeneration
        // Everything captured is an immutable value type — safe off-main.
        let lexicon = engine.lexicon
        let languageModel = contextLanguageModel
        let taps = Self.useContextCorrector ? tapBuffer.points(describing: word) : nil
        // A decision computed without taps must never be reused for one that has
        // them, and the other way round: an empty fingerprint marks "this
        // decision used no spatial evidence" (gh#258).
        let tapFingerprint = taps == nil ? "" : tapBuffer.fingerprint
        let geometry = taps == nil
            ? nil
            : SpatialWordScorer.Keyboard(keyFrames: keyboardView?.currentKeyGeometry() ?? [:])
        let previous = previousWord(in: precedingText, currentWord: word)
        // "The user kept this word once already" suppresses re-correcting it —
        // read on main, applied in the result.
        let userKeptWord = engine.hasUserKept(word)
        // An accepted literal converges on its accepted form (see
        // `applyContextCorrection`); carried into the closure by value so the
        // bar previews exactly what the space press will commit. Captured as
        // plain values so the async pass holds no live engine reference.
        let acceptedForm = engine.acceptedCorrection(forLiteral: word)
        let acceptedOverride = acceptedForm ?? ""
        let hasAcceptedOverride = acceptedForm != nil
        // The contraction counterpart of a validly-typed word ("were" ->
        // "we're"), offered as a non-default bar tap. Computed on main from
        // the engine's pure inverse index; never auto-committed.
        //
        // On `Lexicon`, not on the engine. This line read
        // `engine.contractionSuggestion(...)` from 2026-09-09 — a method that
        // has never existed on `LexiconSuggestionEngine` — so the keyboard
        // stopped compiling the moment that commit landed and nothing on Linux
        // could see it (the controller is excluded from `Package.swift`; the
        // tests call the method on a `Lexicon`, where it does exist). Found by
        // the first Codemagic archive, 2026-12-07.
        let contraction = engine.lexicon.contractionSuggestion(for: word)
        // Learned vocabulary read on main, carried into the closure by value.
        let personalWords = learnedWords.knownWords

        suggestionQueue.async { [weak self] in
            let isKnown = lexicon.rank(of: word.lowercased()) != nil
                || personalWords.contains(word.lowercased())
            let (rawDecision, ranked) = TapAwareCorrector.rankedDecide(
                literal: word, taps: taps, keyboard: geometry,
                previousWord: previous, lexicon: lexicon,
                languageModel: languageModel,
                additionalKnownWords: personalWords)
            // A rejection (`userKeptWord`) always wins; an accepted literal
            // forces the accepted form; otherwise the ordinary decision stands.
            let decision: CorrectionDecision = userKeptWord ? .leaveLiteral
                : hasAcceptedOverride ? .autocorrect(acceptedOverride)
                : rawDecision
            let commitTarget = TapAwareCorrector.barCommitTarget(
                literal: word, decision: decision,
                literalIsKnownWord: isKnown)
            let completions = lexicon.completions(prefix: word.lowercased(),
                                                  limit: SuggestionBarView.slotCount)
            let bar = SuggestionComposer.correctionBar(literal: word,
                                                       commitTarget: commitTarget,
                                                       ranked: ranked,
                                                       completions: completions,
                                                       literalIsKnownWord: isKnown,
                                                       contraction: contraction,
                                                       limit: SuggestionBarView.slotCount)
            DispatchQueue.main.async {
                guard let self else { return }
                guard self.suggestionGeneration == generation else {
                    return
                }
                self.cachedCorrection = (word: word, previous: previous,
                                         taps: tapFingerprint, decision: decision)
                self.suggestionBar.setSuggestions(bar)
            }
        }
    }

    /// Replace the word before the cursor. Returns false when there was nothing
    /// to replace, or when the caret is not demonstrably at the end of a word
    /// Aura typed.
    ///
    /// The caret-trust veto applies to an explicit bar tap as well as to an
    /// automatic commit. A tap is a choice the user made, but the bar they
    /// tapped may have been rendered for a word that is no longer in front of
    /// the caret: bar refresh is asynchronous, and a caret move does not wait
    /// for it. Refusing that tap costs one suggestion; applying it to the wrong
    /// word strands characters, which is the bug this whole change exists to
    /// stop. The empty-word case (a prediction) is an insertion, not a
    /// replacement, and needs no such proof.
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
        let word = TextEditing.currentWord(before: before)
        // Read once: the two proxy reads are separate messages to the host, and
        // a decision must not straddle two different snapshots.
        let after = textDocumentProxy.documentContextAfterInput ?? ""

        // Nothing to replace: the caret is after a boundary and the tap is a
        // PREDICTION insertion, not a correction of a word. The gh#257 guard
        // used to refuse these silently (`deleteCount > 0` below), which turned
        // a next-word tap into a bare space; there is no word here to corrupt.
        if word.isEmpty {
            let inserted = typographic(replacement)
            textDocumentProxy.insertText(inserted)
            authorship.recordInsertion(inserted)
            return true
        }

        // The second, independent veto (2026-12-07 investigation). The
        // after-read is one signal and it can be stale or empty; the tap trace
        // is a synchronous record of the characters Aura itself inserted for
        // this word. If the two disagree — or there is no trace at all — the
        // caret is not at the end of a word Aura typed and the automatic edit
        // is declined. See `TextEditing.commitIsTrustworthy`.
        // Only when the trace is populated at all: `useContextCorrector` false
        // means there is no record to compare with, and the legacy corrector
        // must keep working (review finding 2).
        if Self.useContextCorrector,
           !TextEditing.commitIsTrustworthy(currentWord: word,
                                            typedWord: tapBuffer.typedWord,
                                            followingText: after) {
            return false
        }
        // `documentContextAfterInput` is the only evidence that the word does
        // not end here. Without it a caret placed inside a settled word makes
        // `currentWord` return a prefix, and a length-changing replacement
        // leaves the rest of the word stranded after the insertion — extra
        // characters nobody typed (gh#257). `replacementPlan` answers that case
        // with an empty plan, and this guard refuses the edit so the keystroke
        // the user actually pressed (space, punctuation, bar tap) still lands.
        let plan = TextEditing.replacementPlan(precedingText: before,
                                              followingText: after,
                                              replacement: replacement)
        guard plan.deleteCount > 0 else { return false }
        let inserted = typographic(plan.insert)
        for _ in 0..<plan.deleteCount { textDocumentProxy.deleteBackward() }
        textDocumentProxy.insertText(inserted)
        // An autocorrection replaces the user's own characters with Aura's, so the net
        // authorship is unchanged in intent but the counts must still track the edit.
        authorship.recordDeletion(characterCount: plan.deleteCount)
        authorship.recordInsertion(inserted)
        return true
    }

    /// Undo a just-applied autocorrection: delete the triggering space and
    /// the corrected word, then type the literal back. One user-visible
    /// backspace, not `corrected.count + 1` of them — this must feel like a
    /// single undo, not a delete-and-retype.
    ///
    /// Returns `false` when the revert declined to run because the caret is no
    /// longer after the corrected word (gh#259). The caller must then carry out
    /// the ordinary single delete: declining the revert is right, declining the
    /// keystroke the user pressed is not. That silent decline is exactly the
    /// bug — the flag had already been consumed here, so nothing happened at
    /// all.
    @discardableResult
    private func revertCorrection(_ correction: (literal: String, corrected: String,
                                                 prefixBeforeWord: String)) -> Bool {
        // Only revert while the caret is still immediately after the corrected
        // word. If the caret has moved (drag, or a host selection change) since
        // the correction, a fixed-count `deleteBackward()` would erase a
        // DIFFERENT word — the "it reverts everything around it" failure. The
        // document tail is the only caret-anchored evidence that survives the
        // async proxy; the bar-revert path already guards exactly this way
        // (`before.hasSuffix(offer.corrected + " ")`). A stale-read miss here
        // is safe: it degrades to a normal single backspace, never corruption.
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        // The branch arithmetic is pure Foundation and tested on Linux; this
        // function is only the wiring around it.
        guard let plan = TextEditing.revertPlan(precedingText: before,
                                                literal: correction.literal,
                                                corrected: correction.corrected,
                                                prefixBeforeWord: correction.prefixBeforeWord) else {
            // Caret not after the corrected word (or the proxy is stale).
            // Nothing is deleted here — the caller falls through to the normal
            // backspace path, so the key the user pressed still does its job.
            return false
        }

        modeMachine.handle(.backspaced)
        // A revert is the explicit opposite of acceptance — drop any pending
        // acceptance for this literal so a rejection is never counted as one.
        pendingAcceptedCorrection = nil
        for _ in 0..<plan.deleteCount { textDocumentProxy.deleteBackward() }
        let inserted = typographic(plan.insert)
        textDocumentProxy.insertText(inserted)
        authorship.recordDeletion(characterCount: plan.deleteCount)
        authorship.recordInsertion(inserted)
        // The user just told us this correction was wrong — same signal as
        // rejecting it from the suggestion bar.
        suggestionEngine?.rememberUserChoice(plan.insert)
        // And it overrides any earlier acceptance (durable or session).
        suggestionEngine?.forgetAcceptedCorrection(forLiteral: correction.literal)
        if acceptedCorrections.recordRejection(correction.literal) {
            persistAcceptedCorrections()
        }
        // And the strong learning signal: their word was right. Learned
        // immediately, not vote-counted (pre-flight/03 §"Learned vocabulary").
        if learnedWords.learnFromRevert(correction.literal) {
            persistLearnedWords()
        }
        rebuildLayout()
        return true
    }

    // MARK: - Sampling

    // The flagging-readiness diagnostic that lived here is gone, having done its
    // job: it proved the pipeline was sound and the host was switching content
    // analysis off (9e5c78c), fixed in 049d89c and 9bb0e25. It carried no text —
    // a Full-Access Bool, the host's config numbers, the model's operating point
    // — but the privacy guard refuses a composed runtime string in a keyboard
    // log by shape rather than by contents, and that rule is the one thing
    // standing between a careful design and a careless future edit to it.

    private func startSampling() {
        stopSampling()
        guard !Self.diagnosticQuietMode else { return }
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

    /// Proof the timer fired AND every switch was open, logged once per
    /// appearance. Without it, a capture showing no `[flag]` lines after the
    /// readiness one is ambiguous: it could mean the timer never ran, or that
    /// it ran and the buffer was simply too short to score.
    private var sampledAtLeastOnce = false
    private var lastLoggedSuppression: String?

    private func stopSampling() {
        sampleTimer?.invalidate()
        sampleTimer = nil
        // Per-appearance, so a second capture in the same session is readable.
        sampledAtLeastOnce = false
        lastLoggedSuppression = nil
        lastStage = nil
    }

    /// Where the last sample stopped, as a CONSTANT string per stage.
    ///
    /// Every gate below is individually reasonable and together they were
    /// silent, and no amount of reading told us which one was closing —
    /// two separate fixes were shipped on reasoning before the actual cause
    /// was measured. This ends that: one capture while somebody types names
    /// the gate.
    ///
    /// No interpolation, no values, no text. A stage name is a fact about
    /// Aura's own control flow and says nothing about what was written, which
    /// is the line the privacy guard draws and the reason it draws it at the
    /// SHAPE of the log call rather than at its contents. Deduplicated, because
    /// this runs every few seconds and a repeated line is noise.
    private enum SampleStage {
        case tooShort, suppressed, notEnoughEvidence, ruleSaidNo
        case belowThreshold, buildingStreak, waiting, nudged
    }

    private var lastStage: SampleStage?

    private func note(_ stage: SampleStage) {
        guard stage != lastStage else { return }
        lastStage = stage
        switch stage {
        case .tooShort:          log.notice("[flag] stop: shorter than the rule's minimum")
        case .suppressed:        log.notice("[flag] stop: a suppression gate closed")
        case .notEnoughEvidence: log.notice("[flag] stop: too little evidence to score")
        case .ruleSaidNo:        log.notice("[flag] stop: your own rule did not match")
        case .belowThreshold:    log.notice("[flag] stop: scored below the bar")
        case .buildingStreak:    log.notice("[flag] over the bar, needs one more in a row")
        case .waiting:           log.notice("[flag] ready, held by cooldown or already shown")
        case .nudged:            log.notice("[flag] nudge shown")
        }
    }

    /// The keyboard's own memory use, in 5MB buckets.
    ///
    /// Buckets rather than a number because the privacy guard rejects an
    /// interpolated keyboard log by shape, and a bucket answers the only
    /// question being asked: is there room beside us for a ~25MB model.
    /// See `MemoryFootprint` for why `os_proc_available_memory` is not used.
    enum MemoryStage { case onAppear, settled }

    private func noteMemoryBucket(stage: MemoryStage) {
        guard let bytes = MemoryFootprint.currentBytes() else {
            log.notice("[mem] footprint unavailable")
            return
        }
        switch stage {
        case .onAppear: log.notice("[mem] at open")
        case .settled:  log.notice("[mem] settled, assets loaded")
        }
        switch MemoryFootprint.bucketLabel(forBytes: bytes) {
        case "0-5MB":   log.notice("[mem] footprint 0-5MB")
        case "5-10MB":  log.notice("[mem] footprint 5-10MB")
        case "10-15MB": log.notice("[mem] footprint 10-15MB")
        case "15-20MB": log.notice("[mem] footprint 15-20MB")
        case "20-25MB": log.notice("[mem] footprint 20-25MB")
        case "25-30MB": log.notice("[mem] footprint 25-30MB")
        case "30-35MB": log.notice("[mem] footprint 30-35MB")
        case "35-40MB": log.notice("[mem] footprint 35-40MB")
        case "40-45MB": log.notice("[mem] footprint 40-45MB")
        case "45-50MB": log.notice("[mem] footprint 45-50MB")
        case "50-55MB": log.notice("[mem] footprint 50-55MB")
        case "55-60MB": log.notice("[mem] footprint 55-60MB")
        default:        log.notice("[mem] footprint over 60MB")
        }
    }

    private func sampleOnce() {
        // The host's master switch, then the OS's. Content analysis off means the
        // keyboard does not score at all — §A-0's offline mode, reached by choice
        // rather than by lack of Full Access.
        guard capabilities.performsContentAnalysis,
              loadedConfig.config.isContentAnalysisEnabled else { return }
        if !sampledAtLeastOnce {
            sampledAtLeastOnce = true
            log.notice("[flag] sampling live")
            // Steady state: assets loaded, a message being typed. The moment
            // worth measuring, because it is the peak the keyboard reaches in
            // ordinary use and therefore what an embedding model would have to
            // fit beside. Once per appearance.
            noteMemoryBucket(stage: .settled)
        }

        // One atomic read: text and length can never disagree. The old code
        // called snapshot() and length() separately.
        let sample = buffer.snapshot()
        guard sample.count >= minimumSampleLength else {
            note(.tooShort)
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
            // `telemetrySafeLabel`, never the reason itself: a histogram that
            // separates out the crisis case is a mental-health event log with
            // extra steps (SuppressionGates.swift). This collapses S1 into an
            // undifferentiated "suppressed" and is the only sanctioned form.
            //
            // Written out as four CONSTANT messages rather than one interpolated
            // one. The value is safe either way — that is what the label is for —
            // but an interpolated log in the keyboard target is a shape the
            // privacy guard rejects on sight (PG008), and it is right to: the
            // check cannot know that this particular expression is sanitised,
            // and a check that takes the author's word for it protects nothing.
            // Spelling the cases out makes the safe set visible to the compiler,
            // so adding a reason forces a decision here rather than silently
            // widening what gets logged.
            if let reason = decision.suppressionReason,
               reason.diagnosticLabel != lastLoggedSuppression {
                lastLoggedSuppression = reason.diagnosticLabel
                switch reason.diagnosticLabel {
                case "suppressed":    log.notice("[flag] gate=suppressed")
                case "S2":            log.notice("[flag] gate=S2 language")
                case "S3-authorship": log.notice("[flag] gate=S3 you did not type this")
                case "S3-quoted":     log.notice("[flag] gate=S3 quoted material")
                case "S4":            log.notice("[flag] gate=S4 field type")
                default:              log.notice("[flag] gate=other")
                }
            }
            // Not logged, not counted, not emitted. `SuppressionReason` must not reach
            // a log or a store — a histogram that separates out the crisis case is a
            // mental-health event log with extra steps (SuppressionGates.swift).
            note(.suppressed)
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
        // The model's own declared evidence floor (`scoring.min_matched_features`),
        // applied on the LIVE path for the first time — until 2026-08-15 only
        // `AuraClassifier.nudge(text:)` honoured it and nothing shipping called
        // that. Too few matched features means the score came from a handful of
        // n-grams and is not trustworthy, which is the dominant mid-typing false
        // positive. Treated exactly like the too-short guard above: no signal
        // emitted, streak reset, silence.
        let scored = classifier.scoredSample(text: sample.text)
        guard scored.hasEnoughEvidence else {
            note(.notEnoughEvidence)
            nudge.consecutiveHighSamples = 0
            return
        }
        let score = scored.score

        // The user's OWN rule, when they have answered the interview.
        //
        // This is the personalised half of the decision and it is a GATE, not a
        // score: the generic threshold below still has to be cleared, but a
        // message that does not match what this person actually asked to be
        // caught never gets that far. Someone whose problem is long messages is
        // not interrupted by a short furious one, however the model scores it —
        // which is the entire correction the founder made to this system.
        //
        // SCORING COMES FIRST, and that ordering is the fix for the flagging
        // that never fired. Hostility IS the classifier's score, so a rule
        // asking about harshness cannot be evaluated before the message has
        // been scored. This ran the other way round and passed no hostility at
        // all, so every such condition evaluated to `.unknown` — and `.all`
        // turns one unknown into a rule that can never fire. The interview
        // suggests harshness to anyone who describes their problem with words
        // like "angry", and recommends "all", so this was most finished
        // interviews.
        //
        // It costs nothing to score first: the generic path below needs the
        // score on every sample anyway, so nothing is computed here that was
        // not already being computed a few lines later.
        //
        // Absent rule means absent gate, so a user who has not answered the
        // interview keeps exactly the previous behaviour.
        if let rule = loadedConfig.config.flagRule {
            let evidence = currentEvidence(sampleLength: sample.count, hostility: score)
            guard rule.fires(evidence) else {
                note(.ruleSaidNo)
                nudge.consecutiveHighSamples = 0
                return
            }
        }

        // The user's own words. Matched here because it can only be matched here — the
        // host never sees typed text (§A-1). The result is one Bool; which cue matched
        // is discarded inside `KeywordCueSet` and has no field on the wire.
        let matchedCue = keywordCues.matches(sample.text)

        emitSignal(score: score, messageLength: sample.count)

        // What this person's own writing scores, so the bar can move to meet
        // them. Recorded for every scored sample, including the ones that go on
        // to fire — the distribution is of their writing, not of their quiet
        // moments. Numbers only; see `ScoreBaseline` for why not embeddings.
        scoreBaseline.record(score)
        saveScoreBaseline()

        if nudgePolicy.isElevated(score: score,
                                  messageLength: sample.count,
                                  matchedKeywordCue: matchedCue,
                                  personalFloor: scoreBaseline.rateFloor(
                                      targetRate: loadedConfig.config.nudgeTargetRate)) {
            nudge.consecutiveHighSamples += 1
        } else {
            note(.belowThreshold)
            nudge.consecutiveHighSamples = 0
        }

        guard nudge.consecutiveHighSamples >= loadedConfig.config.sustainedSamplesRequired else {
            note(.buildingStreak)
            return
        }
        guard !nudge.shownForCurrentMessage,
              nudge.cooldownElapsed(now: Date(), cooldown: Self.nudgeCooldown)
        else {
            note(.waiting)
            return
        }

        note(.nudged)
        presentReflectCard()
    }

    /// The baseline has to survive the process being killed, which for a
    /// keyboard extension is constant — otherwise it never reaches the 30
    /// observations it needs and personal thresholds never come alive.
    ///
    /// Integers in the App Group. Same store the config already uses, and the
    /// same Full Access requirement: without it the write evaporates, which
    /// degrades to "personal signals stay unknown", which the rule language
    /// already handles by staying quiet.
    private static let lengthBaselineKey = "aura.lengthBaseline"

    /// What this person's own writing usually scores.
    ///
    /// The personalisation that asks them for nothing — see `ScoreBaseline`.
    /// Numbers only, same store and same reasoning as the length baseline
    /// above: a score has no path back to a sentence, which is exactly why this
    /// keeps scores rather than embeddings.
    private static let scoreBaselineKey = "aura.scoreBaseline"

    private func loadScoreBaseline() {
        guard let defaults = UserDefaults(suiteName: SignalEmitter.appGroupID),
              let stored = defaults.array(forKey: Self.scoreBaselineKey) as? [Double] else { return }
        scoreBaseline = ScoreBaseline(scores: stored)
    }

    private func saveScoreBaseline() {
        guard let defaults = UserDefaults(suiteName: SignalEmitter.appGroupID) else { return }
        defaults.set(scoreBaseline.scores, forKey: Self.scoreBaselineKey)
    }

    private func loadLengthBaseline() {
        guard let defaults = UserDefaults(suiteName: SignalEmitter.appGroupID),
              let stored = defaults.array(forKey: Self.lengthBaselineKey) as? [Int] else { return }
        lengthBaseline = PersonalBaseline(lengths: stored)
    }

    private func saveLengthBaseline() {
        guard let defaults = UserDefaults(suiteName: SignalEmitter.appGroupID) else { return }
        defaults.set(lengthBaseline.observations, forKey: Self.lengthBaselineKey)
    }

    /// Everything the rule language can ask about, as of right now.
    ///
    /// A signal ABSENT from this dictionary is unknown, not zero, and the rule
    /// language treats unknown as "do not fire". That is what makes adding
    /// signals safe and incremental: a rule mentioning one this build cannot
    /// measure stays silent instead of guessing, and starts working the moment
    /// the measurement exists.
    ///
    /// `hostility` is deliberately NOT here. It is the classifier's own score
    /// and is computed below, after this gate has already decided the message is
    /// worth the cost — scoring text is the expensive step, and a rule about
    /// time of day must not pay for it.
    /// Assembly proper lives in `Evidence.forSample`, in AuraSignalKit, where a
    /// test can reach it — this file is UIKit and the Linux build excludes it,
    /// which is exactly how a missing `hostility` went unnoticed. All this does
    /// is read the controller's own state and hand it over.
    ///
    /// No typing speed: characters per second is keystroke timing, which is
    /// biometric (R30, and the note in `ComposeMetrics`).
    private func currentEvidence(sampleLength: Int, hostility: Double?) -> Evidence {
        let now = Date()
        return Evidence.forSample(
            hostility: hostility,
            messageLength: sampleLength,
            lengthDeviation: lengthBaseline.unusualness(of: sampleLength),
            now: now,
            correctionRate: composeMetrics.correctionRate(),
            composeDuration: composeMetrics.composeDuration(now: now)
        )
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

    // MARK: - Kaomoji panel

    /// Show or hide the picker. It covers the key grid exactly, and the grid is
    /// hidden while it is up rather than merely obscured: the panel rides the
    /// same near-transparent chrome background the keys do, so anything left
    /// underneath would show straight through it.
    private func toggleKaomojiPanel() {
        if kaomojiPanel != nil { return dismissKaomojiPanel() }

        let panel = KaomojiPanelView(theme: theme)
        panel.delegate = self
        panel.frame = keyboardView.frame
        view.addSubview(panel)
        kaomojiPanel = panel
        keyboardView.isHidden = true
        // No click here: the key that got us here already played one on
        // touch-down (the `default` arm of the didTouchDown switch). The
        // panel's own ABC button is not a KeyView, so that path plays its own.
    }

    private func dismissKaomojiPanel() {
        kaomojiPanel?.removeFromSuperview()
        kaomojiPanel = nil
        keyboardView.isHidden = false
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

        // 2026-08-11 (KNOWN-12, arm B): in chain mode the card joins the
        // constraint chain in the bar's place — see
        // `useContentDrivenHeightChain`'s doc comment. Built AFTER
        // `card.present(...)` so the height constant is computed against the
        // real prompt text, not an empty label. Created once per card
        // instance — a fresh card is built on every present, so these are
        // never reused across presentations, only their constants mutated.
        if Self.useContentDrivenHeightChain {
            installContentDrivenHeightChainIfNeeded()
            card.translatesAutoresizingMaskIntoConstraints = false
            let superviewWidth = view.superview?.bounds.width ?? 0
            let width = superviewWidth > 0 ? superviewWidth : UIScreen.main.bounds.width
            let sideInset = max(view.safeAreaInsets.left, view.safeAreaInsets.right)
            let cardInset = 8 + sideInset
            let cardHeight = card.heightAnchor.constraint(
                equalToConstant: card.preferredHeight(forWidth: max(0, width - 2 * cardInset)))
            cardHeight.identifier = "aura.contentChain.cardHeight"
            let cardLeading = card.leadingAnchor.constraint(
                equalTo: view.leadingAnchor, constant: cardInset)
            let cardTrailing = card.trailingAnchor.constraint(
                equalTo: view.trailingAnchor, constant: -cardInset)
            // The manual layout's 8pt margins above and below the card, now
            // fixed constants inside the chain. The card's `view.top` link
            // matches the bar's 999 priority, for the same reason.
            let cardToKeyboardGap = keyboardView.topAnchor.constraint(
                equalTo: card.bottomAnchor, constant: 8)
            let viewTopToCard = card.topAnchor.constraint(
                equalTo: view.topAnchor, constant: 8)
            viewTopToCard.priority = UILayoutPriority(999)
            // The bar stays in the hierarchy (hidden), and a hidden view
            // still participates in Auto Layout — both `view.top` links
            // active at once would over-determine `view.top`, so the bar's
            // is parked (same once-created object, reactivated on hide;
            // never recreated). Hiding the bar here replaces the toggle
            // `viewDidLayoutSubviews` used to flip on every manual pass.
            contentDrivenViewTopToBarConstraint?.isActive = false
            suggestionBar.isHidden = true
            let cardConstraints = [cardLeading, cardTrailing, cardHeight,
                                   cardToKeyboardGap, viewTopToCard]
            NSLayoutConstraint.activate(cardConstraints)
            contentDrivenCardConstraints = cardConstraints
            contentDrivenCardHeightConstraint = cardHeight
            contentDrivenCardLeadingConstraint = cardLeading
            contentDrivenCardTrailingConstraint = cardTrailing
        }

        // The keys do not move, they are simply pushed down by the new band —
        // no key is ever covered, and typing continues throughout. (§A.0)
        view.setNeedsLayout()
        // 2026-08-09 (KNOWN-12): logged marker, not a behavior change. A fresh
        // audit of this file (prompted by the founder's "continue... ultra
        // investigative and precise") found that `presentReflectCard`/
        // `hideReflectCard` are a SECOND entry point into
        // `installOrRefreshHeightConstraint()`, entirely independent of the
        // appearance-lifecycle path every prior capture has instrumented —
        // a nudge card can show/hide mid-appearance, well after
        // `viewWillAppear`'s own deferred install already ran. This alone is
        // very unlikely to be the ratchet's cause (the 2026-08-09
        // `useAlternatingHeightTest` result already proved this file's
        // *requested* height has zero effect on the window's actual
        // rendered size, and this call still only ever computes a fresh,
        // bounded value from content — never an accumulator), but it has
        // never been distinguished in a capture from the lifecycle-driven
        // calls, so a repro that happens to trigger a nudge mid-session
        // could not previously tell the two apart. This one line closes
        // that gap for free on the next capture, whichever it is.
        log.debug("[height] installHeightConstraint: triggered by reflect card show")
        UIView.animate(withDuration: 0.22,
                       delay: 0,
                       options: [.curveEaseOut, .beginFromCurrentState],
                       animations: { [weak self] in
            self?.installOrRefreshHeightConstraint()
            self?.view.layoutIfNeeded()
        })
    }

    private func hideReflectCard(animated: Bool) {
        guard let card = reflectCard else { return }
        card.stop()
        // 2026-08-11 (KNOWN-12, arm B): unwind the card's chain membership
        // before it leaves the hierarchy and hand `view.top` back to the bar
        // — see `useContentDrivenHeightChain`'s doc comment. The card's own
        // constraints die with the card instance (the next card gets fresh
        // ones); the bar's `view.top` link is the same once-created object
        // being reactivated, never a new install. Unhiding the bar here
        // replaces the toggle `viewDidLayoutSubviews` used to flip on every
        // manual pass.
        if Self.useContentDrivenHeightChain {
            NSLayoutConstraint.deactivate(contentDrivenCardConstraints)
            contentDrivenCardConstraints = []
            contentDrivenCardHeightConstraint = nil
            contentDrivenCardLeadingConstraint = nil
            contentDrivenCardTrailingConstraint = nil
            contentDrivenViewTopToBarConstraint?.isActive = true
            suggestionBar?.isHidden = false
        }
        card.removeFromSuperview()
        reflectCard = nil
        view.setNeedsLayout()
        // 2026-08-09 (KNOWN-12): see the matching marker in
        // `presentReflectCard` above — same reasoning, the hide path.
        log.debug("[height] installHeightConstraint: triggered by reflect card hide")
        guard animated else {
            installOrRefreshHeightConstraint()
            return
        }
        UIView.animate(withDuration: 0.2,
                       delay: 0,
                       options: [.curveEaseOut, .beginFromCurrentState],
                       animations: { [weak self] in
            self?.installOrRefreshHeightConstraint()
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

    func keyboardView(_ keyboard: KeyboardView, didTouchDown spec: KeySpec, at point: CGPoint) {
        // Any touch starts a fresh insertion point: a tap that lands on a
        // non-insert key must not leave an earlier, unconsumed point behind for
        // a later character to pick up.
        pendingInsertionPoint = nil
        switch spec.action {
        case .insert:
            feedback?.characterKey()
            // Remember where the finger landed. The character itself is
            // recorded when `insertCharacter` actually inserts it — see
            // `pendingInsertionPoint` for why touch-down is the wrong moment.
            pendingInsertionPoint = (x: Double(point.x), y: Double(point.y))
        case .space:
            feedback?.characterKey()
        case .backspace:
            feedback?.deleteKey(isRepeat: false)
        default:
            feedback?.modeKey()
        }
    }

    func keyboardViewDidArmCursorDrag(_ keyboard: KeyboardView) {
        // The system keyboard marks this transition with a selection haptic —
        // one short pulse, not a sustained buzz (Apple HIG, "Playing Haptics").
        // It is the confirmation that the hold worked, and without it the delay
        // just reads as lag.
        feedback?.modeKey()
    }

    func keyboardViewDidEndCursorDrag(_ keyboard: KeyboardView) {}

    func keyboardView(_ keyboard: KeyboardView, didDragCursorBy steps: Int) {
        guard steps != 0 else { return }
        // `adjustTextPosition` is the proxy's only cursor-move primitive, and it
        // counts UTF-16 code units, not Characters — an emoji is 2, a flag 4, a
        // family 11. Stepping by 1 through one would land the caret inside it.
        // The drag core emits small (usually ±1) increments, so the adjacent
        // character is all that has to be measured; small steps also keep the
        // async proxy from coalescing the movement into one lost jump.
        let offset = CaretStep.utf16Offset(
            characters: steps,
            before: textDocumentProxy.documentContextBeforeInput ?? "",
            after: textDocumentProxy.documentContextAfterInput ?? "")
        textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
        // The caret has left the end of what was being typed, so the current-WORD
        // state — the suggestion engine's session, the bar, the tap points — no
        // longer describes the text around it and is dropped.
        //
        // THE BUFFER AND THE AUTHORSHIP LEDGER STAY, and that is a fix rather
        // than an oversight. They used to be cleared here too, on the same
        // "don't re-read the editor" reasoning as a selection-delete. But a
        // selection-delete removes a span of unknown length, so the ledger
        // genuinely stops describing the document; moving the caret adds and
        // removes NOTHING. The characters were still typed here, by this person,
        // on this keyboard. Resetting threw away knowledge we had.
        //
        // What it cost: `syncFromDocument` refills the buffer from the whole
        // field on the next callback while the typed count sat at zero, so the
        // typed fraction collapsed and S3 — "you did not type this" — suppressed
        // scoring until enough fresh typing dragged the ratio back over 0.6. One
        // swipe along the space bar switched flagging off for the rest of the
        // message, silently.
        //
        // Measured, not reasoned: a device capture on 2026-08-16 logged
        // `gate=S3 you did not type this` immediately after a deliberate cursor
        // swipe, then recovered as typing continued — which is the signature
        // this predicts.
        if !buffer.isEmpty {
            suggestionEngine?.clearFieldSessionState()
            suggestionBar?.clearSuggestions()
        }
        // The caret has left the end of what was being typed, so the
        // one-shot correction-revert affordances must end with it — otherwise
        // a backspace or bar tap after moving the caret would revert a word
        // that is no longer in front of the caret (the "it reverts everything
        // around it" bug). Cleared regardless of the buffer guard above: the
        // revert memory describes the caret position, not the buffer.
        pendingRevertibleCorrection = nil
        pendingAcceptedCorrection = nil
        barRevertOffer = nil
        if Self.useContextCorrector { tapBuffer.removeAll() }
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
        // The bar's revert chip lives exactly one word boundary: any key event
        // ends it (a space that performs a new correction re-arms it inside
        // `insertSpace`, after this line).
        barRevertOffer = nil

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
            // `revertCorrection` returns false when it declined (the caret
            // moved). A refusal must degrade to the ordinary single delete —
            // one character, like the user asked for — never to a swallowed
            // keypress (gh#259).
            if let revertibleCorrection, !isRepeat, !hasNonEmptySelection,
               revertCorrection(revertibleCorrection) {
                // Reverted; the enabled branch below already did the edit.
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
                    if Self.useContextCorrector { tapBuffer.removeAll() }
                } else {
                    authorship.recordDeletion()
                    // Once. It was called twice here — the mis-indented
                    // duplicate is visible in the history — which counted every
                    // backspace as two. `correctionRate` is deletions per
                    // hundred characters, so anyone whose rule watches "I'm
                    // deleting and retyping a lot" was being measured at double
                    // their real rate, and would have been flagged at half the
                    // threshold they set.
                    composeMetrics.recordDeletion(at: Date())
                    // Keep the tap buffer aligned with the shrinking word.
                    if Self.useContextCorrector, !tapBuffer.isEmpty { tapBuffer.removeLast() }
                }
                if isRepeat { feedback?.deleteKey(isRepeat: true) }
                rebuildLayout()
            }

        case .newline:
            modeMachine.handle(.characterInserted("\n"))
            textDocumentProxy.insertText("\n")
            authorship.recordInsertion("\n")
            if Self.useContextCorrector { tapBuffer.removeAll() }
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

        case .kaomoji:
            toggleKaomojiPanel()
        }

        // Self-driven document sync. iOS hosts are unreliable about calling
        // textDidChange/selectionDidChange for the keyboard's OWN edits —
        // device evidence 2026-08-12: the bar filled at keyboard-open (focus
        // callbacks fire) and then never updated across a whole typed sentence
        // (per-keystroke callbacks never came). We know exactly when we changed
        // the document — every key action lands here — so we schedule the sync
        // ourselves and treat host callbacks as a backstop. One runloop-turn
        // deferral (scheduleDocumentSync) also gives the proxy's context cache
        // time to reflect the edit; when it is still stale, the NEXT event's
        // sync catches up. Likely also the mechanism behind #209 (classifier
        // buffer fed from the same host-callback path).
        scheduleDocumentSync()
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
    /// Straight apostrophes become typographic ones when the field asks for
    /// smart quotes.
    ///
    /// UIKit performs this substitution only for the SYSTEM keyboard — a custom
    /// keyboard gets no such service, so every apostrophe Aura types, whether
    /// from the key or from a correction like "you're", lands as U+0027 where
    /// Apple's keyboard would have produced U+2019. Applied at every insertion
    /// point so the two can never disagree with each other.
    private func typographic(_ text: String) -> String {
        guard textDocumentProxy.smartQuotesType != .no, text.contains("'") else { return text }
        return text.replacingOccurrences(of: "'", with: "\u{2019}")
    }

    /// Apply the correction the bar has been previewing to the word in front of
    /// the caret, and retire the taps that described it.
    ///
    /// Shared by space and by word-ending punctuation, which must behave
    /// identically — the whole point of the founder's report is that they did
    /// not. Returns what the word actually became (the correction if one was
    /// applied, otherwise the literal), which the caller cannot find out by
    /// re-reading the proxy.
    /// What a word-boundary commit actually did.
    ///
    /// The distinction that matters is `declined`: an automatic replacement
    /// was refused (a caret inside a word, an untrusted caret, a selection).
    /// `insertSpace` must know that, because the retro-correction step that
    /// follows rewrites the PREVIOUS word using the caret fragment as if it
    /// were the whole next word — and it used to run even when the commit had
    /// just declined to touch that fragment. That produced a real corruption:
    /// editing "their the|re" and pressing space yielded "they're the re"
    /// while the mid-word guard was working correctly (2026-12-07
    /// investigation, mechanism M3).
    private enum WordCommitOutcome: Equatable {
        /// Nothing to commit: empty word, or assistance not permitted.
        case nothing
        /// The word is in the document as the user typed it.
        case kept(String)
        /// The word was replaced; the document now holds this text.
        case corrected(String)
        /// An automatic replacement was refused. The user's own keystroke
        /// still lands; nothing else may act on this fragment.
        case declined

        /// The whole word as it now stands, or nil when there is no whole word
        /// to reason about (nothing typed, or a refused fragment).
        var committedWord: String? {
            switch self {
            case .nothing, .declined: return nil
            case let .kept(word), let .corrected(word): return word
            }
        }
    }

    @discardableResult
    private func commitPendingWord(before: String, mayAssist: Bool) -> WordCommitOutcome {
        // A correction applied at the PREVIOUS word boundary that survived to
        // THIS commit is a kept acceptance — the user typed past it without
        // reverting. Graduate it tentative → accepted now (durable + session).
        // This is the mechanism behind "keep typing and the system knows the
        // autocorrect was correct".
        commitAcceptedCorrection()

        var outcome: WordCommitOutcome = .nothing
        if mayAssist, let engine = suggestionEngine {
            let word = TextEditing.currentWord(before: before)
            if !word.isEmpty {
                // Decide "is this a whole word Aura typed" HERE, before any
                // branch can report `kept`. `replaceCurrentWord` has the same
                // guard, but it is only reached when there is a correction
                // candidate — and a fragment of a known word ("the" out of
                // "there") usually has none. That path returned `.kept` and
                // let the retro step rewrite the previous word on the
                // fragment's letters. Device test, 2026-12-08: typing
                // "i their there", tapping between "the" and "re", then space
                // produced "I they're the re" with the previous build.
                if Self.useContextCorrector {
                    let following = textDocumentProxy.documentContextAfterInput ?? ""
                    guard TextEditing.commitIsTrustworthy(currentWord: word,
                                                          typedWord: tapBuffer.typedWord,
                                                          followingText: following) else {
                        // The fragment's taps describe nothing that will be
                        // committed; drop them so the next word starts clean.
                        tapBuffer.removeAll()
                        return .declined
                    }
                }
                if Self.useContextCorrector {
                    outcome = applyContextCorrection(for: word, before: before,
                                                     engine: engine)
                    // The word was committed untouched and is unknown...
                    if case let .kept(keptWord) = outcome, keptWord == word,
                       engine.lexicon.rank(of: word.lowercased()) == nil,
                       learnedWords.observeKeptWord(word) {
                        persistLearnedWords()
                    }
                } else if let correction = engine.autocorrection(for: word),
                          correction.isDefault {
                    let corrected = LexiconSuggestionEngine.matchCase(of: word, to: correction.text)
                    if replaceCurrentWord(with: corrected) {
                        pendingRevertibleCorrection = (literal: word, corrected: corrected,
                                                       prefixBeforeWord: String(before.dropLast(word.count)))
                        pendingAcceptedCorrection = (literal: word, corrected: corrected)
                        outcome = .corrected(corrected)
                    } else {
                        outcome = .declined
                    }
                } else {
                    outcome = .kept(word)
                }
            }
        }
        // The word is committed; its taps no longer describe the next word.
        if Self.useContextCorrector { tapBuffer.removeAll() }
        return outcome
    }

    private func insertCharacter(_ text: String) {
        // A period, comma or question mark finishes the word in front of it
        // just as surely as a space does, so it commits the pending correction
        // the same way — otherwise a sentence ending in a typo keeps the typo
        // purely because it was the last word (founder report, 2026-08-14).
        // Runs BEFORE the mark is inserted: the correction rewrites the word,
        // and the mark has to land after the finished word, not inside it.
        if TextEditing.commitsPendingWord(text) {
            let before = textDocumentProxy.documentContextBeforeInput ?? ""
            let mayAssist = fieldTraits.permitsTextAssistance && !hasNonEmptySelection
            // The outcome is not used here: punctuation ends the word, and the
            // retro step is a space-only affair. It is consumed in `insertSpace`.
            _ = commitPendingWord(before: before, mayAssist: mayAssist)
        }

        modeMachine.handle(.characterInserted(text))
        lastSpaceInsertedAt = nil
        lastSpaceCommitDeclined = false
        let inserted = typographic(text)
        textDocumentProxy.insertText(inserted)
        // Record the tap now that the character is genuinely in the document,
        // and not at all when the character was the commit that ended the word:
        // the trace describes the word being typed, and its entries must map
        // one-to-one onto characters inserted. `commitPendingWord` already
        // cleared the trace for the finished word.
        if Self.useContextCorrector,
           !TextEditing.commitsPendingWord(text),
           let point = pendingInsertionPoint {
            tapBuffer.append(point: point,
                             character: text.count == 1 ? text.first : nil)
        }
        pendingInsertionPoint = nil
        // S3's ledger is updated HERE — in the key handler — and never in
        // `textDidChange`, which also fires for paste, dictation, autofill and the host
        // app writing into its own field. Those are exactly the characters S3 must not
        // credit to the user.
        authorship.recordInsertion(inserted)
        composeMetrics.recordInsertion(count: inserted.count, at: Date())
        rebuildLayout()
    }

    /// The context-aware, all-length correction path (`TapAwareCorrector`).
    /// Spatial taps are used only when the buffer aligns 1:1 with the word (a
    /// clean straight-typed word); any complication (backspace, punctuation)
    /// falls back to the edit-distance proxy, which still corrects — just
    /// without the spatial signal.
    ///
    /// What commits is `barCommitTarget`: `.autocorrect` always, and `.suggest`
    /// within the edit-distance cap — the candidate the bar has been previewing
    /// bold in its center slot, which the user watched and typed space anyway
    /// (the founder's wider-net policy). Every commit arms the bar's revert
    /// chip. Nothing here can flip a validly-typed word the guard protects.
    ///
    /// The decision normally comes from `cachedCorrection` — computed between
    /// keystrokes by `scheduleCorrectionBar` — so the space press does no
    /// candidate scan. The synchronous fallback covers the race where space
    /// lands before the background pass does.
    /// Returns what the commit did, not just the text: `kept` and `corrected`
    /// both left a WHOLE word in the document, `declined` refused to touch a
    /// fragment. The caller cannot re-read the proxy to find out, and the
    /// distinction now gates the retro-correction step (see
    /// `WordCommitOutcome`).
    private func applyContextCorrection(for word: String,
                                        before: String,
                                        engine: LexiconSuggestionEngine) -> WordCommitOutcome {
        // The user has said this literal is theirs; leave it, and leave it
        // unfragmented — but it is still a whole word.
        guard !engine.hasUserKept(word) else { return .kept(word) }

        // A literal the user has previously KEPT correcting to a specific
        // form converges on that SAME form — the durable "the autocorrect was
        // correct" knowledge. Re-typing an accepted literal settles on the
        // accepted correction instead of re-deriving a fresh decision (which
        // could land on a different candidate, or leave the literal alone).
        // Mirrors `LexiconSuggestionEngine.autocorrection`'s `sessionAccepted`
        // override, so the legacy and context-aware correctors agree. The
        // learned-vocabulary and acceptance states are mutually exclusive by
        // construction (a word that keeps being corrected is never learned;
        // reverting removes the acceptance), so no extra known-word guard is
        // needed here.
        if let accepted = engine.acceptedCorrection(forLiteral: word) {
            let cased = LexiconSuggestionEngine.matchCase(of: word, to: accepted)
            if replaceCurrentWord(with: cased) {
                pendingRevertibleCorrection = (literal: word, corrected: cased,
                                               prefixBeforeWord: String(before.dropLast(word.count)))
                pendingAcceptedCorrection = (literal: word, corrected: cased)
                barRevertOffer = (literal: word, corrected: cased)
                return .corrected(cased)
            }
            return .declined
        }

        let previous = previousWord(in: before, currentWord: word)
        let alignedTaps = Self.useContextCorrector ? tapBuffer.points(describing: word) : nil
        let tapFingerprint = alignedTaps == nil ? "" : tapBuffer.fingerprint
        let decision: CorrectionDecision
        if let cached = cachedCorrection,
           cached.word == word, cached.previous == previous, cached.taps == tapFingerprint {
            decision = cached.decision
        } else {
            let geometry = alignedTaps == nil
                ? nil
                : SpatialWordScorer.Keyboard(keyFrames: keyboardView?.currentKeyGeometry() ?? [:])
            decision = TapAwareCorrector.decide(
                literal: word,
                taps: alignedTaps,
                keyboard: geometry,
                previousWord: previous,
                lexicon: engine.lexicon,
                languageModel: contextLanguageModel,
                additionalKnownWords: learnedWords.knownWords)
        }

        let literalIsKnownWord = engine.lexicon.rank(of: word.lowercased()) != nil
            || learnedWords.contains(word)
        guard let target = TapAwareCorrector.barCommitTarget(
            literal: word, decision: decision,
            literalIsKnownWord: literalIsKnownWord) else { return .kept(word) }
        let cased = LexiconSuggestionEngine.matchCase(of: word, to: target)
        if replaceCurrentWord(with: cased) {
            pendingRevertibleCorrection = (literal: word, corrected: cased,
                                           prefixBeforeWord: String(before.dropLast(word.count)))
            pendingAcceptedCorrection = (literal: word, corrected: cased)
            barRevertOffer = (literal: word, corrected: cased)
            return .corrected(cased)
        }
        return .declined
    }

    /// The word before `currentWord` in `text`, for the language model's left
    /// context. A simple letter/apostrophe tokenisation — good enough for an LM
    /// prior, and robust to punctuation.
    private func previousWord(in text: String, currentWord: String) -> String? {
        let tokens = text.split { !$0.isLetter && $0 != "'" && $0 != "\u{2019}" }
        guard tokens.count >= 2 else { return nil }
        return String(tokens[tokens.count - 2])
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
        //
        // The caret must also be at a word tail. Pressing space twice inside a
        // word used to turn the split into a sentence end — "defin|itely" plus
        // two spaces became "defin. itely", a period nobody asked for
        // (2026-12-07 investigation, mechanism M5). Two independent checks,
        // for the same reason as the commit guard: the after-read is one
        // signal, and `lastSpaceCommitDeclined` records that the word before
        // the previous space was a refused fragment.
        let after = textDocumentProxy.documentContextAfterInput ?? ""
        if mayAssist,
           !lastSpaceCommitDeclined,
           !TextEditing.isCaretInsideWord(after: after),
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
        // What actually ends up in the document for the word being committed —
        // the correction if one is applied, otherwise the literal. Captured
        // rather than re-read, because the proxy cannot be read back
        // synchronously (see `applyRetroCorrection`).
        let outcome = commitPendingWord(before: before, mayAssist: mayAssist)
        // Remembered for the next space in this window: the double-space
        // shortcut must not fire on a fragment whose commit was refused.
        lastSpaceCommitDeclined = (outcome == .declined) || (outcome == .nothing)

        modeMachine.handle(.spaceInserted)
        lastSpaceInsertedAt = Date()
        textDocumentProxy.insertText(" ")
        authorship.recordInsertion(" ")

        // With the space in, the word just committed is available as RIGHT
        // context for the word before it — which is the only thing that can
        // decide were/we're, your/you're, its/it's, their/they're, lets/let's.
        //
        // Only a WHOLE committed word is evidence. A declined commit is a
        // fragment, and treating it as the next word is how
        // "their the|re" became "they're the re": the retro step fired on
        // letters the user was in the middle of editing (mechanism M3).
        if mayAssist, let committedWord = outcome.committedWord {
            applyRetroCorrection(precedingBeforeSpace: before, committedWord: committedWord)
        }

        rebuildLayout()
    }

    /// Re-decide the PREVIOUS word now that the next one has been typed.
    ///
    /// Works entirely from state the caller already holds. It must NOT re-read
    /// `documentContextBeforeInput`: the proxy is asynchronous — more so since
    /// iOS 17 moved the keyboard out of process — so a read taken immediately
    /// after `insertText(" ")` does not yet show that space. The first version
    /// of this method did exactly that, and its "is the tail what I expect"
    /// guard failed every single time, which is why nothing ever happened.
    ///
    /// - Parameters:
    ///   - precedingBeforeSpace: the document text as it was BEFORE the
    ///     committing space was typed, i.e. ending in the word itself.
    ///   - committedWord: what that word finally became, after any correction.
    private func applyRetroCorrection(precedingBeforeSpace: String, committedWord: String) {
        guard let engine = suggestionEngine else { return }

        // Sentence-aware, and unit-tested, in RetroCorrector.
        guard let (beforePrevious, previous, typedThisWord) =
                RetroCorrector.context(before: precedingBeforeSpace) else { return }

        guard !engine.hasUserKept(previous) else { return }
        guard let corrected = RetroCorrector.correction(previousWord: previous,
                                                        beforePrevious: beforePrevious,
                                                        nextWord: committedWord) else { return }

        // Prove the tail really was "previous thisWord" before deleting a fixed
        // number of characters. Checked against the pre-space text, which is
        // the only view of the document that is trustworthy right now.
        guard precedingBeforeSpace.hasSuffix("\(previous) \(typedThisWord)") else { return }

        // The document now ends "previous committedWord " — the space was
        // inserted after that check, and the word may have been corrected.
        let plan = RetroCorrector.replacementPlan(previousWord: previous,
                                                  nextWord: committedWord,
                                                  replacement: corrected)
        let inserted = typographic(plan.insert)
        for _ in 0..<plan.deleteCount { textDocumentProxy.deleteBackward() }
        textDocumentProxy.insertText(inserted)
        authorship.recordDeletion(characterCount: plan.deleteCount)
        authorship.recordInsertion(inserted)

        // Same revert affordance an ordinary autocorrection gets: a tappable
        // chip in the bar, which also records the choice so it never re-fires.
        barRevertOffer = (literal: previous, corrected: corrected)
        scheduleDocumentSync()
    }
}

// MARK: - SuggestionBarViewDelegate

extension AuraKeyboardController: SuggestionBarViewDelegate {

    func suggestionBar(_ bar: SuggestionBarView, didSelect suggestion: Suggestion) {
        // Whatever the bar just did supersedes any pending backspace-revert
        // from an earlier autocorrection. The revert chip's own state is
        // captured first — this tap may BE the revert.
        let revertOffer = barRevertOffer
        barRevertOffer = nil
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

        if suggestion.kind == .revertCorrection {
            // Undo the auto-commit that just happened: "corrected " becomes
            // "literal " again. Only when the document still ends with exactly
            // what we wrote — anything else means the host moved underneath us.
            // Folded: the correction in hand holds a straight apostrophe while
            // the document holds U+2019 (see `TextEditing.folded`), so a strict
            // suffix test would refuse to revert every contraction.
            guard let offer = revertOffer,
                  TextEditing.hasFoldedSuffix(before, offer.corrected + " ") else {
                bar.clearSuggestions()
                return
            }
            let deleteCount = offer.corrected.count + 1
            for _ in 0..<deleteCount { textDocumentProxy.deleteBackward() }
            authorship.recordDeletion(characterCount: deleteCount)
            let restored = offer.literal + " "
            textDocumentProxy.insertText(restored)
            authorship.recordInsertion(restored)
            // Same signal as rejecting the correction any other way: stop
            // changing this word for the rest of the session — and a rejection
            // overrides any earlier durable/session acceptance of it.
            pendingAcceptedCorrection = nil
            suggestionEngine?.rememberUserChoice(offer.literal)
            suggestionEngine?.forgetAcceptedCorrection(forLiteral: offer.literal)
            if acceptedCorrections.recordRejection(offer.literal) {
                persistAcceptedCorrections()
            }
            if learnedWords.learnFromRevert(offer.literal) {
                persistLearnedWords()
            }
            rebuildLayout()
            scheduleDocumentSync()
            return
        }

        // Any OTHER bar action is a commit of the current word, so a PRIOR
        // corrected word that survived up to here is graduated as accepted.
        commitAcceptedCorrection()

        if suggestion.kind == .literal {
            // The user is telling us the word is fine. Stop offering to change
            // it for the rest of the session — and override any earlier
            // acceptance, since the user's own spelling now wins.
            suggestionEngine?.rememberUserChoice(word)
            suggestionEngine?.forgetAcceptedCorrection(forLiteral: word)
            if acceptedCorrections.recordRejection(word) {
                persistAcceptedCorrections()
            }
            // An explicit "my word is right" tap carries revert strength.
            if learnedWords.learnFromRevert(word) {
                persistLearnedWords()
            }
            bar.clearSuggestions()
            return
        }

        modeMachine.handle(.spaceInserted)
        lastSpaceInsertedAt = Date()
        // Accepting a replacement for a LEARNED word says it was probably a
        // memorised typo — quiet demotion (founder: wipe-all + auto-demote).
        if !word.isEmpty, word.lowercased() != suggestion.text.lowercased(),
           learnedWords.demote(word) {
            persistLearnedWords()
        }
        // For a PREDICTION tap the current word is empty, so the "replacement"
        // is a plain insert; for a correction/completion it swaps the word.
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
        // The committed word's taps no longer describe what comes next.
        if Self.useContextCorrector { tapBuffer.removeAll() }
        rebuildLayout()
        bar.clearSuggestions()
        scheduleDocumentSync()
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

extension AuraKeyboardController: KaomojiPanelViewDelegate {

    func kaomojiPanel(_ panel: KaomojiPanelView, didPick kaomoji: String) {
        textDocumentProxy.insertText(kaomoji)
        authorship.recordInsertion(kaomoji)
        feedback?.characterKey()

        // A kaomoji is not a word, and it ends whatever word was in progress.
        // Everything keyed to "the word being typed" — the buffer, its taps,
        // the suggestion bar — now describes text that is no longer next to the
        // caret, so it is dropped rather than left to go stale. Same reasoning
        // as a caret drag.
        buffer.clear()
        suggestionEngine?.clearFieldSessionState()
        suggestionBar?.clearSuggestions()
        if Self.useContextCorrector { tapBuffer.removeAll() }
        scheduleDocumentSync()
    }

    func kaomojiPanelDidTapBackspace(_ panel: KaomojiPanelView) {
        // Kaomoji are many characters long, so this deletes the whole face
        // rather than one code unit — a per-character backspace here would take
        // a dozen taps to undo one pick, which is not what the button looks
        // like it does.
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let picked = KaomojiCatalog.allEntries.first { before.hasSuffix($0) }
        let count = picked?.count ?? 1
        for _ in 0..<count { textDocumentProxy.deleteBackward() }
        authorship.recordDeletion(characterCount: count)
        feedback?.deleteKey(isRepeat: false)
        scheduleDocumentSync()
    }

    func kaomojiPanelDidTapClose(_ panel: KaomojiPanelView) {
        feedback?.modeKey()
        dismissKaomojiPanel()
        modeMachine.handle(.pageRequested(.letters))
        rebuildLayout()
    }
}

extension AuraKeyboardController: ReflectCardViewDelegate {

    func reflectCardDidRequestDismiss(_ card: ReflectCardView) {
        hideReflectCard(animated: true)
    }

    func reflectCardDidComplete(_ card: ReflectCardView) {
        hideReflectCard(animated: true)
    }
}

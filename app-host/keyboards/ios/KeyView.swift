//
//  KeyView.swift
//  AuraKeyboard
//
//  One key. Owns its hit target, its touch-down highlight, and (for backspace)
//  repeat-on-hold.
//
//  ------------------------------------------------------------------------
//  HIT TARGETS
//  ------------------------------------------------------------------------
//  The view's frame is the whole layout *slot*. The visible cap is drawn inset
//  inside it (`capInset`). So the tappable area is larger than the thing the
//  user sees, exactly as the system keyboard does — that gap is most of why
//  Apple's keyboard feels accurate. Additionally `point(inside:with:)` extends
//  the target upward by `verticalTouchSlop`, because thumbs land low.
//
//  ------------------------------------------------------------------------
//  TIMERS AND RETAIN CYCLES
//  ------------------------------------------------------------------------
//  `Timer.scheduledTimer(target:selector:...)` retains its target and is the
//  classic keyboard-extension leak: the run loop holds the timer, the timer
//  holds the key, the key holds the controller, and nothing is ever released
//  when the keyboard is dismissed. This file uses only the *block* form with
//  `[weak self]`, so the ownership chain is run loop → timer → block → (weak)
//  self and there is no cycle. Timers are additionally invalidated in
//  `endTracking`, `cancelTracking`, `willMove(toWindow:)` and `deinit` — a live
//  timer in a dismissed keyboard is a battery bug even without a cycle.
//
//  ------------------------------------------------------------------------
//  MEMORY
//  ------------------------------------------------------------------------
//  Per key: 1 UIControl + 1 CALayer (the cap) + 1 UILabel, and a UIImageView
//  only for the six symbol keys. ~36 keys → ~80 objects, well under 100 KB.
//  The cap is a CALayer rather than a UIView specifically to avoid 36 extra
//  view objects and their gesture/accessibility machinery.
//

#if canImport(UIKit)
import UIKit

protocol KeyViewDelegate: AnyObject {
    /// Finger went down. Use for feedback; do not mutate the document here
    /// unless `spec.action.firesOnTouchDown`. `point` is the raw touch location
    /// in the KeyboardView's coordinate space (the same space the layout solves
    /// key frames in), so the autocorrect spatial model can score where the
    /// finger actually landed.
    func keyView(_ keyView: KeyView, didTouchDown spec: KeySpec, at point: CGPoint)
    /// The key's action should be performed.
    func keyView(_ keyView: KeyView, didActivate spec: KeySpec, isRepeat: Bool)
    /// The space bar has been held long enough to become a trackpad. Feedback
    /// and the blank-key visual belong here; no text changes.
    func keyViewDidArmCursorDrag(_ keyView: KeyView)
    /// The user is dragging on the armed space bar. `move` carries the caret
    /// movement owed right now — characters (positive = toward the document
    /// end) and lines (positive = down). Only emitted for the space key when
    /// `KeyboardView.enableSpaceCursorDrag` is on. See `SpaceCursorDrag`.
    func keyView(_ keyView: KeyView, didDragCursor move: SpaceCursorDrag.Move)
    /// The trackpad ended — the finger lifted or the touch was cancelled.
    func keyViewDidEndCursorDrag(_ keyView: KeyView)
}

final class KeyView: UIControl {

    // MARK: Tunables

    /// Delay before auto-repeat starts. iOS uses ~0.4–0.5 s.
    static let repeatInitialDelay: TimeInterval = 0.45
    /// Repeat period once started.
    static let repeatInterval: TimeInterval = 0.10
    /// Faster period after the user has clearly committed to holding.
    static let repeatAcceleratedInterval: TimeInterval = 0.05
    /// How long at the normal rate before accelerating.
    static let repeatAccelerateAfter: TimeInterval = 1.5
    /// Hard stop. Nobody means to delete 600 characters.
    static let repeatMaximumEvents = 250

    /// Extra touch area above the cap, in points.
    static let verticalTouchSlop: CGFloat = 6

    // MARK: State

    weak var delegate: KeyViewDelegate?
    private(set) var spec: KeySpec
    private var theme: KeyboardTheme

    private let capLayer = CALayer()
    private let titleLabel = UILabel()
    private var symbolView: UIImageView?

    private var repeatTimer: Timer?
    private var repeatCount = 0
    private var repeatStartedAt: Date?
    private var didFireOnTouchDown = false

    /// Live state for space-bar-drag caret navigation. Only used while this key
    /// is the space bar and `KeyboardView.enableSpaceCursorDrag` is on; inert
    /// otherwise. Anchored/updated in this key's own coordinate space.
    private var spaceDrag = SpaceCursorDrag()

    /// Fires when the space bar has been held long enough to become a trackpad.
    ///
    /// The drag core can arm itself from the timestamps it is given, but only
    /// when the finger moves — and the whole point of the gesture is that the
    /// finger is holding still. This timer is what makes the trackpad engage,
    /// and be felt, at the half-second mark whether or not anything moves.
    private var holdTimer: Timer?

    /// Where the finger is, so the timer can re-anchor the drag there.
    private var lastTouchPoint: CGPoint = .zero

    /// While the trackpad is engaged the whole keyboard blanks its glyphs, as
    /// the system keyboard does. Set by `KeyboardView` across every key.
    var blanksTitleForTrackpad = false {
        didSet {
            guard blanksTitleForTrackpad != oldValue else { return }
            applyTitleVisibility()
        }
    }

    /// This key participates in drag-to-move-caret: it is the space bar and the
    /// feature is enabled. When true, the key fires a space on *release* (iff the
    /// finger never moved the caret), matching the system keyboard, instead of on
    /// touch-down — that is the only way a drag can suppress the space.
    private var isCursorDragKey: Bool {
        guard KeyboardView.enableSpaceCursorDrag else { return false }
        if case .space = spec.action { return true }
        return false
    }

    /// True when the current touch was routed here by `KeyboardView`'s
    /// container-level Bayesian arbitration rather than by this view's own
    /// `point(inside:)`. When it is, the touch-down point can legitimately sit
    /// in an inter-row gap outside this key's own slot, so tracking uses a
    /// generous commit region (see `touchIsWithinCommitRegion`) — otherwise the
    /// key would refuse to commit a tap the container already assigned to it.
    private var arbitratedTouch = false

    /// How many container-dispatched touches are currently down on this key
    /// (`KeyboardView.useUnifiedTouchDispatch`). More than one is the fast
    /// "ll"/"ss" case UIControl silently dropped — see `containerPressBegan`.
    private var containerPressCount = 0

    private var capInset: UIEdgeInsets = UIEdgeInsets(top: 4, left: 3, bottom: 4, right: 3)
    private var cornerRadius: CGFloat = 5

    // MARK: Init

    init(spec: KeySpec, theme: KeyboardTheme) {
        self.spec = spec
        self.theme = theme
        super.init(frame: .zero)

        isMultipleTouchEnabled = false
        backgroundColor = .clear
        // The cap is a plain layer: no view, no gesture recognisers, no
        // accessibility element of its own.
        capLayer.cornerCurve = .continuous
        // 2026-08-11 (#208): shadow configured per OS era in `refreshShadow()`,
        // not hardcoded here — iOS 26 (Liquid Glass) keys are shadowless; older
        // iOS gets a subtle black edge, not the opaque mid-gray line that read
        // wrong in light mode.
        capLayer.shadowOffset = CGSize(width: 0, height: 1)
        capLayer.shadowRadius = 0
        layer.addSublayer(capLayer)

        titleLabel.textAlignment = .center
        titleLabel.isUserInteractionEnabled = false
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.55
        titleLabel.baselineAdjustment = .alignCenters
        titleLabel.lineBreakMode = .byClipping
        addSubview(titleLabel)

        isAccessibilityElement = true
        accessibilityTraits = [.keyboardKey]

        apply(spec: spec, theme: theme)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("KeyView is code-only")
    }

    deinit {
        stopRepeat()
        holdTimer?.invalidate()
    }

    // MARK: Configuration

    /// Re-point an existing key at a new spec. Called on every shift toggle;
    /// must not allocate views when the label kind is unchanged.
    func apply(spec: KeySpec, theme: KeyboardTheme) {
        self.spec = spec
        self.theme = theme

        switch spec.label {
        case let .text(text):
            symbolView?.isHidden = true
            titleLabel.isHidden = false
            titleLabel.text = text
        case let .symbol(symbol):
            titleLabel.isHidden = true
            let view = ensureSymbolView()
            view.isHidden = false
            view.image = UIImage(systemName: symbol.rawValue)
        }

        accessibilityLabel = spec.accessibilityLabel
        accessibilityHint = spec.accessibilityHint

        applyTitleVisibility()
        refreshFonts()
        refreshColors()
        setNeedsLayout()
    }

    /// Shows or hides this key's glyph. While the space bar is acting as a
    /// trackpad every key blanks, which is both what the system keyboard does
    /// and the only signal the user gets that the mode is live.
    private func applyTitleVisibility() {
        switch spec.label {
        case .text:
            titleLabel.isHidden = blanksTitleForTrackpad
            symbolView?.isHidden = true
        case .symbol:
            titleLabel.isHidden = true
            symbolView?.isHidden = blanksTitleForTrackpad
        }
    }

    func apply(theme: KeyboardTheme) {
        self.theme = theme
        refreshColors()
    }

    private func ensureSymbolView() -> UIImageView {
        if let existing = symbolView { return existing }
        let view = UIImageView()
        view.contentMode = .center
        view.isUserInteractionEnabled = false
        addSubview(view)
        symbolView = view
        return view
    }

    // MARK: Appearance

    /// Key labels scale with Dynamic Type but are clamped: an unclamped
    /// accessibility size would push "return" off the key and break the grid.
    /// The reflect card and the suggestion bar scale without a clamp.
    func refreshFonts() {
        let base: CGFloat = spec.usesCompactLabel ? 15 : 22
        let cap: CGFloat = spec.usesCompactLabel ? 20 : 28
        let font = UIFont.systemFont(ofSize: base, weight: .regular)
        titleLabel.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: font, maximumPointSize: cap)

        let symbolSize = UIFontMetrics(forTextStyle: .body)
            .scaledValue(for: spec.usesCompactLabel ? 16 : 19)
        symbolView?.preferredSymbolConfiguration =
            UIImage.SymbolConfiguration(pointSize: min(symbolSize, 24), weight: .regular)
    }

    private func refreshColors() {
        capLayer.backgroundColor = theme.background(for: spec.style, highlighted: isHighlighted).cgColor
        refreshShadow()
        let foreground = theme.foreground(for: spec.style)
        titleLabel.textColor = foreground
        symbolView?.tintColor = foreground
    }

    /// 2026-08-11 (#208): the key-cap bottom edge, matched to what the system
    /// keyboard actually renders. On iOS 26 (Liquid Glass) the system keys are
    /// shadowless — a shadow reads as wrong against the glass — so drop it
    /// entirely. On older iOS, keep the classic 1pt bottom edge but as a subtle
    /// BLACK shadow (0.30 alpha light / 0.70 alpha dark, per KeyboardKit's own
    /// asset), not the opaque mid-gray that showed as a hard line on white keys.
    private func refreshShadow() {
        if Self.isLiquidGlassEra {
            capLayer.shadowOpacity = 0
            return
        }
        capLayer.shadowColor = UIColor.black.cgColor
        capLayer.shadowOpacity = theme.style == .dark ? 0.70 : 0.30
        capLayer.shadowRadius = 0
        capLayer.shadowOffset = CGSize(width: 0, height: 1)
    }

    /// iOS 26+ (the first "Liquid Glass" release; there was no iOS 19–25).
    /// Checked at runtime, SDK-independent — matches KeyboardKit's own
    /// `majorVersion > 18` test and compiles under the older build SDK.
    static let isLiquidGlassEra = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            if isHighlighted {
                // Touch-DOWN stays instant, deliberately. This is the one
                // moment any perceived delay directly reads as the keyboard
                // lagging behind a finger — see the history this comment
                // used to carry: "a 0.25 s fade on a key press reads as lag."
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                refreshColors()
                CATransaction.commit()
            } else {
                // Touch-UP is instant too. This used to run a 120 ms easeOut
                // fade (design-system.md §9.2 `motion.micro`), but at real
                // typing speed keys arrive ~125 ms apart — the previous key
                // was still fading while the next went down, and two or three
                // keys mid-fade at once is exactly the "smeared/muddy"
                // signature the founder reported (latency audit finding #4).
                // The system keyboard snaps its character keys back; so do we.
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                refreshColors()
                CATransaction.commit()
            }
        }
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let cap = bounds.inset(by: capInset)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        capLayer.frame = cap
        capLayer.cornerRadius = cornerRadius
        // An explicit shadowPath keeps the shadow off the offscreen-render path.
        capLayer.shadowPath = UIBezierPath(roundedRect: capLayer.bounds,
                                           cornerRadius: cornerRadius).cgPath
        CATransaction.commit()
        titleLabel.frame = cap
        symbolView?.frame = cap
    }

    /// Tune the cap inset and corner radius for the current metrics. Called by
    /// `KeyboardView` so every key agrees.
    func applyMetrics(capInset: UIEdgeInsets, cornerRadius: CGFloat) {
        self.capInset = capInset
        self.cornerRadius = cornerRadius
        setNeedsLayout()
    }

    /// Extend the hit area upward. Horizontal slop is unnecessary because
    /// adjacent slots already abut. Used only when container-level Bayesian
    /// arbitration is off (`KeyboardView.useBayesianHitTesting == false`); when
    /// it is on, `KeyboardView.hitTest` selects the key and this is bypassed.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: 0, dy: -Self.verticalTouchSlop).contains(point)
    }

    /// Whether a still-tracking touch should keep this key highlighted and, on
    /// lift, commit it. For a container-arbitrated touch this is a generous
    /// region — the key's slot expanded by roughly its own size on every edge —
    /// so a touch-down in the gap between rows still commits, while a deliberate
    /// slide well clear of the key cancels. For a self-hit-tested touch it is
    /// the same narrow region `point(inside:)` uses.
    private func touchIsWithinCommitRegion(_ point: CGPoint) -> Bool {
        if arbitratedTouch {
            return bounds.insetBy(dx: -bounds.width, dy: -bounds.height).contains(point)
        }
        return self.point(inside: point, with: nil)
    }

    // MARK: Container-dispatched presses
    //
    // `KeyboardView.useUnifiedTouchDispatch`: the container owns every touch
    // (multitouch-enabled, one Bayesian arbitration per touch-down) and drives
    // keys through these methods instead of UIControl tracking. The reason this
    // path exists: UIControl tracks exactly ONE touch, and a `KeyView` with
    // `isMultipleTouchEnabled = false` never even receives a second touch that
    // lands on it while the first is still down — so fast same-key sequences
    // ("ll", "ss", rolled double taps) silently lost their second press. That
    // was the founder's "the keyboard fully doesn't pick up a key press"
    // (docs/research/touch-accuracy-models.md R1; the AOSP keyboard family runs
    // one tracker per pointer for exactly this reason). Commit-on-touch-down
    // makes the fix simple: a second touch on the same key just fires again.

    func containerPressBegan(_ touch: UITouch) {
        containerPressCount += 1
        let tapPoint = superview.map { touch.location(in: $0) } ?? touch.location(in: self)

        guard containerPressCount == 1 else {
            // Second finger on the SAME key while the first is down. Fire the
            // key again for touch-down actions; visual state is already
            // pressed, and the press count keeps the highlight honest.
            if !isCursorDragKey, spec.action.firesOnTouchDown {
                delegate?.keyView(self, didTouchDown: spec, at: tapPoint)
                delegate?.keyView(self, didActivate: spec, isRepeat: false)
            }
            return
        }

        arbitratedTouch = true
        isHighlighted = true
        didFireOnTouchDown = false
        delegate?.keyView(self, didTouchDown: spec, at: tapPoint)

        if isCursorDragKey {
            beginCursorDrag(touch)
            return
        }
        if spec.action.firesOnTouchDown {
            didFireOnTouchDown = true
            delegate?.keyView(self, didActivate: spec, isRepeat: false)
        }
        if spec.action.repeatsWhenHeld {
            startRepeat()
        }
    }

    func containerPressMoved(_ touch: UITouch) {
        guard containerPressCount > 0 else { return }

        if isCursorDragKey {
            continueCursorDrag(touch)
            return
        }
        let inside = touchIsWithinCommitRegion(touch.location(in: self))
        if inside != isHighlighted {
            isHighlighted = inside
            if !inside { stopRepeat() }
        }
    }

    func containerPressEnded(_ touch: UITouch) {
        guard containerPressCount > 0 else { return }
        containerPressCount -= 1
        // Another finger is still holding this key down — keep its state.
        guard containerPressCount == 0 else { return }

        stopRepeat()
        if isCursorDragKey {
            let movedCaret = endCursorDrag()
            arbitratedTouch = false
            if !movedCaret {
                delegate?.keyView(self, didActivate: spec, isRepeat: false)
            }
            return
        }

        let wasInside = touchIsWithinCommitRegion(touch.location(in: self))
        isHighlighted = false
        if wasInside, !didFireOnTouchDown {
            delegate?.keyView(self, didActivate: spec, isRepeat: false)
        }
        didFireOnTouchDown = false
        arbitratedTouch = false
    }

    func containerPressCancelled(_ touch: UITouch) {
        guard containerPressCount > 0 else { return }
        containerPressCount -= 1
        guard containerPressCount == 0 else { return }
        stopRepeat()
        endCursorDrag()
        isHighlighted = false
        didFireOnTouchDown = false
        arbitratedTouch = false
    }

    // MARK: Touch tracking

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        // super is called so UIControl still dispatches its own .touchDown /
        // .touchUpInside actions — the globe key relies on them to reach
        // `handleInputModeList(from:with:)`.
        _ = super.beginTracking(touch, with: event)
        arbitratedTouch = KeyboardView.useBayesianHitTesting
        isHighlighted = true
        didFireOnTouchDown = false
        // Report the touch in the KeyboardView's coordinate space (this key's
        // superview) so the autocorrect spatial model and the key frames share
        // one space.
        let tapPoint = superview.map { touch.location(in: $0) } ?? touch.location(in: self)
        delegate?.keyView(self, didTouchDown: spec, at: tapPoint)

        if isCursorDragKey {
            // Space bar in drag mode: start the hold clock and wait. Do NOT fire
            // the space now — release decides (a tap types it; a drag does not).
            beginCursorDrag(touch)
            return true
        }

        if spec.action.firesOnTouchDown {
            didFireOnTouchDown = true
            delegate?.keyView(self, didActivate: spec, isRepeat: false)
        }
        if spec.action.repeatsWhenHeld {
            startRepeat()
        }
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        _ = super.continueTracking(touch, with: event)

        if isCursorDragKey {
            // Track anywhere — once armed the finger legitimately leaves the
            // space bar and roams the whole keyboard, which is now a trackpad.
            continueCursorDrag(touch)
            return true
        }

        let inside = touchIsWithinCommitRegion(touch.location(in: self))
        if inside != isHighlighted {
            isHighlighted = inside
            if !inside { stopRepeat() }
        }
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        stopRepeat()

        if isCursorDragKey {
            let movedCaret = endCursorDrag()
            arbitratedTouch = false
            // A drag that moved the caret consumes the touch — no space. A hold
            // that never moved it is just a slow press: type the space, because
            // a press that produces nothing is a press the user has lost.
            if !movedCaret {
                delegate?.keyView(self, didActivate: spec, isRepeat: false)
            }
            super.endTracking(touch, with: event)
            return
        }

        let wasInside = touch.map { touchIsWithinCommitRegion($0.location(in: self)) } ?? false
        isHighlighted = false
        if wasInside, !didFireOnTouchDown {
            delegate?.keyView(self, didActivate: spec, isRepeat: false)
        }
        didFireOnTouchDown = false
        arbitratedTouch = false
        super.endTracking(touch, with: event)
    }

    // MARK: Space-bar trackpad

    /// Touch-down on the space bar: start the hold clock. Nothing is armed yet
    /// and nothing moves — a quick tap must still be a plain space.
    private func beginCursorDrag(_ touch: UITouch) {
        let point = touch.location(in: self)
        lastTouchPoint = point
        spaceDrag.begin(at: (x: Double(point.x), y: Double(point.y)),
                        at: touch.timestamp)

        holdTimer?.invalidate()
        // `touch.timestamp` and Timer share the same clock domain closely enough
        // for a half-second hold; the core re-checks the duration itself, so a
        // late timer can never arm early.
        let timer = Timer(timeInterval: spaceDrag.holdDuration, repeats: false) { [weak self] _ in
            guard let self else { return }
            let p = self.lastTouchPoint
            guard self.spaceDrag.arm(at: (x: Double(p.x), y: Double(p.y))) else { return }
            self.isHighlighted = true
            self.delegate?.keyViewDidArmCursorDrag(self)
        }
        RunLoop.main.add(timer, forMode: .common)
        holdTimer = timer
    }

    private func continueCursorDrag(_ touch: UITouch) {
        let point = touch.location(in: self)
        lastTouchPoint = point
        let move = spaceDrag.update(to: (x: Double(point.x), y: Double(point.y)),
                                    at: touch.timestamp)
        if spaceDrag.isArmed, holdTimer != nil {
            // The core armed itself from the clock before the timer fired.
            holdTimer?.invalidate()
            holdTimer = nil
            isHighlighted = true
            delegate?.keyViewDidArmCursorDrag(self)
        }
        if !move.isEmpty { delegate?.keyView(self, didDragCursor: move) }
        // Stays lit for the whole gesture: pressed while holding, and the live
        // trackpad surface once armed.
        if !isHighlighted { isHighlighted = true }
    }

    /// Tear the gesture down. Returns whether the caret actually moved, which
    /// is the only thing that may suppress the space.
    @discardableResult
    private func endCursorDrag() -> Bool {
        holdTimer?.invalidate()
        holdTimer = nil
        let wasArmed = spaceDrag.isArmed
        let movedCaret = spaceDrag.didMoveCaret
        spaceDrag.end()
        isHighlighted = false
        if wasArmed { delegate?.keyViewDidEndCursorDrag(self) }
        return movedCaret
    }

    override func cancelTracking(with event: UIEvent?) {
        stopRepeat()
        endCursorDrag()
        isHighlighted = false
        didFireOnTouchDown = false
        arbitratedTouch = false
        super.cancelTracking(with: event)
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            stopRepeat()
            endCursorDrag()
            isHighlighted = false
            containerPressCount = 0
        }
    }

    // MARK: Repeat

    private func startRepeat() {
        stopRepeat()
        repeatCount = 0
        repeatStartedAt = Date()
        // Block form + [weak self]: no retain cycle. See the file header.
        let timer = Timer(timeInterval: Self.repeatInitialDelay, repeats: false) { [weak self] _ in
            self?.beginSustainedRepeat()
        }
        // .common so the timer still fires while UIKit is tracking the touch.
        RunLoop.main.add(timer, forMode: .common)
        repeatTimer = timer
    }

    private func beginSustainedRepeat() {
        repeatTimer?.invalidate()
        let timer = Timer(timeInterval: Self.repeatInterval, repeats: true) { [weak self] _ in
            self?.fireRepeat()
        }
        RunLoop.main.add(timer, forMode: .common)
        repeatTimer = timer
    }

    private func fireRepeat() {
        guard isHighlighted, isTracking || containerPressCount > 0 else { stopRepeat(); return }
        repeatCount += 1
        guard repeatCount <= Self.repeatMaximumEvents else { stopRepeat(); return }

        delegate?.keyView(self, didActivate: spec, isRepeat: true)

        // Accelerate once the hold is unambiguous.
        if let started = repeatStartedAt,
           Date().timeIntervalSince(started) > Self.repeatAccelerateAfter,
           let current = repeatTimer,
           current.timeInterval > Self.repeatAcceleratedInterval {
            current.invalidate()
            let faster = Timer(timeInterval: Self.repeatAcceleratedInterval, repeats: true) { [weak self] _ in
                self?.fireRepeat()
            }
            RunLoop.main.add(faster, forMode: .common)
            repeatTimer = faster
        }
    }

    private func stopRepeat() {
        repeatTimer?.invalidate()
        repeatTimer = nil
        repeatCount = 0
        repeatStartedAt = nil
    }
}
#endif

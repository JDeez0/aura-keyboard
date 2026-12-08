//
//  KeyboardView.swift
//  AuraKeyboard
//
//  The grid of keys. Owns view reuse and the layout pass; owns no state that
//  the controller does not also know about.
//
//  Layout is manual (`layoutSubviews` + `KeyboardLayoutSolver`) rather than
//  Auto Layout. Reasons, in order:
//    * ~36 keys × 4 constraints each is ~150 constraints re-solved on every
//      rotation and every keyboard appearance, inside a 30–50 MB process.
//    * The solver is then pure arithmetic and unit-testable on Linux.
//    * Nothing here needs the constraint engine's expressiveness — the grid is
//      a weighted flow, which is 20 lines of arithmetic.
//
//  Memory: the view hierarchy is one UIView + ~36 KeyViews. Peak transient
//  allocation is one `[[LayoutRect]]` (~36 × 32 bytes) per layout pass.
//

#if canImport(UIKit)
import UIKit

protocol KeyboardViewDelegate: AnyObject {
    func keyboardView(_ view: KeyboardView, didTouchDown spec: KeySpec, at point: CGPoint)
    func keyboardView(_ view: KeyboardView, didActivate spec: KeySpec, isRepeat: Bool)
    /// The globe key needs the *control* so the controller can attach
    /// `handleInputModeList(from:with:)`, which is the only way to get
    /// long-press-to-choose-a-keyboard.
    func keyboardView(_ view: KeyboardView, didCreateNextKeyboardControl control: UIControl)
    /// The space bar became a trackpad — half a second of hold. Feedback only.
    func keyboardViewDidArmCursorDrag(_ view: KeyboardView)
    /// Space-bar drag wants to move the caret by `steps` characters right now
    /// (positive = toward the document end). See `SpaceCursorDrag`.
    func keyboardView(_ view: KeyboardView, didDragCursorBy steps: Int)
    /// The trackpad ended.
    func keyboardViewDidEndCursorDrag(_ view: KeyboardView)
}

/// 2026-08-09: the doc comment this replaced claimed `UIInputViewAudioFeedback`
/// "has to be adopted by the input view itself, not by a subview" and that
/// `AuraKeyboardController` "installs one of these as its `inputView`" — neither
/// half of that was ever actually true in this codebase (nothing ever
/// constructed or installed an `AuraInputView`; `README.md`'s own known-gaps
/// table has long flagged the resulting silent key clicks). Real, working,
/// shipped counter-evidence found during KNOWN-12 research: `lime-ime/limeime`
/// adopts this protocol directly on its `KeyboardView` — a plain `UIView`
/// *subview* added to the controller's `view`, structurally identical to how
/// Aura's own `KeyboardView` is used — not on a dedicated `UIInputView`. See
/// `KeyboardView`'s conformance below, which is the actual fix; `AuraInputView`
/// is kept only because nothing else in this file references it and deleting
/// dead code isn't this pass's job — it is not installed anywhere and has no
/// effect.
final class AuraInputView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}


final class KeyboardView: UIView, KeyViewDelegate, UIInputViewAudioFeedback {
    /// Matches `lime-ime/limeime`'s real, shipped pattern exactly (its own
    /// `KeyboardView`, also a plain `UIView` subview, adopts this the same
    /// way) — see the comment on `AuraInputView` above for why this replaced
    /// the previous (untested, never-wired-up) approach.
    var enableInputClicksWhenVisible: Bool { true }

    weak var delegate: KeyboardViewDelegate?

    private(set) var layoutModel: KeyboardLayout
    private(set) var theme: KeyboardTheme
    var idiom: DeviceIdiom = .phone

    private var keyViews: [[KeyView]] = []
    private var metrics: KeyboardMetrics
    private var lastSolvedWidth: CGFloat = -1

    /// The height the grid has been given by the controller, when it is less
    /// than the grid naturally wants. Set only while a container is shorter
    /// than the content (gh#276: 216 pt on the first appearance after a cold
    /// app launch). The grid fits itself to it by giving up padding and row
    /// spacing — **never** by shrinking a cap, because the hosting layer
    /// forwards touches by the stock layout (#219).
    var heightBudget: CGFloat?

    /// 2026-08-11 (Track K, #189): container-owned Bayesian hit arbitration.
    /// When true, `hitTest(_:with:)` ranks ALL keys by Bayesian Touch Distance
    /// (`TouchDecoder`) and routes the touch to the single most-likely key,
    /// instead of letting each `KeyView` answer `point(inside:)` independently
    /// and letting UIKit break the resulting slop-overlap ties arbitrarily.
    /// This is the "score taps, don't box them" fix the research calls the
    /// single biggest accuracy lever. Gated so a device test is single-variable
    /// and instantly revertible — this is exactly the touch-registration axis a
    /// past change (KNOWN-12 TAMIC attempts) regressed, so it earns the caution.
    static let useBayesianHitTesting = true

    /// 2026-08-12 (dropped-presses report): the container owns EVERY touch.
    /// UIControl tracking is one-touch-per-control, and a `KeyView` with
    /// `isMultipleTouchEnabled = false` never receives a second touch that
    /// lands on it while the first is down — so fast same-key sequences
    /// ("ll", "ss") silently lost the second press, the verified loss class in
    /// docs/research/touch-accuracy-models.md (R1; AOSP runs one tracker per
    /// pointer for this reason). When true: `hitTest` returns SELF for the key
    /// grid (globe excepted — it needs real UIControl events for
    /// `handleInputModeList`), `touchesBegan/Moved/Ended/Cancelled` arbitrate
    /// each touch with the same Bayesian chooser and drive keys through
    /// `containerPress*`. Single-variable, instantly revertible.
    static let useUnifiedTouchDispatch = true

    /// How far above the key grid a touch is still routed to the top row when
    /// unified dispatch is on. The suggestion bar's EMPTY regions pass touches
    /// through (`SuggestionBarView.hitTest`), and without this band those
    /// touches died in a strip the system keyboard treats as key surface —
    /// dead-zone class R3 in docs/research/touch-accuracy-models.md.
    static let topTouchSlop: CGFloat = 10

    /// Per-touch key assignment for unified dispatch. A touch is arbitrated
    /// ONCE at touch-down; the key then tracks it to the end (Apple-style —
    /// keys commit where the finger went down, sliding does not retarget).
    private var touchAssignments: [UITouch: KeyView] = [:]

    /// Hold the space bar half a second, then drag to move the caret (the iOS
    /// system gesture; math in `SpaceCursorDrag`). ON since 2026-08-14.
    ///
    /// This moves the space bar from fire-on-touch-down to fire-on-release — the
    /// only way a drag can suppress the typed space — so it is a real change to
    /// how space feels, and it is the one thing to watch on device. The space is
    /// suppressed ONLY when the caret actually moved: a hold that goes nowhere
    /// still types, so no press is ever lost.
    ///
    /// Single-variable, instantly revertible, exactly like `useBayesianHitTesting`.
    static var enableSpaceCursorDrag = true

    /// Flat (keyView, touch-frame) index for the current layout, rebuilt each
    /// layout pass. The touch-frame tiles the full surface — a key's frame is
    /// its layout slot, which abuts its neighbours, so every point over the
    /// grid resolves to some key with no dead zones.
    private var hitTargets: [(view: KeyView, frame: CGRect)] = []

    /// 2026-08-11 (#207): on iOS 26 the system draws a translucent Liquid Glass
    /// background behind the keyboard, and the top/bottom chrome bars are that
    /// same material. Painting an opaque colour over it mismatches the chrome in
    /// any host where content shows through the glass (Safari, etc.) — matching
    /// only by luck in a plain light host. The fix, per the iOS-26 developer
    /// consensus and KeyboardKit's own default (a `nil`/clear keyboard
    /// background), is to paint the key grid and suggestion bar CLEAR so the
    /// system surface shows through and matches by construction. Shipped `true`;
    /// flip to restore the opaque fill if a host is ever found with no system
    /// backing behind a clear keyboard.
    static let useSystemChromeBackground = true

    /// The colour the key grid / suggestion bar should paint as their own
    /// background. Clear when riding the system's Liquid Glass surface; the
    /// opaque theme colour only under Reduce Transparency, where the system
    /// draws no glass and a solid fallback is correct.
    static func resolvedChromeBackground(_ theme: KeyboardTheme) -> UIColor {
        // iOS 26: the system draws the ENTIRE rounded keyboard surface behind the
        // extension's inset content — including an opaque neutral surface under
        // Reduce Transparency, and the host's Liquid-Glass tint (e.g. Gemini's
        // blue). There is no API to read or reproduce that surface, so the only
        // way to match every host app AND every setting (transparency on/off,
        // light/dark, tinted host) is to paint NOTHING and let it show through —
        // clear even under Reduce Transparency. Painting our own gray both can't
        // track the host tint and leaves a square-corner seam inside the system's
        // rounded container (founder-observed at the curved screen edge). Verified
        // via Apple Developer Forums 793686 / 800971; full analysis in
        // docs/research/keyboard-background-architecture.md.
        let isOS26OrLater = ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0))
        // NEAR-clear here too, never .clear — 2026-08-14. Returning .clear on
        // iOS 26 quietly reintroduced the exact delivery-loss root cause the
        // pre-26 branch below documents: the render server hit-tests the
        // composited layer tree per-context BEFORE any process is consulted,
        // and fully-transparent pixels resolve to the context underneath — the
        // host app. The 2026-08-14 counted test measured the consequence: 22 of
        // 40 presses delivered to MobileNotes, never to this process. The
        // 2026-08-12 slow-tap probe device-verified that alpha 0.05 delivers
        // (5/5) where 0.0 loses.
        //
        // The veil's COLOUR is what took a second pass. It was mid-gray
        // (white 0.5), and mid-gray lightens a dark surface and darkens a light
        // one, so the key area never matched the system bars above and below it
        // — in either appearance, in every app. Measured on device 2026-08-14
        // (Notes, light): system chrome (209,211,217), our region (205,207,212).
        // white-0.5-at-5% over (209,211,217) predicts exactly that. The veil was
        // the entire mismatch.
        //
        // The fix is not less alpha — that is the touch fix, and it stays. It is
        // to stop the veil being a colour at all. Painting it in our best
        // estimate of the surface it covers makes it self-cancelling: over a
        // neutral host the composite is the chrome colour exactly, and any error
        // in the estimate is attenuated to 5% of itself, so even a hard-tinted
        // host (Gemini blue, (45,47,65)) lands within one level. See
        // docs/research/keyboard-background-architecture.md.
        //
        // Pre-26: the system draws no surface behind the extension, so we must —
        // near-clear when transparency is allowed, opaque calibrated gray under
        // Reduce Transparency (see KeyboardTheme.keyboardBackground for the
        // calibration).
        //
        // NEAR-clear in both branches, deliberately never `.clear` — the
        // delivery-loss root cause (2026-08-12, slow-tap probe): the host-side
        // layer carrying this hosted keyboard passes touches THROUGH
        // fully-transparent pixels to the app behind it. With a 0-alpha
        // background, every tap that landed between key caps or on a cap's
        // inset margin vanished before reaching this process (5/5 slow taps
        // left of Q on the opaque cap delivered; 4/5 in the transparent G–H gap
        // and 5/5 on the space bar's transparent bottom inset were swallowed —
        // measured at one tap per second, so no speed effect). Near-zero alpha
        // is visually imperceptible over the system glass but makes the surface
        // touch-carrying. 0.02 improved but did not eliminate the G–H dead spot
        // (founder retest) → 0.05.
        //
        // 2026-08-15: the CHOICE between those two outcomes moved to
        // `KeyboardChromePolicy`, which is pure Swift and therefore tested on
        // Linux — this file imports UIKit and is excluded from that package, so
        // until now the most-reverted decision in the product had no test. The
        // outcomes and the configurations that reach them are unchanged; this
        // function is now the mapping from the answer to a UIColor, nothing more.
        let environment = KeyboardChromePolicy.Environment(
            isOS26OrLater: isOS26OrLater,
            reduceTransparency: UIAccessibility.isReduceTransparencyEnabled,
            useSystemChromeBackground: useSystemChromeBackground)
        switch KeyboardChromePolicy.paint(for: environment) {
        case .tintedVeil: return theme.keyboardBackground.withAlphaComponent(touchCarryingAlpha)
        case .opaque:     return theme.keyboardBackground
        }
    }

    /// How opaque the keyboard's own background has to be for the render server
    /// to route touches over it to THIS process instead of the host app.
    ///
    /// Device-measured, not chosen: 0.0 loses presses outright (22 of 40 went to
    /// MobileNotes), 0.02 left a dead spot between G and H, 0.05 delivers 40/40.
    /// It is the reason the keyboard cannot simply be `.clear`, and it must not
    /// be lowered to chase a colour match — the colour is fixed by tinting the
    /// veil to match its backdrop instead, which costs no alpha at all.
    static let touchCarryingAlpha: CGFloat = 0.05

    // MARK: Init

    init(layout: KeyboardLayout, theme: KeyboardTheme, idiom: DeviceIdiom) {
        self.layoutModel = layout
        self.theme = theme
        self.idiom = idiom
        self.metrics = KeyboardMetrics.metrics(containerWidth: 0, idiom: idiom, isLandscape: false)
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        // 2026-08-11 (#207): clear so the system's Liquid Glass keyboard surface
        // shows through and matches the top/bottom chrome bars. See
        // `resolvedChromeBackground`. (Was opaque `theme.keyboardBackground`, a
        // 2026-08-09 KNOWN-12 stopgap that is now the cause of the Safari
        // chrome mismatch — safe to reverse since arm B corrected the container
        // sizing that stopgap was compensating for.)
        backgroundColor = Self.resolvedChromeBackground(theme)
        rebuildKeyViews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("KeyboardView is code-only")
    }

    // MARK: Public API

    /// Install a new layout. Reuses the existing key views when the structure
    /// is unchanged (every shift toggle), which makes case switching
    /// allocation-free.
    func setLayout(_ layout: KeyboardLayout) {
        let canReuse = layout.structureSignature == layoutModel.structureSignature
        layoutModel = layout
        if canReuse {
            for (rowIndex, row) in layout.rows.enumerated() {
                for (keyIndex, spec) in row.keys.enumerated() {
                    guard rowIndex < keyViews.count, keyIndex < keyViews[rowIndex].count else { continue }
                    let view = keyViews[rowIndex][keyIndex]
                    if view.spec != spec { view.apply(spec: spec, theme: theme) }
                }
            }
            setNeedsLayout()
        } else {
            rebuildKeyViews()
        }
    }

    /// Re-report the globe control to the delegate.
    ///
    /// `rebuildKeyViews()` reports it as it builds, but the first build happens
    /// inside `init`, before the owner has had a chance to assign `delegate`.
    /// The controller calls this once after wiring itself up.
    func reportNextKeyboardControl() {
        for row in keyViews {
            for view in row where view.spec.action == .nextInputMode {
                delegate?.keyboardView(self, didCreateNextKeyboardControl: view)
            }
        }
    }

    func setTheme(_ theme: KeyboardTheme) {
        guard theme.style != self.theme.style else { return }
        self.theme = theme
        backgroundColor = Self.resolvedChromeBackground(theme)
        for row in keyViews { for view in row { view.apply(theme: theme) } }
    }

    func refreshFonts() {
        for row in keyViews { for view in row { view.refreshFonts() } }
        setNeedsLayout()
    }

    /// Height this view wants for the current width. The controller turns this
    /// into the input view's height constraint.
    ///
    /// Includes the safe-area floor, so the requested height grows by whatever
    /// the home indicator is occupying rather than the bottom row being pushed
    /// under it.
    func preferredHeight(forWidth width: CGFloat) -> CGFloat {
        let solved = solvedMetrics(forWidth: width)
        return CGFloat(solved.totalHeight(rowCount: layoutModel.rows.count))
    }

    /// The metrics for this width, fitted to `heightBudget` when one is set.
    /// One place, so the height the controller claims and the frames the grid
    /// draws can never disagree.
    private func solvedMetrics(forWidth width: CGFloat) -> KeyboardMetrics {
        let base = KeyboardMetrics.metrics(containerWidth: Double(width),
                                           idiom: idiom,
                                           isLandscape: isLandscape(width: width),
                                           safeArea: currentSafeArea())
        guard let budget = heightBudget, budget > 0 else { return base }
        return base.fittedToHeight(Double(budget), rowCount: layoutModel.rows.count).metrics
    }

    /// `view.safeAreaInsets` as the pure-model value type.
    ///
    /// Zero until the view is in a window and has been through a layout pass —
    /// documented behaviour, and the iOS shape of the first-frame race Android's
    /// `AuraKeyboardView.onAttachedToWindow` fixes with
    /// `ViewCompat.requestApplyInsets()`. There is no "ask for a fresh dispatch"
    /// call on this platform; `safeAreaInsetsDidChange()` below is the arrival
    /// notification, and re-running the layout and the height there is the whole
    /// remedy.
    private func currentSafeArea() -> LayoutEdgeInsets {
        LayoutEdgeInsets(left: Double(safeAreaInsets.left),
                         right: Double(safeAreaInsets.right),
                         bottom: Double(safeAreaInsets.bottom))
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
        invalidateIntrinsicContentSize()
    }

    override var intrinsicContentSize: CGSize {
        let width = bounds.width > 0 ? bounds.width : UIScreen.main.bounds.width
        return CGSize(width: UIView.noIntrinsicMetric, height: preferredHeight(forWidth: width))
    }

    // MARK: Building

    private func rebuildKeyViews() {
        for row in keyViews { for view in row { view.removeFromSuperview() } }
        keyViews.removeAll(keepingCapacity: true)

        for row in layoutModel.rows {
            var rowViews: [KeyView] = []
            rowViews.reserveCapacity(row.keys.count)
            for spec in row.keys {
                let view = KeyView(spec: spec, theme: theme)
                view.delegate = self
                addSubview(view)
                rowViews.append(view)
                if case .nextInputMode = spec.action {
                    delegate?.keyboardView(self, didCreateNextKeyboardControl: view)
                }
            }
            keyViews.append(rowViews)
        }
        lastSolvedWidth = -1
        setNeedsLayout()
        invalidateIntrinsicContentSize()
    }

    // MARK: Layout

    private func isLandscape(width: CGFloat) -> Bool {
        // Inferred from the container, not from UIDevice: a keyboard in a Slide
        // Over pane on iPad is narrow while the device is landscape, and the
        // layout must follow the container.
        if idiom == .phone {
            return traitCollection.verticalSizeClass == .compact
        }
        if let windowSize = window?.bounds.size, windowSize.height > 0 {
            return windowSize.width > windowSize.height
        }
        return false
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }

        metrics = solvedMetrics(forWidth: bounds.width)

        // 2026-08-11 (founder): bigger keys, tighter gaps. The visible cap now
        // nearly fills its layout slot, so the gap between caps is essentially
        // just the slot spacing (keySpacing/rowSpacing) — not that PLUS a large
        // cap inset, which was double-counting the gap and shrinking every key.
        // At the phone-portrait base (keySpacing 6, rowSpacing 11) this takes
        // the visible horizontal gap from ~12pt to ~7pt and the vertical from
        // ~18pt to ~13pt, enlarging the caps toward the iOS look. Hit targets
        // are unchanged — they tile the full surface via the layout slots — so
        // only the drawn cap grows; accuracy is unaffected. First pass; magnitude
        // is a taste dial to iterate with the founder.
        let capInset = UIEdgeInsets(top: 0,
                                    left: CGFloat(metrics.keySpacing) * 0.05,
                                    bottom: 0,
                                    right: CGFloat(metrics.keySpacing) * 0.05)
        // 9pt on phone matches iOS 26 "Liquid Glass"'s own key corner radius
        // (design-system.md §5.2) — up from 5pt, which was iOS 13-era.
        // The pad value is untouched: no iOS-26 iPad figure exists to
        // converge it against, only the same unverified-since-community-
        // sourced 7pt this file already carried.
        let cornerRadius: CGFloat = idiom == .pad ? 7 : 9

        let frames = KeyboardLayoutSolver.solve(
            layout: layoutModel,
            in: LayoutRect(x: 0, y: 0, width: Double(bounds.width), height: Double(bounds.height)),
            metrics: metrics
        )

        // TILE the slots (2026-08-12, the dead-gap root cause): the solver's
        // rects are separated by keySpacing/rowSpacing gutters that NO view
        // covered — and on iOS 26 a tap on view-less pixels of a hosted
        // keyboard was never delivered to this process at all. Views now tile
        // the full surface; each key's cap inset grows by exactly the amount
        // its slot grew, so the VISUAL keyboard is pixel-identical.
        let tiledFrames = KeyboardLayoutSolver.tile(
            frames,
            in: LayoutRect(x: 0, y: 0, width: Double(bounds.width), height: Double(bounds.height)))

        let scale = max(traitCollection.displayScale, 1)
        hitTargets.removeAll(keepingCapacity: true)
        for (rowIndex, rowFrames) in frames.enumerated() {
            guard rowIndex < keyViews.count else { break }
            for (keyIndex, rect) in rowFrames.enumerated() {
                guard keyIndex < keyViews[rowIndex].count else { break }
                let view = keyViews[rowIndex][keyIndex]
                let tiledRect = tiledFrames[rowIndex][keyIndex]
                // Sub-expressions named explicitly: as one UIEdgeInsets literal
                // this exceeded the type-checker's time budget on Xcode 26.
                let growTop = CGFloat(rect.y - tiledRect.y)
                let growLeft = CGFloat(rect.x - tiledRect.x)
                let growBottom = CGFloat(tiledRect.maxY - rect.maxY)
                let growRight = CGFloat(tiledRect.maxX - rect.maxX)
                let grownInset = UIEdgeInsets(
                    top: capInset.top + growTop,
                    left: capInset.left + growLeft,
                    bottom: capInset.bottom + growBottom,
                    right: capInset.right + growRight)
                view.applyMetrics(capInset: grownInset, cornerRadius: cornerRadius)
                let frame = Self.pixelAligned(tiledRect, scale: scale)
                view.frame = frame
                hitTargets.append((view, frame))
            }
        }
        // Rebuilt once per layout, not once per hitTest call — `hitTest` runs
        // more than once per touch-down and was allocating this array (and
        // recomputing per-key log-variances inside TouchDecoder) every time
        // (latency audit finding #11).
        cachedCandidates = hitTargets.map { target in
            TouchDecoder.Candidate(
                id: target.view,
                frame: LayoutRect(x: Double(target.frame.minX),
                                  y: Double(target.frame.minY),
                                  width: Double(target.frame.width),
                                  height: Double(target.frame.height)))
        }

        if abs(lastSolvedWidth - bounds.width) > 0.5 {
            lastSolvedWidth = bounds.width
            invalidateIntrinsicContentSize()
        }
    }

    // MARK: Hit arbitration

    /// Device-capture diagnostic: how many times a tap hit an EMPTY hit map
    /// and had to self-heal by re-solving. Zero on a healthy path; a live
    /// capture that shows this climbing 1:1 with the "keys appear but do not
    /// respond" symptom confirms the empty-cache mechanism. UIKit-gated, so it
    /// is only observable on-device (debugger/log), not in Linux tests.
    public static var selfHealCount: Int = 0

    /// Flat candidate index for `TouchDecoder`, rebuilt in `layoutSubviews`
    /// and, on a miss, by `rebuildHitCache`. This is the ONLY copy of the hit
    /// geometry the touch path consults; painting reads it too, so the two can
    /// never disagree.
    private var cachedCandidates: [TouchDecoder.Candidate<KeyView>] = []

    /// The single most-likely key for a touch at `point`, by Bayesian Touch
    /// Distance over all keys at once.
    ///
    /// `bestCandidate` resolves EVERY point to some candidate and only returns
    /// nil on an EMPTY list, so the only way a painted, interactive keyboard
    /// drops a tap here is an empty `cachedCandidates` — a view hit-tested
    /// before its hit map was ever populated. That is the dead-key symptom:
    /// keys drawn, cache empty, tap resolved to nothing. Recover by re-solving
    /// the map from the CURRENT bounds — the geometry painting would now use —
    /// and retry once; the rebuild is stored so the next touch is a cache hit.
    private func arbitratedKey(at point: CGPoint) -> KeyView? {
        if let cached = TouchDecoder.bestCandidate(
                for: (x: Double(point.x), y: Double(point.y)),
                among: cachedCandidates) {
            return cached
        }
        // Empty cache: self-heal from the current bounds, then retry. `bounds`
        // is the view's live CGRect, matching what painting would now use.
        rebuildHitCache(forBounds: bounds)
        return TouchDecoder.bestCandidate(for: (x: Double(point.x), y: Double(point.y)),
                                          among: cachedCandidates)
    }

    /// Rebuild `hitTargets`/`cachedCandidates` for `forBounds` — frames only,
    /// no view mutation (no `view.frame`, no `applyMetrics`), so it is safe to
    /// call mid-touch. Mirrors `layoutSubviews`'s frame arithmetic (solve →
    /// tile → pixel-align); keep the two identical or hit and paint diverge.
    /// Justified only as a rare self-heal: the normal path stays the cached
    /// lookup, and the full solve stays out of `hitTest`.
    private func rebuildHitCache(forBounds bounds: CGRect) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let solveBounds = LayoutRect(x: 0, y: 0,
                                     width: Double(bounds.width),
                                     height: Double(bounds.height))
        let m = solvedMetrics(forWidth: bounds.width)
        let frames = KeyboardLayoutSolver.solve(layout: layoutModel, in: solveBounds, metrics: m)
        let tiled = KeyboardLayoutSolver.tile(frames, in: solveBounds)
        let scale = max(traitCollection.displayScale, 1)
        var map: [(view: KeyView, frame: CGRect)] = []
        for (rowIndex, rowFrames) in frames.enumerated() {
            guard rowIndex < keyViews.count else { break }
            for (keyIndex, rect) in rowFrames.enumerated() {
                guard keyIndex < keyViews[rowIndex].count else { break }
                map.append((view: keyViews[rowIndex][keyIndex],
                            frame: Self.pixelAligned(tiled[rowIndex][keyIndex], scale: scale)))
            }
        }
        hitTargets = map
        cachedCandidates = map.map { target in
            TouchDecoder.Candidate(id: target.view,
                                   frame: LayoutRect(x: Double(target.frame.minX),
                                                     y: Double(target.frame.minY),
                                                     width: Double(target.frame.width),
                                                     height: Double(target.frame.height)))
        }
        Self.selfHealCount += 1
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard Self.useBayesianHitTesting,
              isUserInteractionEnabled, !isHidden, alpha > 0.01,
              self.point(inside: point, with: event)
        else {
            // Non-interactive, hidden, or outside our bounds: not ours to take.
            return super.hitTest(point, with: event)
        }

        // `arbitratedKey` is also the self-heal: an EMPTY hit map (a view
        // hit-tested before its first layout populated the cache) is rebuilt
        // here from current bounds, so `winner` is non-nil whenever any key
        // geometry exists at all.
        let winner = arbitratedKey(at: point)
        if Self.useUnifiedTouchDispatch {
            // The globe key must receive REAL UIControl touches —
            // `handleInputModeList(from:with:)` is wired to its control events
            // and cannot be driven through the container path.
            if let winner, winner.spec.action == .nextInputMode { return winner }
            // Everything else: the container owns the touch and dispatches it
            // in `touchesBegan`. We return `self` even when `winner` is nil — a
            // bare `KeyView` has NO wired touch handling in unified mode, so
            // handing it the touch was the dead-tap failure (keys painted,
            // cache empty, tap dropped). The container drops or self-heals it.
            return self
        }
        // Legacy path: hand the touch to the arbitrated key; UIControl tracks
        // it from there (one touch per key — the dropped-press limitation).
        guard let legacyWinner = winner else { return super.hitTest(point, with: event) }
        return legacyWinner
    }

    /// Unified dispatch accepts a thin band ABOVE the grid (`topTouchSlop`):
    /// touches that land in the suggestion bar's empty regions fall through
    /// (see `SuggestionBarView.hitTest`) and belong to the top key row.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard Self.useUnifiedTouchDispatch else {
            return super.point(inside: point, with: event)
        }
        return point.x >= 0 && point.x <= bounds.width
            && point.y >= -Self.topTouchSlop && point.y <= bounds.height
    }

    // MARK: Unified touch dispatch

    /// 2026-08-12 (delivery-loss root cause): the system window hosting the
    /// extension (`_UIHostedWindow`, iOS 26) carries a gesture gate with
    /// `delaysTouchesBegan = true` and a window-level tap recognizer with
    /// `cancelsTouchesInView = true` (recognizer census, touch-diag stream).
    /// The kill chain: the gate BUFFERS touch-downs while the recognizers
    /// deliberate; if one recognizes during the delay, the buffered touches
    /// are discarded WITHOUT DELIVERY — no `touchesCancelled`, no trace. A
    /// fast typing tap lives entirely inside the delay window and vanishes
    /// (measured: only ~73 of ~176 presses reached `touchesBegan` at speed);
    /// slow presses outlive the window and always arrive.
    ///
    /// Countermeasure, same public API `UIScrollView` uses to suppress
    /// ancestor gestures: the hit-tested view vetoes a foreign recognizer's
    /// transition out of `.possible`. A recognizer that can never begin can
    /// never consume the held touches, so they are always released to us.
    /// Touches that start OUTSIDE our subtree (the home-indicator strip below
    /// the keyboard) never consult this view, so system navigation keeps
    /// working.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard Self.useUnifiedTouchDispatch else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        return false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard Self.useUnifiedTouchDispatch else { return super.touchesBegan(touches, with: event) }
        for touch in touches {
            guard let key = arbitratedKey(at: touch.location(in: self)) else {
                continue
            }
            touchAssignments[touch] = key
            key.containerPressBegan(touch)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard Self.useUnifiedTouchDispatch else { return super.touchesMoved(touches, with: event) }
        for touch in touches {
            touchAssignments[touch]?.containerPressMoved(touch)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard Self.useUnifiedTouchDispatch else { return super.touchesEnded(touches, with: event) }
        for touch in touches {
            touchAssignments.removeValue(forKey: touch)?.containerPressEnded(touch)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard Self.useUnifiedTouchDispatch else { return super.touchesCancelled(touches, with: event) }
        for touch in touches {
            touchAssignments.removeValue(forKey: touch)?.containerPressCancelled(touch)
        }
    }

    /// Snap to the device pixel grid so adjacent caps do not show seams.
    private static func pixelAligned(_ rect: LayoutRect, scale: CGFloat) -> CGRect {
        let s = max(scale, 1)
        func snap(_ value: Double) -> CGFloat { (CGFloat(value) * s).rounded() / s }
        let minX = snap(rect.x)
        let minY = snap(rect.y)
        return CGRect(x: minX,
                      y: minY,
                      width: snap(rect.maxX) - minX,
                      height: snap(rect.maxY) - minY)
    }

    // MARK: KeyViewDelegate

    func keyView(_ keyView: KeyView, didTouchDown spec: KeySpec, at point: CGPoint) {
        delegate?.keyboardView(self, didTouchDown: spec, at: point)
    }

    /// The touch frame of each single-character key in the current layout, in
    /// this view's coordinate space (the same space `didTouchDown` reports taps
    /// in). Feeds the autocorrect spatial model. Empty until the first layout.
    func currentKeyGeometry() -> [Character: LayoutRect] {
        var frames: [Character: LayoutRect] = [:]
        for row in keyViews {
            for view in row {
                guard case let .text(text) = view.spec.label,
                      text.count == 1, let ch = text.lowercased().first, ch.isLetter
                else { continue }
                let f = view.frame
                frames[ch] = LayoutRect(x: Double(f.minX), y: Double(f.minY),
                                        width: Double(f.width), height: Double(f.height))
            }
        }
        return frames
    }

    func keyView(_ keyView: KeyView, didActivate spec: KeySpec, isRepeat: Bool) {
        delegate?.keyboardView(self, didActivate: spec, isRepeat: isRepeat)
    }

    func keyViewDidArmCursorDrag(_ keyView: KeyView) {
        setTrackpadBlanking(true)
        delegate?.keyboardViewDidArmCursorDrag(self)
    }

    func keyView(_ keyView: KeyView, didDragCursorBy steps: Int) {
        delegate?.keyboardView(self, didDragCursorBy: steps)
    }

    func keyViewDidEndCursorDrag(_ keyView: KeyView) {
        setTrackpadBlanking(false)
        delegate?.keyboardViewDidEndCursorDrag(self)
    }

    /// Blank (or restore) every key's glyph. While the trackpad is live the
    /// keyboard is a plain surface, exactly as the system keyboard renders it —
    /// and it is the only indication the user has that the mode is engaged.
    private func setTrackpadBlanking(_ blanked: Bool) {
        for row in keyViews { for view in row { view.blanksTitleForTrackpad = blanked } }
    }
}
#endif

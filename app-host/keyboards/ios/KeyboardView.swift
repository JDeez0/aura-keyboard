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
    /// Space-bar drag wants to move the caret by `steps` characters right now
    /// (positive = toward the document end). See `SpaceCursorDrag`.
    func keyboardView(_ view: KeyboardView, didDragCursorBy steps: Int)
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

    /// 2026-08-11: long-press-and-drag the space bar to move the caret (the iOS
    /// system gesture; math in `SpaceCursorDrag`). Gated OFF because turning it on
    /// changes the space bar from fire-on-touch-down to fire-on-release — the only
    /// way a drag can suppress the typed space — which is a touch-latency change
    /// that must be device-felt before it ships. Single-variable, instantly
    /// revertible, exactly like `useBayesianHitTesting`.
    static var enableSpaceCursorDrag = false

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
        if isOS26OrLater { return .clear }

        // Pre-26: the system draws no surface behind the extension, so we must —
        // clear when transparency is allowed, opaque calibrated gray under Reduce
        // Transparency (see KeyboardTheme.keyboardBackground for the calibration).
        guard useSystemChromeBackground, !UIAccessibility.isReduceTransparencyEnabled else {
            return theme.keyboardBackground
        }
        return .clear
    }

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
        let solved = KeyboardMetrics.metrics(containerWidth: Double(width),
                                             idiom: idiom,
                                             isLandscape: isLandscape(width: width),
                                             safeArea: currentSafeArea())
        return CGFloat(solved.totalHeight(rowCount: layoutModel.rows.count))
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

        metrics = KeyboardMetrics.metrics(containerWidth: Double(bounds.width),
                                          idiom: idiom,
                                          isLandscape: isLandscape(width: bounds.width),
                                          safeArea: currentSafeArea())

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
        let capInset = UIEdgeInsets(top: CGFloat(metrics.rowSpacing) * 0.12,
                                    left: CGFloat(metrics.keySpacing) * 0.12,
                                    bottom: CGFloat(metrics.rowSpacing) * 0.12,
                                    right: CGFloat(metrics.keySpacing) * 0.12)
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

        let scale = max(traitCollection.displayScale, 1)
        hitTargets.removeAll(keepingCapacity: true)
        for (rowIndex, rowFrames) in frames.enumerated() {
            guard rowIndex < keyViews.count else { break }
            for (keyIndex, rect) in rowFrames.enumerated() {
                guard keyIndex < keyViews[rowIndex].count else { break }
                let view = keyViews[rowIndex][keyIndex]
                view.applyMetrics(capInset: capInset, cornerRadius: cornerRadius)
                let frame = Self.pixelAligned(rect, scale: scale)
                view.frame = frame
                hitTargets.append((view, frame))
            }
        }

        if abs(lastSolvedWidth - bounds.width) > 0.5 {
            lastSolvedWidth = bounds.width
            invalidateIntrinsicContentSize()
        }
    }

    // MARK: Hit arbitration

    /// Route every touch that lands on the key grid to the single most-likely
    /// key, decided by Bayesian Touch Distance over all keys at once, rather
    /// than to whichever overlapping `KeyView` UIKit happens to hit-test first.
    ///
    /// Only touches inside this view's own bounds are arbitrated; anything the
    /// grid does not cover (it has no other interactive subviews) falls back to
    /// the default behaviour. The winning key is handed the touch and does its
    /// normal `UIControl` tracking from there.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard Self.useBayesianHitTesting,
              isUserInteractionEnabled, !isHidden, alpha > 0.01,
              self.point(inside: point, with: event),
              !hitTargets.isEmpty
        else {
            return super.hitTest(point, with: event)
        }

        let candidates = hitTargets.map { target in
            TouchDecoder.Candidate(
                id: target.view,
                frame: LayoutRect(x: Double(target.frame.minX),
                                  y: Double(target.frame.minY),
                                  width: Double(target.frame.width),
                                  height: Double(target.frame.height))
            )
        }
        guard let winner = TouchDecoder.bestCandidate(
            for: (x: Double(point.x), y: Double(point.y)),
            among: candidates
        ) else {
            return super.hitTest(point, with: event)
        }
        // Hand the touch to the arbitrated key in the key's own coordinates.
        // `KeyView` accepts an arbitrated touch-down generously (see its
        // commit-region note) so a point that landed in an inter-row gap is
        // never lost.
        return winner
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

    func keyView(_ keyView: KeyView, didDragCursorBy steps: Int) {
        delegate?.keyboardView(self, didDragCursorBy: steps)
    }
}
#endif

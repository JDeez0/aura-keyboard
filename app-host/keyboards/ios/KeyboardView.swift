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
    func keyboardView(_ view: KeyboardView, didTouchDown spec: KeySpec)
    func keyboardView(_ view: KeyboardView, didActivate spec: KeySpec, isRepeat: Bool)
    /// The globe key needs the *control* so the controller can attach
    /// `handleInputModeList(from:with:)`, which is the only way to get
    /// long-press-to-choose-a-keyboard.
    func keyboardView(_ view: KeyboardView, didCreateNextKeyboardControl control: UIControl)
}

/// `UIInputViewAudioFeedback` has to be adopted by the input view itself, not
/// by a subview, for `playInputClick()` to be honoured. `AuraKeyboardController`
/// installs one of these as its `inputView`.
final class AuraInputView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}

final class KeyboardView: UIView, KeyViewDelegate {

    weak var delegate: KeyboardViewDelegate?

    private(set) var layoutModel: KeyboardLayout
    private(set) var theme: KeyboardTheme
    var idiom: DeviceIdiom = .phone

    private var keyViews: [[KeyView]] = []
    private var metrics: KeyboardMetrics
    private var lastSolvedWidth: CGFloat = -1

    // MARK: Init

    init(layout: KeyboardLayout, theme: KeyboardTheme, idiom: DeviceIdiom) {
        self.layoutModel = layout
        self.theme = theme
        self.idiom = idiom
        self.metrics = KeyboardMetrics.metrics(containerWidth: 0, idiom: idiom, isLandscape: false)
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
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

        let capInset = UIEdgeInsets(top: CGFloat(metrics.rowSpacing) * 0.30,
                                    left: CGFloat(metrics.keySpacing) * 0.5,
                                    bottom: CGFloat(metrics.rowSpacing) * 0.30,
                                    right: CGFloat(metrics.keySpacing) * 0.5)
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
        for (rowIndex, rowFrames) in frames.enumerated() {
            guard rowIndex < keyViews.count else { break }
            for (keyIndex, rect) in rowFrames.enumerated() {
                guard keyIndex < keyViews[rowIndex].count else { break }
                let view = keyViews[rowIndex][keyIndex]
                view.applyMetrics(capInset: capInset, cornerRadius: cornerRadius)
                view.frame = Self.pixelAligned(rect, scale: scale)
            }
        }

        if abs(lastSolvedWidth - bounds.width) > 0.5 {
            lastSolvedWidth = bounds.width
            invalidateIntrinsicContentSize()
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

    func keyView(_ keyView: KeyView, didTouchDown spec: KeySpec) {
        delegate?.keyboardView(self, didTouchDown: spec)
    }

    func keyView(_ keyView: KeyView, didActivate spec: KeySpec, isRepeat: Bool) {
        delegate?.keyboardView(self, didActivate: spec, isRepeat: isRepeat)
    }
}
#endif

//
//  SuggestionBarView.swift
//  AuraKeyboard
//
//  The three-slot suggestion strip above the keys, plus the Full-Access upsell
//  that occupies the same band when there is nothing to suggest.
//
//  It is a strip, not a modal: it never covers a key, it never grows, and
//  tapping it is always optional. (§A.0 — "never hard-block typing")
//
//  Memory: 3 UIButtons + 2 separators + 1 label. Under 20 KB.
//

#if canImport(UIKit)
import UIKit
import os

protocol SuggestionBarViewDelegate: AnyObject {
    func suggestionBar(_ bar: SuggestionBarView, didSelect suggestion: Suggestion)
    /// The user tapped the "enable Full Access" strip.
    func suggestionBarDidTapFullAccessUpsell(_ bar: SuggestionBarView)
}

final class SuggestionBarView: UIView {

    static let slotCount = 3

    /// Gates the temporary diagnostic LOGGING (probes, markers, census) added
    /// during the 2026-08-12/13 delivery investigation. Remove wholesale when
    /// issue #219 closes.
    static let diagnosticTint = true

    /// The red-bar/blue-slot diagnostic PAINT, now separated from the logging:
    /// the solid tint visually manufactured a "second bar" stacked under the
    /// system's rounded glass band (the founder's two-band complaint) — the
    /// bar is designed to be clear glass with floating text, one band with
    /// the system's. Off = stock look restored while logging continues.
    static let diagnosticVisuals = false

    weak var delegate: SuggestionBarViewDelegate?

    /// When true the bar wants zero height: fields where the system keyboard
    /// shows no QuickType strip (URL/search/password — anywhere
    /// `permitsTextAssistance` is false) get the shorter keyboard the user
    /// expects, instead of a dead 45 pt band. The founder's Safari-search-bar
    /// report, 2026-08-12.
    var isCollapsed = false {
        didSet {
            guard isCollapsed != oldValue else { return }
            if isCollapsed { clearSuggestions() }
            // Stays VISIBLE as a thin glass pad: Apple keeps ~12pt of
            // container above the top key row even in no-suggestion fields
            // (measured, Safari two-shot 2026-08-13: stock gray begins 12.2
            // above rows; our full collapse left 1.1).
        }
    }

    private var theme: KeyboardTheme
    private var suggestions: [Suggestion] = []
    private var buttons: [UIButton] = []
    private var separators: [UIView] = []
    private let upsellButton = UIButton(type: .system)

    /// When true and there are no suggestions, the bar shows the Full-Access
    /// message instead of empty space.
    var showsFullAccessUpsell = false {
        didSet { updateVisibility() }
    }

    init(theme: KeyboardTheme) {
        self.theme = theme
        super.init(frame: .zero)
        // 2026-08-11 (#207): clear so the system Liquid Glass keyboard surface
        // shows through, matching the chrome. See
        // `KeyboardView.resolvedChromeBackground`.
        backgroundColor = KeyboardView.resolvedChromeBackground(theme)

        for index in 0..<Self.slotCount {
            let button = UIButton(type: .system)
            button.titleLabel?.textAlignment = .center
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.6
            button.titleLabel?.lineBreakMode = .byTruncatingTail
            button.tag = index
            button.addTarget(self, action: #selector(suggestionTapped(_:)), for: .touchUpInside)
            if Self.diagnosticTint {
                // A fast tap aimed at the top key row that lands on a bar
                // button and flicks out is swallowed silently — this marker
                // makes that visible during the dropped-press investigation.
                button.addTarget(self, action: #selector(diagnosticButtonTouchDown), for: .touchDown)
            }
            button.isAccessibilityElement = true
            button.accessibilityTraits = [.button]
            addSubview(button)
            buttons.append(button)

            if index < Self.slotCount - 1 {
                let separator = UIView()
                separator.isUserInteractionEnabled = false
                addSubview(separator)
                separators.append(separator)
            }
        }

        upsellButton.setTitle("Turn on Full Access for Aura's nudges", for: .normal)
        upsellButton.titleLabel?.adjustsFontSizeToFitWidth = true
        upsellButton.titleLabel?.minimumScaleFactor = 0.7
        upsellButton.addTarget(self, action: #selector(upsellTapped), for: .touchUpInside)
        upsellButton.accessibilityHint = "Opens instructions in the Aura app."
        upsellButton.isHidden = true
        addSubview(upsellButton)

        refreshFonts()
        applyTheme(theme)
        updateVisibility()

        if Self.diagnosticVisuals {
            backgroundColor = UIColor.systemRed.withAlphaComponent(0.25)
            for button in buttons {
                button.layer.borderWidth = 1
                button.layer.borderColor = UIColor.systemBlue.cgColor
                button.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.15)
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("SuggestionBarView is code-only") }

    // MARK: Content

    /// TEMPORARY DIAGNOSTIC logger for the invisible-bar report. Only counts
    /// and geometry — NEVER suggestion text (that is user-adjacent content).
    private static let diagLog = Logger(subsystem: "app.aura.keyboard", category: "suggestion-bar")

    func setSuggestions(_ suggestions: [Suggestion]) {
        if Self.diagnosticTint {
            // Geometry and counts only — never suggestion text.
            Self.diagLog.notice("setSuggestions count=\(suggestions.count, privacy: .public) bounds=\(String(describing: self.bounds), privacy: .public) hidden=\(self.isHidden, privacy: .public) collapsed=\(self.isCollapsed, privacy: .public) inWindow=\(self.window != nil, privacy: .public) alpha=\(self.alpha, privacy: .public)")
        }
        self.suggestions = Array(suggestions.prefix(Self.slotCount))
        for (index, button) in buttons.enumerated() {
            if index < self.suggestions.count {
                let suggestion = self.suggestions[index]
                let quoted = suggestion.kind == .literal || suggestion.kind == .revertCorrection
                let display = quoted ? "\u{201C}\(suggestion.text)\u{201D}" : suggestion.text
                button.setTitle(display, for: .normal)
                switch suggestion.kind {
                case .literal:
                    button.accessibilityLabel = "Keep \(suggestion.text)"
                case .revertCorrection:
                    button.accessibilityLabel = "Undo correction, restore \(suggestion.text)"
                default:
                    button.accessibilityLabel = "Insert \(suggestion.text)"
                }
                // The revert chip is quieter than live suggestions — it is a
                // signal that a correction happened, not a call to action.
                button.setTitleColor(suggestion.kind == .revertCorrection
                                        ? theme.subduedForeground
                                        : theme.suggestionForeground,
                                     for: .normal)
                button.isHidden = false
                button.isEnabled = true
                button.titleLabel?.font = font(bold: suggestion.isDefault)
            } else {
                button.setTitle(nil, for: .normal)
                button.accessibilityLabel = nil
                button.isHidden = true
                button.isEnabled = false
            }
        }
        updateVisibility()
        setNeedsLayout()
    }

    func clearSuggestions() { setSuggestions([]) }

    private func updateVisibility() {
        let hasSuggestions = !suggestions.isEmpty
        upsellButton.isHidden = hasSuggestions || !showsFullAccessUpsell
        for (index, separator) in separators.enumerated() {
            separator.isHidden = !(hasSuggestions && suggestions.count > index + 1)
        }
    }

    // MARK: Appearance

    func applyTheme(_ theme: KeyboardTheme) {
        self.theme = theme
        // Keep the diagnostic tint visible through per-appearance re-theming.
        if !Self.diagnosticVisuals {
            backgroundColor = KeyboardView.resolvedChromeBackground(theme)
        }
        for button in buttons {
            button.setTitleColor(theme.suggestionForeground, for: .normal)
        }
        for separator in separators {
            separator.backgroundColor = theme.separator
        }
        upsellButton.setTitleColor(theme.subduedForeground, for: .normal)
    }

    /// The suggestion bar honours Dynamic Type without a clamp — unlike the
    /// keys, it has room to grow and it is the only text a low-vision user has
    /// to read here.
    func refreshFonts() {
        for (index, button) in buttons.enumerated() {
            let isDefault = index < suggestions.count && suggestions[index].isDefault
            button.titleLabel?.font = font(bold: isDefault)
        }
        upsellButton.titleLabel?.font = UIFont.preferredFont(forTextStyle: .footnote)
        setNeedsLayout()
    }

    private func font(bold: Bool) -> UIFont {
        let base = UIFont.systemFont(ofSize: 17, weight: bold ? .semibold : .regular)
        return UIFontMetrics(forTextStyle: .body).scaledFont(for: base, maximumPointSize: 24)
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }

        if !upsellButton.isHidden {
            upsellButton.frame = bounds.insetBy(dx: 12, dy: 0)
            for button in buttons { button.frame = .zero }
            for separator in separators { separator.frame = .zero }
            return
        }

        // Measured against the stock keyboard (two-shot comparison,
        // 2026-08-13): iOS renders its suggestion text ~8 pt lower in the band
        // than our centered layout did. Founder-tunable single number.
        let textDropOffset: CGFloat = 0
        let slotWidth = bounds.width / CGFloat(Self.slotCount)
        for (index, button) in buttons.enumerated() {
            button.frame = CGRect(x: CGFloat(index) * slotWidth,
                                  y: textDropOffset,
                                  width: slotWidth,
                                  height: bounds.height - textDropOffset)
        }
        let separatorHeight = bounds.height * 0.42
        for (index, separator) in separators.enumerated() {
            separator.frame = CGRect(x: CGFloat(index + 1) * slotWidth - 0.5,
                                     y: (bounds.height - separatorHeight) / 2,
                                     width: 1,
                                     height: separatorHeight)
        }
    }

    /// Height the bar wants for the current content size category. 45 pt is
    /// the measured iOS 26 system suggestion-bar height (docs/research/
    /// top-bar-visual-spec.md) — matching it keeps Aura's top edge where the
    /// user's muscle memory expects the system keyboard's to be. Zero when
    /// collapsed (see `isCollapsed`).
    func preferredHeight() -> CGFloat {
        // HARD values (founder's max()-bug catch, 2026-08-13: lineHeight+4 ≈
        // 24.3 silently overrode the measured 21.7). The band height is the
        // measurement; text centers within it and never dictates it.
        // Collapsed = 0: best fit under the window-ratchet drift (the
        // remaining variance tracks the unsettled window, the FB item).
        return isCollapsed ? 0 : 21.7
    }

    // MARK: Touch passthrough

    /// Empty regions of the strip do not swallow touches: with no visible
    /// button under the finger, the touch falls through to the sibling behind —
    /// `KeyboardView`, whose `topTouchSlop` band catches high top-row taps that
    /// would otherwise die in this band (dead-zone class R3,
    /// docs/research/touch-accuracy-models.md). Buttons and the upsell keep
    /// their touches exactly as before.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let view = super.hitTest(point, with: event)
        return view === self ? nil : view
    }

    // MARK: Actions

    @objc private func suggestionTapped(_ sender: UIButton) {
        guard sender.tag >= 0, sender.tag < suggestions.count else { return }
        delegate?.suggestionBar(self, didSelect: suggestions[sender.tag])
    }

    @objc private func upsellTapped() {
        delegate?.suggestionBarDidTapFullAccessUpsell(self)
    }

    @objc private func diagnosticButtonTouchDown() {
        Self.diagLog.notice("[touch] bar button touch began")
    }
}
#endif

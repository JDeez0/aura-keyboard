//
//  ReflectCard.swift
//  AuraKeyboard
//
//  The in-keyboard nudge: a breath timer, the user's own prompt, and a dismiss
//  button. This is the only real-time surface Aura owns on iOS
//  (planning/00-v1-scope.md §A.2, planning/02-architecture.md §1).
//
//  ------------------------------------------------------------------------
//  THE NON-BLOCKING RULE
//  ------------------------------------------------------------------------
//  §A.0 is explicit: never hard-block typing. The card therefore occupies a
//  *band above the key rows*. It does not float over the keys, it does not dim
//  them, and it does not capture touches outside its own bounds. Showing the
//  card grows the input view by (cardHeight − suggestionBarHeight); every key
//  stays exactly as tappable as it was.
//
//  It is also always dismissable, auto-dismisses after `duration`, and shows at
//  most once per composed message.
//
//  ------------------------------------------------------------------------
//  COPY
//  ------------------------------------------------------------------------
//  The prompt is authored by the user in the host app (§A.2: "a prompt the user
//  wrote or customised"). The keyboard reads it from the shared container,
//  which requires Full Access — but content analysis already requires Full
//  Access, so the card cannot appear without it. `defaultPrompt` is the
//  fallback if the user never wrote one.
//
//  No clinical language, no diagnosis, no alarm colours. (§C anti-goals.)
//
//  Memory: 1 UIView + 1 CAShapeLayer ring + 2 labels + 1 button ≈ 30 KB,
//  allocated lazily the first time a nudge fires and released on dismissal.
//

#if canImport(UIKit)
import UIKit

protocol ReflectCardViewDelegate: AnyObject {
    func reflectCardDidRequestDismiss(_ card: ReflectCardView)
    /// Fired when the breath timer completes without the user dismissing.
    func reflectCardDidComplete(_ card: ReflectCardView)
}

final class ReflectCardView: UIView {

    static let defaultPrompt = "Take one breath. Is this what you want them to read?"
    static let defaultDuration: TimeInterval = 12

    weak var delegate: ReflectCardViewDelegate?

    private var theme: KeyboardTheme
    private let promptLabel = UILabel()
    private let countdownLabel = UILabel()
    private let dismissButton = UIButton(type: .system)
    private let ringTrackLayer = CAShapeLayer()
    private let ringProgressLayer = CAShapeLayer()

    private var duration: TimeInterval = ReflectCardView.defaultDuration
    private var startedAt: Date?
    private var countdownTimer: Timer?

    // MARK: Init

    init(theme: KeyboardTheme) {
        self.theme = theme
        super.init(frame: .zero)

        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        clipsToBounds = true

        promptLabel.numberOfLines = 3
        promptLabel.adjustsFontSizeToFitWidth = true
        promptLabel.minimumScaleFactor = 0.7
        promptLabel.text = Self.defaultPrompt
        addSubview(promptLabel)

        countdownLabel.textAlignment = .center
        countdownLabel.isAccessibilityElement = false
        addSubview(countdownLabel)

        dismissButton.setImage(UIImage(systemName: "xmark"), for: .normal)
        dismissButton.addTarget(self, action: #selector(dismissTapped), for: .touchUpInside)
        dismissButton.accessibilityLabel = "Dismiss"
        dismissButton.accessibilityHint = "Closes this reminder. Typing is unaffected."
        addSubview(dismissButton)

        for ring in [ringTrackLayer, ringProgressLayer] {
            ring.fillColor = UIColor.clear.cgColor
            ring.lineCap = .round
            layer.addSublayer(ring)
        }
        ringProgressLayer.strokeEnd = 0

        // The card is announced, but it must NOT become a VoiceOver modal — a
        // modal here would hide the keys from VoiceOver, which is the same
        // thing as blocking typing.
        accessibilityViewIsModal = false
        isAccessibilityElement = false
        accessibilityElements = [promptLabel, dismissButton]
        promptLabel.isAccessibilityElement = true
        promptLabel.accessibilityTraits = [.staticText]

        refreshFonts()
        applyTheme(theme)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("ReflectCardView is code-only") }

    deinit { countdownTimer?.invalidate() }

    // MARK: Presentation

    /// - Parameters:
    ///   - prompt: the user's own text, or `defaultPrompt`.
    ///   - duration: breath-timer length. 0 disables the timer and the ring.
    func present(prompt: String, duration: TimeInterval = ReflectCardView.defaultDuration) {
        promptLabel.text = prompt.isEmpty ? Self.defaultPrompt : prompt
        promptLabel.accessibilityLabel = "Aura: \(promptLabel.text ?? "")"
        self.duration = max(0, duration)
        startedAt = Date()

        UIAccessibility.post(notification: .announcement, argument: promptLabel.accessibilityLabel)

        startRing()
        startCountdown()
        setNeedsLayout()
    }

    func stop() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        ringProgressLayer.removeAllAnimations()
        ringProgressLayer.strokeEnd = 0
        startedAt = nil
    }

    // MARK: Ring

    private func startRing() {
        ringProgressLayer.removeAllAnimations()
        guard duration > 0 else {
            ringProgressLayer.strokeEnd = 0
            return
        }
        let animation = CABasicAnimation(keyPath: "strokeEnd")
        animation.fromValue = 0
        animation.toValue = 1
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .linear)
        animation.fillMode = .forwards
        animation.isRemovedOnCompletion = false
        ringProgressLayer.add(animation, forKey: "breath")
    }

    /// Core Animation drops animations when the layer leaves the window (which
    /// happens whenever the user switches keyboards and comes back), so the
    /// ring is restarted from the elapsed time rather than from zero.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, let started = self.startedAt, duration > 0 else { return }
        let elapsed = Date().timeIntervalSince(started)
        guard elapsed < duration else { return }
        let animation = CABasicAnimation(keyPath: "strokeEnd")
        animation.fromValue = elapsed / duration
        animation.toValue = 1
        animation.duration = duration - elapsed
        animation.timingFunction = CAMediaTimingFunction(name: .linear)
        animation.fillMode = .forwards
        animation.isRemovedOnCompletion = false
        ringProgressLayer.add(animation, forKey: "breath")
    }

    // MARK: Countdown

    private func startCountdown() {
        countdownTimer?.invalidate()
        guard duration > 0 else {
            countdownLabel.text = nil
            return
        }
        updateCountdownLabel()
        // Block form + [weak self] — no retain cycle (see KeyView.swift header).
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        countdownTimer = timer
    }

    private func tick() {
        guard let started = self.startedAt else { stop(); return }
        if Date().timeIntervalSince(started) >= duration {
            stop()
            delegate?.reflectCardDidComplete(self)
            return
        }
        updateCountdownLabel()
    }

    private func updateCountdownLabel() {
        guard let started = self.startedAt else { countdownLabel.text = nil; return }
        let remaining = max(0, duration - Date().timeIntervalSince(started))
        countdownLabel.text = String(Int(remaining.rounded(.up)))
    }

    // MARK: Appearance

    func applyTheme(_ theme: KeyboardTheme) {
        self.theme = theme
        backgroundColor = theme.cardBackground
        promptLabel.textColor = theme.cardForeground
        countdownLabel.textColor = theme.cardAccent
        dismissButton.tintColor = theme.subduedForeground
        ringTrackLayer.strokeColor = theme.separator.cgColor
        ringProgressLayer.strokeColor = theme.cardAccent.cgColor
    }

    func refreshFonts() {
        promptLabel.font = UIFont.preferredFont(forTextStyle: .subheadline)
        countdownLabel.font = UIFontMetrics(forTextStyle: .caption1)
            .scaledFont(for: UIFont.systemFont(ofSize: 13, weight: .medium), maximumPointSize: 18)
        setNeedsLayout()
    }

    // MARK: Layout

    static let horizontalPadding: CGFloat = 12
    static let verticalPadding: CGFloat = 10
    static let ringDiameter: CGFloat = 40
    static let dismissSize: CGFloat = 32

    /// Height the card needs for `width`. Driven by Dynamic Type, not a
    /// constant, so an accessibility text size does not clip the prompt.
    func preferredHeight(forWidth width: CGFloat) -> CGFloat {
        let textWidth = max(40, width
                            - 2 * Self.horizontalPadding
                            - Self.ringDiameter - 10
                            - Self.dismissSize - 8)
        let textHeight = promptLabel.sizeThatFits(CGSize(width: textWidth,
                                                         height: .greatestFiniteMagnitude)).height
        return max(Self.ringDiameter, ceil(textHeight)) + 2 * Self.verticalPadding
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }

        let ringRect = CGRect(x: Self.horizontalPadding,
                              y: (bounds.height - Self.ringDiameter) / 2,
                              width: Self.ringDiameter,
                              height: Self.ringDiameter)
        // Drawn as an arc starting at 12 o'clock so the sweep reads as a clock
        // rather than needing a layer transform.
        let inset = ringRect.insetBy(dx: 3, dy: 3)
        let ringPath = UIBezierPath(arcCenter: CGPoint(x: inset.midX, y: inset.midY),
                                    radius: inset.width / 2,
                                    startAngle: -.pi / 2,
                                    endAngle: 1.5 * .pi,
                                    clockwise: true).cgPath

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for ring in [ringTrackLayer, ringProgressLayer] {
            ring.frame = bounds
            ring.path = ringPath
            ring.lineWidth = 3
        }
        CATransaction.commit()

        countdownLabel.frame = ringRect

        let dismissRect = CGRect(x: bounds.width - Self.horizontalPadding - Self.dismissSize,
                                 y: (bounds.height - Self.dismissSize) / 2,
                                 width: Self.dismissSize,
                                 height: Self.dismissSize)
        dismissButton.frame = dismissRect

        promptLabel.frame = CGRect(x: ringRect.maxX + 10,
                                   y: Self.verticalPadding,
                                   width: max(0, dismissRect.minX - ringRect.maxX - 18),
                                   height: bounds.height - 2 * Self.verticalPadding)
    }

    // MARK: Actions

    @objc private func dismissTapped() {
        stop()
        delegate?.reflectCardDidRequestDismiss(self)
    }
}

// MARK: - Prompt store

/// Reads the user-authored prompt written by the host app.
///
/// Read-only, and it never writes anything. This is *not* typed text — it is
/// the user's own configuration, authored in the host app and stored there.
/// Nothing in this type touches the ring buffer.
public enum ReflectPromptStore {

    public static let promptKey = "aura.reflectPrompt"
    public static let durationKey = "aura.reflectDurationSeconds"

    public struct Configuration: Equatable, Sendable {
        public var prompt: String
        public var duration: TimeInterval

        public init(prompt: String, duration: TimeInterval) {
            self.prompt = prompt
            self.duration = duration
        }

        public static let fallback = Configuration(prompt: ReflectCardView.defaultPrompt,
                                                   duration: ReflectCardView.defaultDuration)
    }

    /// - Parameter capabilities: without Full Access the shared container is
    ///   unavailable, so the bundled default is used.
    public static func configuration(capabilities: KeyboardCapabilities,
                                     appGroupID: String = SignalEmitter.appGroupID) -> Configuration {
        guard capabilities.canWriteSharedContainer,
              let defaults = UserDefaults(suiteName: appGroupID) else {
            return .fallback
        }
        let prompt = (defaults.string(forKey: promptKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let storedDuration = defaults.double(forKey: durationKey)
        return Configuration(
            prompt: prompt.isEmpty ? ReflectCardView.defaultPrompt : String(prompt.prefix(240)),
            duration: storedDuration > 0 ? min(storedDuration, 60) : ReflectCardView.defaultDuration
        )
    }
}
#endif

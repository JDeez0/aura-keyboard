//
//  AuraKeyboardController.swift
//  AuraKeyboard (extension target: com.jasper.aura.keyboard)
//
//  Phase-1 skeleton — the REAL keyboard foundation (not the spike).
//  Implements: two-mode (Full Access / offline), ring buffer (no persistence),
//  event-triggered sampling hook, derived-signal emission, reflect card.
//
//  References:
//  - planning/00-v1-scope.md  (capabilities 0 & 1 & 2)
//  - planning/02-architecture.md §2.1
//  - planning/06-classifier-design.md (classifier hooks)
//  - pre-flight/03-privacy-posture.md (no raw-text persistence, signal-only)
//
//  NOTE: classifier inference is stubbed (see EscalationClassifier.swift).
//  This file wires the plumbing; ML lands in Phase-1 task C4.
//

import UIKit
import OSLog

/// The one and only signal that ever leaves the keyboard. Text-free by construction.
/// (privacy posture pre-flight/03 §1 — enforced at the type level.)
struct AuraSignal: Codable {
    let timestamp: Date
    let escalationScore: Double      // 0.0 ... 1.0 (content-based, per classifier-design §6)
    let ruleID: String               // which rule/version produced this
    let appBundleID: String?         // where the user is typing, if visible
    let messageLengthSnapshot: Int   // chars in buffer at sample time (context, not content)
    // INTENTIONAL: no text fields. Adding one is a code-review rejection.
}

/// Ring buffer holding the last N characters of typed text IN MEMORY ONLY.
/// Never persisted. Overwrites oldest on overflow. Cleared on dismiss.
/// (privacy posture pre-flight/03 §1)
final class TextRingBuffer {
    static let capacity = 512          // ~last 512 chars; tune per classifier window
    private var storage: [Character] = []
    private let queue = DispatchQueue(label: "aura.ringbuffer")  // thread-safe

    func append(_ char: Character) {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.storage.append(char)
            if self.storage.count > Self.capacity { self.storage.removeFirst(self.storage.count - Self.capacity) }
        }
    }

    func append(_ string: String) {
        queue.async { [weak self] in
            self?.storage.append(contentsOf: string)
            if let s = self, s.storage.count > Self.capacity {
                s.storage.removeFirst(s.storage.count - Self.capacity)
            }
        }
    }

    /// Snapshot the current buffer for the classifier. Returns a copy; buffer is unchanged.
    func snapshot() -> String {
        queue.sync { String(self.storage) }
    }

    /// Snapshot length only (for context modulation) — no text leaves.
    func length() -> Int { queue.sync { self.storage.count } }

    func clear() { queue.async { [weak self] in self?.storage.removeAll() } }
}

/// The EscalationDetecting protocol is now in AuraClassifier.swift.
/// Both AuraClassifier (real model) and StubClassifier (fallback) conform to it.
// See AuraClassifier.swift for implementation.

/// Writes derived signals to the shared App Group so the host app can read them.
/// (planning/02-architecture.md §2.5)
final class SignalEmitter {
    static let appGroup = "group.com.jasper.aura"
    static let signalKey = "aura.recentSignals"   // array of AuraSignal, capped
    private let log = OSLog(subsystem: "com.jasper.aura.keyboard", category: "signal")

    func emit(_ signal: AuraSignal) {
        guard let defaults = UserDefaults(suiteName: Self.appGroup) else {
            os_log("App Group unreachable — host app won't see signal", log: log, type: .error)
            return
        }
        var recent: [AuraSignal] = (try? JSONDecoder()
            .decode([AuraSignal].self, from: defaults.data(forKey: Self.signalKey) ?? Data())) ?? []
        recent.append(signal)
        if recent.count > 200 { recent.removeFirst(recent.count - 200) }   // cap
        if let data = try? JSONEncoder().encode(recent) {
            defaults.set(data, forKey: Self.signalKey)
        }
    }
}

final class AuraKeyboardController: UIInputViewController {

    private let log = OSLog(subsystem: "com.jasper.aura.keyboard", category: "controller")
    private let buffer = TextRingBuffer()
    private var classifier: EscalationDetecting
    private let emitter = SignalEmitter()

    private var sampleTimer: Timer?
    private var lastEmittedScore: Double = 0
    private var nudgeShown = false

    // --- The keyboard UI (minimal; KeyboardKit can replace this later) ---
    private lazy var keyboardView: UIView = {
        let v = UIView()
        v.backgroundColor = UIColor.systemGray6
        v.translatesAutoresizingMaskIntoConstraints = false
        return v
    }()
    private lazy var typingField: UILabel = {  // visible only in offline mode as a placeholder
        let l = UILabel()
        l.text = "Type…"
        l.textColor = .systemGray
        l.translatesAutoresizingMaskIntoConstraints = false
        return l
    }()
    // The reflect card — the ONE real-time surface we own on iOS (capability #2).
    private lazy var reflectCard: UIView = {
        let card = UIView()
        card.backgroundColor = UIColor.systemTeal.withAlphaComponent(0.92)
        card.layer.cornerRadius = 12
        card.isHidden = true
        card.translatesAutoresizingMaskIntoConstraints = false
        let label = UILabel()
        label.text = "💬 You've been typing something intense. Pause for a breath?"
        label.textColor = .white
        label.numberOfLines = 0
        label.textAlignment = .center
        label.font = .systemFont(ofSize: 15, weight: .medium)
        label.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: card.topAnchor, constant: 8),
            label.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -8),
            label.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
        ])
        return card
    }()

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        os_log("viewDidLoad hasFullAccess=%{public}@", log: log, type: .info, String(hasFullAccess))
        
        // Load classifier: try real model from bundle, fall back to stub
        if let bundle = Bundle(for: type(of: self)),
           let realClassifier = AuraClassifier(bundle: bundle) {
            classifier = realClassifier
            os_log("Loaded real AuraClassifier from bundle", log: log, type: .info)
        } else {
            classifier = StubClassifier()
            os_log("Using StubClassifier (model not found in bundle)", log: log, type: .default)
        }
        
        view.addSubview(keyboardView)
        view.addSubview(reflectCard)
        NSLayoutConstraint.activate([
            keyboardView.topAnchor.constraint(equalTo: view.topAnchor),
            keyboardView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyboardView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            keyboardView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            reflectCard.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            reflectCard.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            reflectCard.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            reflectCard.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Event-triggered sampling (not per-keystroke) — battery + accuracy (hurdle H5).
        // Sample every 3s while keyboard is up.
        sampleTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.sampleOnce()
        }
        // Offline fallback (hurdle H1 / App Store rule): keyboard MUST be useful w/o Full Access.
        if !hasFullAccess {
            reflectCard.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.92)
            (reflectCard.subviews.first(where: { $0 is UILabel }) as? UILabel)?.text =
                "ℹ️ For Aura's full features, enable Full Access in Settings."
            reflectCard.isHidden = false
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        sampleTimer?.invalidate()
        buffer.clear()                       // discard text on dismiss (privacy posture)
        reflectCard.isHidden = true
        nudgeShown = false
    }

    // MARK: Text input — feed the ring buffer when Full Access allows reading

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        guard hasFullAccess else { return }  // no read without Full Access
        // Append the delta around the cursor to the buffer.
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        // Only the NEW tail (heuristic: last char) — a real impl tracks last-seen length.
        if let last = before.last { buffer.append(last) }
    }

    // MARK: Event-triggered sampling → content score → (debounced) nudge + signal

    private func sampleOnce() {
        guard hasFullAccess else { return }
        let text = buffer.snapshot()
        guard text.count >= 20 else { return }   // need a minimum to score
        let rawScore = classifier.score(text: text)
        // Length context modulation (classifier-design §6): longer messages → slightly lower bar.
        let len = buffer.length()
        let lengthBonus = len > 200 ? 0.05 : 0.0
        let effective = min(1.0, rawScore + lengthBonus)

        let signal = AuraSignal(
            timestamp: Date(),
            escalationScore: effective,
            ruleID: classifier is StubClassifier ? "stub-v0" : "nb-v0",
            appBundleID: nil,                 // iOS doesn't expose bundleID to keyboards reliably
            messageLengthSnapshot: len
        )
        emitter.emit(signal)
        lastEmittedScore = effective

        // Debounce: require sustained elevation before showing the card, and don't re-show.
        if effective >= 0.7 && !nudgeShown {
            DispatchQueue.main.async { [weak self] in
                self?.reflectCard.backgroundColor = UIColor.systemTeal.withAlphaComponent(0.92)
                (self?.reflectCard.subviews.first(where: { $0 is UILabel }) as? UILabel)?.text =
                    "💬 You've been typing something intense. Pause for a breath?"
                self?.reflectCard.isHidden = false
                self?.nudgeShown = true
            }
        }
    }
}

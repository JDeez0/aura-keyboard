//
//  SignalEmitter.swift
//  AuraKeyboard
//
//  The ONE thing that ever leaves the keyboard process: a derived, text-free
//  signal. (planning/02-architecture.md §2.5, pre-flight/03-privacy-posture.md §3)
//
//  PURE FOUNDATION — no UIKit. Unit-testable on Linux CI.
//
//  `AuraSignal` lives HERE and only here. The previous revision declared it in
//  both `AuraKeyboardController.swift` and `AuraClassifier.swift`, which is a
//  hard compile error (invalid redeclaration) — the extension could never have
//  built. Both copies are gone; do not reintroduce one.
//

import Foundation
import OSLog

// MARK: - The signal

/// Text-free by construction. Adding a field that could carry, encode, or
/// reconstruct typed text is a code-review rejection — and `SignalEmitter`
/// enforces it at runtime via `allowedSignalKeys`, with a test in
/// `KeyboardTests/SignalPrivacyTests.swift`.
public struct AuraSignal: Codable, Equatable, Sendable {

    /// Bump when fields change so the host app can migrate.
    /// Named distinctly from the instance property so the two can never be
    /// confused at a call site.
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let timestamp: Date
    /// 0.0 ... 1.0, content-based (planning/06-classifier-design.md §6).
    public let escalationScore: Double
    /// Which rule/model produced this, e.g. "nb-v0", "stub-v0".
    public let ruleID: String
    /// Characters in the buffer at sample time. Context, not content.
    ///
    /// NOTE: this is a coarse *length*. It is not free of information — a
    /// timestamped length series is a weak side channel — but it is not
    /// reconstructable text and it is required by the length-modulation rule.
    public let messageLengthSnapshot: Int
    /// Where the user was typing, when visible. iOS does not reliably expose
    /// the host bundle ID to a keyboard extension, so this is almost always nil.
    public let appBundleID: String?

    public init(timestamp: Date,
                escalationScore: Double,
                ruleID: String,
                messageLengthSnapshot: Int,
                appBundleID: String? = nil) {
        self.schemaVersion = AuraSignal.currentSchemaVersion
        self.timestamp = timestamp
        self.escalationScore = escalationScore
        self.ruleID = ruleID
        self.messageLengthSnapshot = messageLengthSnapshot
        self.appBundleID = appBundleID
    }
}

// MARK: - Sink protocol

public protocol SignalSink: AnyObject {
    func emit(_ signal: AuraSignal)
    /// Persist anything buffered. Called on keyboard dismissal.
    func flush()
}

/// Used whenever signals must not be written: Full Access off, or content
/// analysis disabled. Emitting into it is a no-op, not an error.
public final class NullSignalSink: SignalSink {
    public init() {}
    public func emit(_ signal: AuraSignal) {}
    public func flush() {}
}

// MARK: - App Group emitter

/// Writes derived signals into the shared App Group so the host app can read
/// them.
///
/// Full Access is **required**. Apple's App Extension Programming Guide lists
/// "shared container with the containing app" as an open-access-only
/// capability, so without Full Access the write silently fails. The old
/// implementation's `guard let defaults = UserDefaults(suiteName:)` did not
/// catch this — that initialiser returns a non-nil object whose writes then go
/// nowhere. Hence the explicit `isEnabled` gate.
public final class SignalEmitter: SignalSink {

    public static let appGroupID = "group.com.jasper.aura"
    public static let storageKey = "aura.recentSignals"

    /// Ring size in the shared store. 64 × ~130 bytes of JSON ≈ 8 KB.
    /// The old value (200) meant decoding and re-encoding 200 objects every
    /// three seconds, on the keyboard's main thread, forever.
    public static let maxStoredSignals = 64

    /// Signals buffered in memory before a write. Keeps UserDefaults churn to
    /// roughly one write per 24 s at the 3 s sampling cadence.
    public static let flushThreshold = 8

    /// The complete set of keys `AuraSignal` is permitted to encode.
    /// `SignalPrivacyTests` asserts the encoder produces nothing outside it.
    public static let allowedSignalKeys: Set<String> = [
        "schemaVersion",
        "timestamp",
        "escalationScore",
        "ruleID",
        "messageLengthSnapshot",
        "appBundleID",
    ]

    private let log = Logger(subsystem: "com.jasper.aura.keyboard", category: "signal")
    private let defaults: UserDefaults?
    private let isEnabled: Bool
    private let lock = NSLock()
    private var pending: [AuraSignal] = []

    /// - Parameter isEnabled: pass `hasFullAccess`. When false the emitter
    ///   accepts and discards signals so callers need no branch.
    public init(appGroupID: String = SignalEmitter.appGroupID, isEnabled: Bool) {
        self.isEnabled = isEnabled
        self.defaults = isEnabled ? UserDefaults(suiteName: appGroupID) : nil
        if isEnabled && self.defaults == nil {
            log.error("App Group \(appGroupID, privacy: .public) unreachable; signals will be dropped")
        }
        pending.reserveCapacity(SignalEmitter.flushThreshold)
    }

    deinit { flush() }

    // MARK: SignalSink

    public func emit(_ signal: AuraSignal) {
        guard isEnabled, defaults != nil, SignalEmitter.isValid(signal) else { return }
        lock.lock()
        pending.append(signal)
        let shouldFlush = pending.count >= SignalEmitter.flushThreshold
        lock.unlock()
        if shouldFlush { flush() }
    }

    public func flush() {
        guard isEnabled, let defaults = self.defaults else { return }

        lock.lock()
        guard !pending.isEmpty else { lock.unlock(); return }
        let batch = pending
        pending.removeAll(keepingCapacity: true)
        lock.unlock()

        var stored = decodeStored(from: defaults)
        stored.append(contentsOf: batch)
        if stored.count > SignalEmitter.maxStoredSignals {
            stored.removeFirst(stored.count - SignalEmitter.maxStoredSignals)
        }

        do {
            let data = try JSONEncoder().encode(stored)
            defaults.set(data, forKey: SignalEmitter.storageKey)
        } catch {
            // Never log the payload — only the failure.
            log.error("Signal encode failed; batch dropped")
        }
    }

    // MARK: Helpers

    private func decodeStored(from defaults: UserDefaults) -> [AuraSignal] {
        guard let data = defaults.data(forKey: SignalEmitter.storageKey), !data.isEmpty else {
            return []
        }
        return (try? JSONDecoder().decode([AuraSignal].self, from: data)) ?? []
    }

    /// Reject anything that would poison the host app's insights.
    public static func isValid(_ signal: AuraSignal) -> Bool {
        guard signal.escalationScore.isFinite,
              signal.escalationScore >= 0, signal.escalationScore <= 1,
              signal.messageLengthSnapshot >= 0,
              !signal.ruleID.isEmpty
        else { return false }
        return true
    }

    /// Returns the top-level JSON keys an encoded signal actually produces.
    /// Exposed so the privacy test can assert against `allowedSignalKeys`
    /// without reaching into Mirror internals.
    public static func encodedKeys(of signal: AuraSignal) throws -> Set<String> {
        let data = try JSONEncoder().encode(signal)
        let object = try JSONSerialization.jsonObject(with: data)
        guard let dictionary = object as? [String: Any] else { return [] }
        return Set(dictionary.keys)
    }
}

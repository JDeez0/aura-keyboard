//
//  SignalEmitter.swift
//  AuraKeyboard
//
//  The ONLY things that ever leave the keyboard process: a derived, text-free
//  signal, and a text-free heartbeat.
//  (planning/02-architecture.md §2.5, pre-flight/03-privacy-posture.md §3)
//
//  PURE FOUNDATION — no UIKit. Unit-testable on Linux CI.
//
//  ------------------------------------------------------------------------
//  WHERE `AuraSignal` WENT
//  ------------------------------------------------------------------------
//  It used to be declared here, and simultaneously in
//  `app-host/ios/AuraHost/Core/Models/AuraSignal.swift`. Two declarations of the
//  definition of what crosses a process boundary is what PG009 exists to stop: they
//  drift apart silently and then encode/decode mismatched formats.
//
//  There is now one declaration, in `Shared/AuraSignalKit/AuraSignal.swift`, and both
//  targets link it. The version that survived is the host app's, because it was strictly
//  stronger: it validates the score range and the length, validates `ruleID` as a
//  charset-capped slug and `appBundleID` as reverse-DNS, rejects unknown wire keys, and
//  refuses unknown schema versions. The copy that used to live here did none of that.
//
//  The wire format is unchanged — same App Group, same `aura.recentSignals` key, same
//  plain-`JSONEncoder` date strategy, same six keys. See the header of
//  `Shared/AuraSignalKit/AuraSignal.swift` for the field-by-field comparison.
//
//  Two consequences for call sites in this target:
//    • `AuraSignal.init` now **throws**. Constructing one with a NaN score or a
//      malformed rule id used to sail through and land in the host's insights.
//    • `ruleID: String` is now `source: SignalSourceTag`, and `messageLengthSnapshot`
//      is now `messageLength`. The *wire keys* keep their old names, so nothing on
//      disk or in the shared container changes.
//

import Foundation
import AuraSignalKit
#if canImport(OSLog)
import OSLog
#endif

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
///
/// This type is also the single place in the keyboard target that opens the shared
/// container, so every outbound byte is greppable from one file.
public final class SignalEmitter: SignalSink {

    /// Aliases onto the shared module's single definition, kept so existing call sites
    /// in this target (`ReflectPromptStore`, the tests) keep compiling. These are not
    /// copies — change `AuraWire` and both move.
    public static let appGroupID = AuraWire.sharedContainerIdentifier
    public static let storageKey = AuraWire.recentSignalsKey

    /// Ring size in the shared store. 64 × ~130 bytes of JSON ≈ 8 KB.
    /// The old value (200) meant decoding and re-encoding 200 objects every
    /// three seconds, on the keyboard's main thread, forever.
    public static let maxStoredSignals = 64

    /// Signals buffered in memory before a write. Keeps UserDefaults churn to
    /// roughly one write per 24 s at the 3 s sampling cadence.
    public static let flushThreshold = 8

    /// The complete set of keys `AuraSignal` is permitted to encode.
    ///
    /// This is now *the same value* as `AuraSignal.WireKey.all` rather than a
    /// hand-maintained list beside it. The old list was a second copy of the wire
    /// format, one edit away from disagreeing with the encoder it was supposed to
    /// police — the same class of bug as the duplicated struct.
    public static let allowedSignalKeys: Set<String> = AuraSignal.WireKey.all

    #if canImport(OSLog)
    private let log = Logger(subsystem: AuraWire.keyboardBundleID, category: "signal")
    #endif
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
            #if canImport(OSLog)
            // Constant message, no interpolation. The App Group identifier is a
            // build-time constant and interpolating it would leak nothing — but the
            // keyboard target's rule is constant-only logging with no exceptions, and a
            // rule with an "obviously safe value" carve-out is a rule that erodes. The
            // identifier is one grep away in `AuraWire` for anyone debugging this.
            log.error("shared container unreachable; signals will be dropped")
            #endif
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
            #if canImport(OSLog)
            // Never log the payload — only the failure.
            log.error("signal encode failed; batch dropped")
            #endif
        }
    }

    // MARK: Heartbeat

    /// Tell the host app the keyboard ran, and whether Full Access is on.
    ///
    /// `KeyboardBridge.status(now:)` treats this as its strongest evidence about install
    /// state. Without it the host falls back to (a) the presence of signals, which only
    /// proves Full Access *was* on at some point, and (b) the undocumented
    /// `AppleKeyboards` defaults key, which can only ever say "installed", never "not".
    /// Onboarding cannot confirm the Full Access step from either, which is why it
    /// currently has to say "we can't tell".
    ///
    /// Written on every appearance rather than once: `lastActiveAt` is what makes a
    /// stale heartbeat detectable, and the host treats anything older than 30 days as
    /// no evidence at all.
    ///
    /// PRIVACY: three fields — a `Date`, a `Bool`, and a build-time constant slug. There
    /// is no code path from the ring buffer to any of them. `KeyboardHeartbeat` conforms
    /// to `TextFreePayload` and the host's `PrivacyInvariantTests` verifies that claim by
    /// reflection over the type's stored properties.
    ///
    /// - Returns: whether the heartbeat was actually written. `false` is expected and
    ///   normal without Full Access; it is not an error.
    @discardableResult
    public static func writeHeartbeat(
        hasFullAccess: Bool,
        now: Date = Date(),
        appGroupID: String = SignalEmitter.appGroupID
    ) -> Bool {
        // Without Full Access the shared container is closed and the write evaporates
        // silently, so there is nothing to attempt. This is also what makes the absence
        // of a heartbeat informative rather than ambiguous.
        guard hasFullAccess, let defaults = UserDefaults(suiteName: appGroupID) else {
            return false
        }
        let beat = KeyboardHeartbeat(lastActiveAt: now,
                                     hasFullAccess: hasFullAccess,
                                     keyboardBuild: AuraWire.keyboardBuildTag)
        // Plain `JSONEncoder()` — the host reads this with `AuraCoders.wireDecoder`,
        // which is documented to stay at the defaults for exactly this reason.
        guard let encoded = try? JSONEncoder().encode(beat) else { return false }
        defaults.set(encoded, forKey: AuraWire.heartbeatKey)
        return true
    }

    // MARK: Helpers

    private func decodeStored(from defaults: UserDefaults) -> [AuraSignal] {
        guard let data = defaults.data(forKey: SignalEmitter.storageKey), !data.isEmpty else {
            return []
        }
        return SignalEmitter.decodeBatch(data)
    }

    /// Decodes element by element so one signal the strict decoder rejects cannot
    /// destroy the whole ring.
    ///
    /// This mirrors `SignalDecoding.decodeBatch` on the host side, and it is not
    /// optional cleanup: now that `AuraSignal` rejects unknown keys and out-of-range
    /// values, the old `try? JSONDecoder().decode([AuraSignal].self, …)` would throw
    /// away every signal in the buffer because of one bad element — and `try?` would
    /// make that indistinguishable from an empty buffer.
    static func decodeBatch(_ data: Data) -> [AuraSignal] {
        guard let elements = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else {
            return []
        }
        let decoder = JSONDecoder()
        var out: [AuraSignal] = []
        out.reserveCapacity(elements.count)
        for element in elements {
            guard JSONSerialization.isValidJSONObject([element]),
                  let elementData = try? JSONSerialization.data(withJSONObject: element),
                  let signal = try? decoder.decode(AuraSignal.self, from: elementData)
            else { continue }
            out.append(signal)
        }
        return out
    }

    /// Reject anything that would poison the host app's insights.
    ///
    /// `AuraSignal.init` already enforces most of this — it throws on a non-finite or
    /// out-of-range score and on a negative length, and `SignalSourceTag` cannot be
    /// empty. This stays as a second gate because signals also arrive by *decoding*
    /// (`decodeBatch` above re-reads the existing ring before appending), and because a
    /// sink that silently drops is cheaper than a throw on the keyboard's main thread.
    public static func isValid(_ signal: AuraSignal) -> Bool {
        guard signal.escalationScore.isFinite,
              signal.escalationScore >= 0, signal.escalationScore <= 1,
              signal.messageLength >= 0,
              !signal.source.rawValue.isEmpty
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

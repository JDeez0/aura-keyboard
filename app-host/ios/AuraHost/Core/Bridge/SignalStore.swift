//
//  SignalStore.swift
//  AuraHost — Core/Bridge
//
//  Reading what the keyboard wrote. This is the inbound half of the App Group boundary
//  and the only place untrusted bytes enter the host app.
//
//  Verified against the keyboard's `SignalEmitter` (app-host/keyboards/ios/):
//    App Group   group.com.jasper.aura        == AppGroup.identifier
//    key         aura.recentSignals           == AppGroup.Key.recentSignals
//    encoder     plain JSONEncoder()          == AuraCoders.wireEncoder
//    keys        schemaVersion, timestamp, level, lengthBucket, source
//                                             == AuraSignal.WireKey.all
//
//  Schema v2. `escalationScore` and `messageLengthSnapshot` are gone (privacy audit B1,
//  B2), `ruleID` was renamed `source`, `appBundleID` was deleted (B3), and the timestamp
//  arrives rounded to 15 minutes. There is no v1 path: a v1 payload is refused by the
//  field allowlist and counted as a rejection, which is this layer's normal fail-closed
//  behaviour rather than a special case. See the header of `AuraSignalKit/AuraSignal.swift`.
//  The emitter buffers 8 signals before flushing and keeps a 64-entry ring, so the host
//  sees bursts with up to ~24 s of latency and a shallower history than the old 200-entry
//  buffer. Neither matters to correctness here: ingestion is watermarked, and the
//  evaluator anchors its sustain window on the newest *signal* rather than on `now`.
//
//  Three properties this layer guarantees:
//
//  1. **Fail-closed per signal.** A malformed or unexpected signal is rejected and
//     counted; it does not abort the batch, and it does not slip through. The one
//     rejection reason that matters — `.unexpectedField` — means a keyboard build has
//     started emitting something the host does not recognise, and it is surfaced to the
//     user in Settings → Diagnostics.
//  2. **Idempotence.** The keyboard rewrites its entire 200-signal rolling array on
//     every emit, so the host re-reads the same signals many times. A timestamp
//     watermark plus a fingerprint set for the tie case makes re-ingestion a no-op.
//  3. **No payload echo.** Nothing from a rejected signal is logged or stored beyond a
//     sanitized field *name*.
//

import Foundation
import AuraSignalKit
#if canImport(OSLog)
import OSLog
#endif

struct SignalReadResult: Equatable {
    var signals: [AuraSignal]
    var rejections: [SignalRejection]

    static let empty = SignalReadResult(signals: [], rejections: [])
}

protocol SignalStore: AnyObject {
    /// Everything currently in the shared buffer, in the order the keyboard wrote it.
    func readAll(now: Date) -> SignalReadResult
    /// Empty the shared buffer. Only used by "delete all my data".
    func clear()
}

// MARK: - Real store

/// Reads the App Group `UserDefaults` array that `SignalEmitter` in
/// `app-host/keyboards/ios/AuraKeyboardController.swift` writes.
final class AppGroupSignalStore: SignalStore, @unchecked Sendable {

    private let defaults: UserDefaults?
    private let key: String
    #if canImport(OSLog)
    private let log = Logger(subsystem: AppGroup.hostBundleID, category: "ingest")
    #endif

    init(defaults: UserDefaults? = AppGroup.sharedDefaults(), key: String = AppGroup.Key.recentSignals) {
        self.defaults = defaults
        self.key = key
    }

    func readAll(now: Date) -> SignalReadResult {
        guard let defaults else {
            #if canImport(OSLog)
            log.error("App Group defaults unavailable — check the App Groups capability")
            #endif
            return .empty
        }
        guard let data = defaults.data(forKey: key) else { return .empty }
        return SignalDecoding.decodeBatch(data, now: now)
    }

    func clear() {
        defaults?.removeObject(forKey: key)
    }
}

// MARK: - Decoding

enum SignalDecoding {

    /// Decodes the array element-by-element so one bad signal cannot destroy the batch.
    ///
    /// `JSONDecoder` has no partial-failure mode for arrays, so the array is split with
    /// `JSONSerialization` first and each element decoded on its own.
    static func decodeBatch(_ data: Data, now: Date) -> SignalReadResult {
        guard let elements = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else {
            return SignalReadResult(
                signals: [],
                rejections: [SignalRejection(reason: .notAnObject, at: now)]
            )
        }

        var signals: [AuraSignal] = []
        var rejections: [SignalRejection] = []
        let decoder = AuraCoders.wireDecoder

        for element in elements {
            guard JSONSerialization.isValidJSONObject([element]),
                  let elementData = try? JSONSerialization.data(withJSONObject: element) else {
                rejections.append(SignalRejection(reason: .notAnObject, at: now))
                continue
            }
            do {
                signals.append(try decoder.decode(AuraSignal.self, from: elementData))
            } catch {
                rejections.append(SignalRejection(from: error, at: now))
            }
        }

        return SignalReadResult(signals: signals, rejections: rejections)
    }

    /// Inverse, for tests and fixtures. Produces bytes indistinguishable from the
    /// keyboard's own output.
    static func encodeBatch(_ signals: [AuraSignal]) throws -> Data {
        try AuraCoders.wireEncoder.encode(signals)
    }
}

// MARK: - Test store

final class InMemorySignalStore: SignalStore, @unchecked Sendable {

    private let lock = NSLock()
    private var buffer: Data?
    private(set) var clearCount = 0

    init(signals: [AuraSignal] = []) {
        buffer = try? SignalDecoding.encodeBatch(signals)
    }

    /// Seed with arbitrary bytes, so tests can inject a malformed or hostile payload
    /// (for example one carrying a `text` field) and assert it is rejected.
    init(rawJSON: String) {
        buffer = rawJSON.data(using: .utf8)
    }

    func readAll(now: Date) -> SignalReadResult {
        lock.lock(); defer { lock.unlock() }
        guard let buffer else { return .empty }
        return SignalDecoding.decodeBatch(buffer, now: now)
    }

    func clear() {
        lock.lock(); defer { lock.unlock() }
        buffer = nil
        clearCount += 1
    }

    func append(_ signals: [AuraSignal]) {
        lock.lock(); defer { lock.unlock() }
        var existing: [AuraSignal] = []
        if let buffer {
            existing = SignalDecoding.decodeBatch(buffer, now: Date()).signals
        }
        existing.append(contentsOf: signals)
        buffer = try? SignalDecoding.encodeBatch(existing)
    }

    func replace(rawJSON: String) {
        lock.lock(); defer { lock.unlock() }
        buffer = rawJSON.data(using: .utf8)
    }
}

// MARK: - Ingestion (watermark + bookkeeping)

struct SignalIngestion: Equatable {
    /// Signals not seen before, oldest first.
    var newSignals: [AuraSignal]
    var rejections: [SignalRejection]
    /// The advanced state to persist.
    var state: IngestionState
}

enum SignalIngestor {

    /// Pure function: current bookkeeping + what the store returned → what is new.
    /// No I/O, so the whole de-duplication contract is unit-testable.
    static func ingest(_ read: SignalReadResult, state: IngestionState) -> SignalIngestion {
        var state = state
        let sorted = read.signals.sorted { $0.timestamp < $1.timestamp }

        var fresh: [AuraSignal] = []
        for signal in sorted {
            guard let watermark = state.watermark else {
                fresh.append(signal)
                continue
            }
            if signal.timestamp > watermark {
                fresh.append(signal)
            } else if signal.timestamp == watermark,
                      !state.fingerprintsAtWatermark.contains(signal.fingerprint) {
                fresh.append(signal)
            }
        }

        if let newest = sorted.last?.timestamp {
            if state.watermark == nil || newest > state.watermark! {
                state.watermark = newest
                state.fingerprintsAtWatermark = Set(
                    sorted.filter { $0.timestamp == newest }.map(\.fingerprint)
                )
            } else if newest == state.watermark {
                state.fingerprintsAtWatermark.formUnion(
                    sorted.filter { $0.timestamp == newest }.map(\.fingerprint)
                )
            }
        }

        state.totalAccepted += fresh.count
        state.record(rejections: read.rejections)

        return SignalIngestion(newSignals: fresh, rejections: read.rejections, state: state)
    }
}

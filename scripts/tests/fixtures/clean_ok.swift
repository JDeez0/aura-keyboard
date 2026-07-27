// CONTROL FIXTURE — this file is CORRECT and must produce ZERO findings.
//
// A checker that flags everything is worse than no checker: people learn to
// scroll past it. This fixture is the guard's own false-positive test. If a new
// rule makes this file red, the rule is wrong, not the file.

import Foundation
import OSLog

/// Text-free by construction. Every field is a scalar or a closed-set constant.
struct AuraSignal: Codable {
    let timestamp: Date
    let escalationScore: Double
    let ruleID: String                  // grandfathered: build-time constant
    let appBundleID: String?            // grandfathered: context, not content
    let messageLengthSnapshot: Int
}

/// RAM-only. Never persisted, cleared on dismiss.
final class TextRingBuffer {
    static let capacity = 512
    private var storage: [Character] = []

    func append(_ s: String) {
        storage.append(contentsOf: s)
        if storage.count > Self.capacity {
            storage.removeFirst(storage.count - Self.capacity)
        }
    }

    func snapshot() -> String { String(storage) }
    func length() -> Int { storage.count }
    func clear() { storage.removeAll() }
}

final class CleanEmitter {

    static let appGroup = "group.com.jasper.aura"
    private let log = OSLog(subsystem: "com.jasperdeen.aura.keyboard", category: "signal")
    private let buffer = TextRingBuffer()

    /// Score in memory, emit the derived number, keep the text local.
    func sampleOnce(scorer: (String) -> Double) {
        let score = scorer(buffer.snapshot())
        let signal = AuraSignal(
            timestamp: Date(),
            escalationScore: score,
            ruleID: "nb-v0",
            appBundleID: nil,
            messageLengthSnapshot: buffer.length()
        )
        emit(signal)
    }

    /// Only the Codable, text-free struct crosses the App Group boundary.
    func emit(_ signal: AuraSignal) {
        guard let defaults = UserDefaults(suiteName: Self.appGroup) else {
            os_log("App Group unreachable", log: log, type: .error)
            return
        }
        if let data = try? JSONEncoder().encode([signal]) {
            defaults.set(data, forKey: "aura.recentSignals")
        }
    }

    /// Diagnostics carry scalars and constants only.
    func logHealth(hasFullAccess: Bool) {
        os_log("fullAccess=%{public}@ cap=%{public}d", log: log, type: .info,
               String(hasFullAccess), TextRingBuffer.capacity)
    }
}

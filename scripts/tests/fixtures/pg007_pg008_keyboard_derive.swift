// DELIBERATELY BAD FIXTURE — do not fix, do not copy. See README.md.
// Rules under test: PG007 (audit CI-2c) and PG008 (audit CI-2a/2b)
//
// These two rules come from docs/audits/privacy-security-audit.md §4.1. The
// audit's argument is that the obvious rules ("ban %{public}", "don't log the
// buffer") both miss the real leak, which used %d on an Int derived from a
// hash. So: inside the keyboard target, nothing dynamic may be logged and
// nothing may be derived from the buffer except the classifier score.

import Foundation
import OSLog
import CryptoKit

final class FixtureKeyboardDerive {

    private let log = OSLog(subsystem: "com.jasperdeen.aura.keyboard", category: "spike")
    private let logger = Logger(subsystem: "com.jasperdeen.aura.keyboard", category: "spike")
    private let buffer = TextRingBuffer()

    // --- PG007: a hash of user text is user text ---

    /// This is the verified leak, transcribed from the spike README. The
    /// comment there calls it "a derived signal — never the raw text". It is
    /// a 10-bit fingerprint of the last characters typed, logged in the clear.
    func spikeDerivedSignal(sample: String) {
        let derivedHash = abs(sample.hashValue % 1000)
        os_log("SPIKE: derivedSig=%d", log: log, type: .info, derivedHash)
    }

    func digestIt(sample: String) -> String {
        return SHA256.hash(data: Data(sample.utf8)).description
    }

    func encodeIt(sample: String) -> String {
        return Data(sample.utf8).base64EncodedString
    }

    func hashIntoIt(sample: String, hasher: inout Hasher) {
        hasher.combine(sample)
        sample.hash(into: &hasher)
    }

    // --- PG008: the keyboard logs constants, or nothing ---

    func logsAScalar(count: Int) {
        os_log("buffer length %d", log: log, type: .info, count)
    }

    func logsViaInterpolation(score: Double) {
        logger.info("score was \(score, privacy: .public)")
    }

    func assertsWithInterpolation(sample: String) {
        assert(sample.count > 0, "buffer was \(sample)")
    }

    // --- these must NOT be flagged ---

    /// A constant lifecycle message is exactly what the keyboard's log is for.
    func logsAConstant() {
        os_log("Full Access enabled", log: log, type: .info)
    }
}

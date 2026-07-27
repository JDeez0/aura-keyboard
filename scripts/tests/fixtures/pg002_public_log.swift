// DELIBERATELY BAD FIXTURE — do not fix, do not copy. See README.md.
// Rule under test: PG002 (typed text emitted at public log privacy)

import Foundation
import OSLog

final class FixtureLogging {

    private let log = OSLog(subsystem: "com.jasperdeen.aura.keyboard", category: "dbg")
    private let logger = Logger(subsystem: "com.jasperdeen.aura.keyboard", category: "dbg")
    private let buffer = TextRingBuffer()

    /// The classic debugging accident: "I'll just look at what it scored."
    func debugScore() {
        let typedText = buffer.snapshot()
        os_log("scoring %{public}@", log: log, type: .info, typedText)
    }

    /// Taint propagates through an intermediate binding.
    func debugIndirect() {
        let snapshot = buffer.snapshot()
        let forLogging = snapshot
        os_log("buffer=%{public}@", log: log, type: .debug, forLogging)
    }

    /// The modern Logger equivalent. `.public` is an explicit opt-out of the
    /// redaction that would otherwise protect this.
    func debugModern() {
        let messageBody = buffer.snapshot()
        logger.info("composed: \(messageBody, privacy: .public)")
    }

    /// print() is not redacted at all.
    func debugPrint() {
        let draftText = buffer.snapshot()
        print("draft is now: \(draftText)")
    }

    /// Unconstrained sink: forwards an arbitrary String at %{public}, so the
    /// leak ends up at a call site the checker cannot see.
    private func diag(_ messageText: String) {
        os_log("%{public}@", log: log, type: .info, messageText)
    }

    // --- these must NOT be flagged ---

    func safeScalar(hasFullAccess: Bool, count: Int) {
        os_log("fullAccess=%{public}@ n=%{public}d", log: log, type: .info,
               String(hasFullAccess), count)
    }

    func safeRedactedByDefault() {
        let typedText = buffer.snapshot()
        os_log("scored %@", log: log, type: .info, typedText)   // private by default
    }

    func safeLengthOnly() {
        let messageLength = buffer.snapshot().count
        os_log("len=%{public}d", log: log, type: .info, messageLength)
    }
}

// DELIBERATELY BAD FIXTURE — do not fix, do not copy. See README.md.
// Rule under test: PG000 (suppression without a reason)
//
// A suppression mechanism with no cost is a mechanism for deleting the rule.
// The guard demands a written reason so that "// privacy-guard: allow" is a
// sentence a reviewer can disagree with, not a magic word that makes CI green.

import Foundation

final class FixtureSuppressions {

    private let buffer = TextRingBuffer()

    /// No reason at all — must be reported as PG000.
    func sloppy() {
        let typedText = buffer.snapshot()
        let defaults = UserDefaults(suiteName: "group.com.jasper.aura")!
        defaults.set(typedText, forKey: "aura.msg")  // privacy-guard: allow PG004
    }

    /// Reason too short to mean anything — must be reported as PG000.
    func lazier() {
        let messageBody = buffer.snapshot()
        let defaults = UserDefaults(suiteName: "group.com.jasper.aura")!
        defaults.set(messageBody, forKey: "aura.msg2")  // privacy-guard: allow PG004 ok
    }

    /// A real, arguable justification — this one suppresses successfully, and
    /// the PG004 finding on the next line must NOT appear.
    func justified() {
        let defaults = UserDefaults(suiteName: "group.com.jasper.aura")!
        // privacy-guard: allow PG004 key is named for the UI section, value is an Int index
        defaults.set(3, forKey: "aura.messageTabIndex")
    }
}

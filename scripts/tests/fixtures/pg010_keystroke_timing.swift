// DELIBERATELY BAD FIXTURE — do not fix, do not copy. See README.md.
// Rule under test: PG010 (no inter-keystroke timing signal in the keyboard target)
//
// R30 / CON9: the EU AI Act and Washington RCW 19.373 both classify *how*
// someone types — timing, not content — as biometric data. Message length is
// safe; the interval between two keystrokes is not, ever.

import UIKit

final class FixtureKeystrokeTiming {

    private var lastKeyDownTimestamp: TimeInterval = 0     // flagged: keyDownTimestamp
    private var interKeyIntervals: [TimeInterval] = []      // flagged: interKeyInterval

    func recordKeystroke(now: TimeInterval) {
        let interKeystrokeInterval = now - lastKeyDownTimestamp   // flagged
        interKeyIntervals.append(interKeystrokeInterval)
        lastKeyDownTimestamp = now
    }

    func estimateTypingSpeed() -> Double {                  // flagged: typingSpeed
        let wordsPerMinute = 60.0 / (interKeyIntervals.reduce(0, +) / Double(interKeyIntervals.count))
        return wordsPerMinute                                // flagged: wordsPerMinute
    }

    func keystrokeCadenceScore() -> Double {                 // flagged: keystrokeCadence
        return interKeyIntervals.reduce(0, +)
    }
}

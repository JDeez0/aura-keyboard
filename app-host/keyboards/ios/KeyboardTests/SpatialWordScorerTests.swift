//
//  SpatialWordScorerTests.swift
//  AuraKeyboardTests
//
//  The spatial word scorer is the core of autocorrect step 1 — ranking words by
//  where the finger actually landed. These tests pin the behaviour that matters:
//  the word matching the taps wins, a near-miss still resolves to the intended
//  word, and dropped/extra taps are handled by the alignment rather than
//  wrecking the score.
//

import XCTest
@testable import AuraKeyboard

final class SpatialWordScorerTests: XCTestCase {

    // A tiny one-row QWERTY-ish strip: q w e r t y u i o p, each a 20x30 key
    // abutting the next, so key centers are at x = 10, 30, 50, ... y = 15.
    private func stripKeyboard() -> SpatialWordScorer.Keyboard {
        let letters = Array("qwertyuiop")
        var frames: [Character: LayoutRect] = [:]
        for (i, ch) in letters.enumerated() {
            frames[ch] = LayoutRect(x: Double(i) * 20, y: 0, width: 20, height: 30)
        }
        return SpatialWordScorer.Keyboard(keyFrames: frames)
    }

    /// Center of the key that types `ch`, for building clean synthetic taps.
    private func center(_ ch: Character, _ kb: SpatialWordScorer.Keyboard) -> TouchDecoder.Point {
        let f = kb.keyFrames[ch]!
        return (x: f.x + f.width / 2, y: f.y + f.height / 2)
    }

    func testExactTapsFavourTheTypedWord() {
        let kb = stripKeyboard()
        let taps = [center("t", kb), center("i", kb), center("e", kb)] // t i e
        let tie = SpatialWordScorer.spatialCost(of: "tie", taps: taps, keyboard: kb)
        let toe = SpatialWordScorer.spatialCost(of: "toe", taps: taps, keyboard: kb)
        // "tie" is exactly what was tapped; "toe" needs an o where an i was hit.
        XCTAssertLessThan(tie, toe)
    }

    func testNearMissStillPrefersTheIntendedWord() {
        let kb = stripKeyboard()
        // Aim for "toe" but the middle tap lands slightly left of 'o' (toward 'i').
        let oFrame = kb.keyFrames["o"]!
        let iFrame = kb.keyFrames["i"]!
        let betweenX = (oFrame.x + oFrame.width / 2) * 0.7 + (iFrame.x + iFrame.width / 2) * 0.3
        let taps = [center("t", kb), (x: betweenX, y: 15), center("e", kb)]
        let toe = SpatialWordScorer.spatialCost(of: "toe", taps: taps, keyboard: kb)
        let tie = SpatialWordScorer.spatialCost(of: "tie", taps: taps, keyboard: kb)
        // The tap is still closer to 'o' than 'i', so "toe" wins.
        XCTAssertLessThan(toe, tie)
    }

    func testRankOrdersByCost() {
        let kb = stripKeyboard()
        let taps = [center("t", kb), center("i", kb), center("e", kb)]
        let ranked = SpatialWordScorer.rank(["toe", "tie", "toy"], taps: taps, keyboard: kb)
        XCTAssertEqual(ranked.first?.word, "tie")
        // Costs are non-decreasing.
        for i in 1..<ranked.count { XCTAssertLessThanOrEqual(ranked[i - 1].cost, ranked[i].cost) }
    }

    func testOmittedKeyIsRecoveredByAlignment() {
        let kb = stripKeyboard()
        // User typed "tp" but meant "top" (dropped the 'o').
        let taps = [center("t", kb), center("p", kb)]
        let top = SpatialWordScorer.spatialCost(of: "top", taps: taps, keyboard: kb)
        // A 3-letter candidate against 2 taps must pay one deletion, but the two
        // real taps still match t and p well, so the cost stays finite/moderate,
        // not the huge value a naive length-mismatch would give.
        XCTAssertLessThan(top, SpatialWordScorer.Penalties.default.deletion * 3)
    }

    func testExtraTapIsAbsorbedAsInsertion() {
        let kb = stripKeyboard()
        let clean = [center("t", kb), center("i", kb), center("e", kb)]
        // "tie" with an accidental extra 'e' tap at the end -> 4 taps, 3 letters.
        let withExtra = clean + [center("e", kb)]
        let cleanCost = SpatialWordScorer.spatialCost(of: "tie", taps: clean, keyboard: kb)
        let extraCost = SpatialWordScorer.spatialCost(of: "tie", taps: withExtra, keyboard: kb)
        // The three real taps still match; the fourth resolves as exactly one
        // insertion — so the extra tap costs precisely one insertion penalty on
        // top of the clean word, not a full re-scoring of every tap as a mismatch.
        XCTAssertEqual(extraCost, cleanCost + SpatialWordScorer.Penalties.default.insertion,
                       accuracy: 1e-9)
    }

    func testEmptyInputs() {
        let kb = stripKeyboard()
        XCTAssertEqual(SpatialWordScorer.spatialCost(of: "", taps: [], keyboard: kb), 0)
        XCTAssertEqual(SpatialWordScorer.spatialCost(of: "ab", taps: [], keyboard: kb),
                       SpatialWordScorer.Penalties.default.deletion * 2, accuracy: 1e-9)
        XCTAssertEqual(SpatialWordScorer.spatialCost(of: "", taps: [center("t", kb)], keyboard: kb),
                       SpatialWordScorer.Penalties.default.insertion, accuracy: 1e-9)
    }

    func testCaseInsensitiveKeyLookup() {
        let kb = stripKeyboard()
        let taps = [center("t", kb), center("i", kb), center("e", kb)]
        let lower = SpatialWordScorer.spatialCost(of: "tie", taps: taps, keyboard: kb)
        let capital = SpatialWordScorer.spatialCost(of: "Tie", taps: taps, keyboard: kb)
        // Capitalization must not change the spatial cost (same keys tapped).
        XCTAssertEqual(lower, capital, accuracy: 1e-9)
    }
}

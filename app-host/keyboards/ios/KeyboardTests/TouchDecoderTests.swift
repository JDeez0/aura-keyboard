//
//  TouchDecoderTests.swift
//  KeyboardTests
//
//  UIKit-free, so this runs on Linux via `scripts/swift_test.sh` as well as
//  in Xcode on a Mac.
//
//  The expected values in the size-based tests were computed independently
//  in Python against the same constants before this file was written (not
//  derived from the implementation), specifically so a bug in the Swift
//  couldn't produce a self-confirming test.
//

import XCTest
@testable import AuraKeyboard

final class TouchDecoderTests: XCTestCase {

    func testEmptyCandidatesReturnsNil() {
        let winner = TouchDecoder.bestCandidate(for: (x: 0, y: 0),
                                                among: [] as [TouchDecoder.Candidate<String>])
        XCTAssertNil(winner)
    }

    func testSingleCandidateAlwaysWinsRegardlessOfDistance() {
        let farAway = TouchDecoder.Candidate(id: "a", frame: LayoutRect(x: 0, y: 0, width: 20, height: 40))
        let winner = TouchDecoder.bestCandidate(for: (x: 9_999, y: -9_999), among: [farAway])
        XCTAssertEqual(winner, "a")
    }

    func testTouchAtACandidatesCenterPicksThatCandidate() {
        let near = TouchDecoder.Candidate(id: "near", frame: LayoutRect(x: 0, y: 0, width: 20, height: 40))
        let far = TouchDecoder.Candidate(id: "far", frame: LayoutRect(x: 500, y: 0, width: 20, height: 40))
        let winner = TouchDecoder.bestCandidate(for: (x: 10, y: 20), among: [near, far])
        XCTAssertEqual(winner, "near")
    }

    /// The property Visual Boundary hit-testing cannot express at all: a
    /// touch that has landed in the gap *between* two keys — outside both of
    /// their rendered boundaries — still resolves to whichever one it is
    /// actually closer to, rather than registering as "nothing."
    func testTouchInTheGapBetweenTwoKeysPicksTheNearerOne() {
        // A spans x:[0,20]; B spans x:[40,100]. The touch at x=30 is in the
        // 20pt gap between them, closer to A's center (Δ20) than B's (Δ40).
        let keyA = TouchDecoder.Candidate(id: "A", frame: LayoutRect(x: 0, y: 0, width: 20, height: 40))
        let keyB = TouchDecoder.Candidate(id: "B", frame: LayoutRect(x: 40, y: 0, width: 60, height: 40))
        let winner = TouchDecoder.bestCandidate(for: (x: 30, y: 20), among: [keyA, keyB])
        XCTAssertEqual(winner, "A")
    }

    /// The property that makes this better than plain nearest-center ranking:
    /// at EQUAL raw distance from both centers, the larger candidate wins,
    /// because a larger key's Bayesian variance is larger too — the model
    /// treats a touch as more likely to belong to the target it expects a
    /// wider spread of touches around. Independently verified in Python
    /// (paperDefault constants, mm→pt via 6.42): small-key BTD ≈ 5.8363,
    /// big-key BTD ≈ 5.5914.
    func testAtEqualDistanceTheLargerCandidateWins() {
        let small = TouchDecoder.Candidate(id: "small", frame: LayoutRect(x: -10, y: -20, width: 20, height: 40))
        let big = TouchDecoder.Candidate(id: "big", frame: LayoutRect(x: 0, y: -20, width: 60, height: 40))
        // small's center is (0, 0); big's center is (30, 0). A touch at
        // (15, 0) is 15pt from each.
        let winner = TouchDecoder.bestCandidate(for: (x: 15, y: 0), among: [small, big])
        XCTAssertEqual(winner, "big")
    }

    func testCandidateOrderDoesNotAffectTheWinner() {
        let keyA = TouchDecoder.Candidate(id: "A", frame: LayoutRect(x: 0, y: 0, width: 20, height: 40))
        let keyB = TouchDecoder.Candidate(id: "B", frame: LayoutRect(x: 40, y: 0, width: 60, height: 40))
        let forward = TouchDecoder.bestCandidate(for: (x: 30, y: 20), among: [keyA, keyB])
        let reversed = TouchDecoder.bestCandidate(for: (x: 30, y: 20), among: [keyB, keyA])
        XCTAssertEqual(forward, reversed)
    }

    /// Proves `constants` is actually threaded through the ranking, not
    /// silently ignored in favor of `.paperDefault`: the exact same
    /// equal-distance geometry from `testAtEqualDistanceTheLargerCandidateWins`
    /// resolves differently under "flat" constants (α = 0, so size stops
    /// mattering and variance is identical for every candidate) — a true
    /// tie, broken by list order rather than size. Independently verified in
    /// Python: both candidates compute to exactly 112.5 under these constants.
    func testCustomConstantsChangeTheRanking() {
        let flat = TouchDecoder.Constants(alphaX: 0, absoluteVarianceX: 1,
                                          alphaY: 0, absoluteVarianceY: 1)
        let small = TouchDecoder.Candidate(id: "small", frame: LayoutRect(x: -10, y: -20, width: 20, height: 40))
        let big = TouchDecoder.Candidate(id: "big", frame: LayoutRect(x: 0, y: -20, width: 60, height: 40))

        let flatWinner = TouchDecoder.bestCandidate(for: (x: 15, y: 0), among: [small, big], constants: flat)
        XCTAssertEqual(flatWinner, "small", "a true tie under flat constants resolves to list order")

        let defaultWinner = TouchDecoder.bestCandidate(for: (x: 15, y: 0), among: [small, big])
        XCTAssertEqual(defaultWinner, "big", "the same geometry under .paperDefault favors the larger key")
    }
}

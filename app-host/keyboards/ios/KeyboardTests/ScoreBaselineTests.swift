//
//  ScoreBaselineTests.swift
//  AuraKeyboardTests
//
//  The personalisation that asks the user for nothing: a bar set from what their
//  own writing scores, so a blunt writer and a gentle one are not held to the
//  same number neither of them chose.
//

import XCTest
@testable import AuraSignalKit

final class ScoreBaselineTests: XCTestCase {

    private func baseline(_ values: [Double]) -> ScoreBaseline {
        var b = ScoreBaseline()
        for v in values { b.record(v) }
        return b
    }

    /// A calm writer must be left exactly as they are. This is the founder's own
    /// case — 41 real messages, zero false alarms at the shipped threshold — and
    /// personalisation must not "help" by lowering his bar and interrupting him
    /// where he currently is not interrupted.
    func testACalmWriterKeepsTheShippedThreshold() {
        let calm = baseline((0..<100).map { Double($0 % 30) / 100 })   // all well under 0.30
        XCTAssertEqual(calm.effectiveThreshold(modelThreshold: 0.78, targetRate: 0.01), 0.78)
    }

    /// A blunt writer, whose ordinary messages already score near the bar, gets
    /// the bar raised to meet them. Without this they are interrupted for
    /// writing the way they always write.
    func testABluntWriterGetsTheBarRaised() {
        var hot = baseline((0..<95).map { _ in 0.80 })   // ordinary writing already at 0.80
        for _ in 0..<5 { hot.record(0.95) }
        let t = hot.effectiveThreshold(modelThreshold: 0.78, targetRate: 0.01)
        XCTAssertGreaterThan(t, 0.78, "someone whose normal writing scores 0.80 must not be "
                             + "interrupted by a 0.78 bar")
    }

    /// Silence until there is enough to say. At forty observations a 1% rate is
    /// a single message, so one unusual evening must not set the bar for weeks.
    func testTooLittleDataChangesNothing() {
        let few = baseline(Array(repeating: 0.9, count: ScoreBaseline.minimumObservations - 1))
        XCTAssertNil(few.rateFloor(targetRate: 0.01))
        XCTAssertEqual(few.effectiveThreshold(modelThreshold: 0.78, targetRate: 0.01), 0.78,
                       "the shipped threshold stands until the person has been observed")
    }

    /// A rarer budget is a higher bar. "Only when it's really bad" and "once a
    /// week is fine" are the same question asked with different tolerance, and
    /// they must not produce the same number.
    func testARarerBudgetAsksForAHigherBar() {
        let mixed = baseline((0..<200).map { Double($0) / 200 })
        let weekly = mixed.rateFloor(targetRate: 0.010)!
        let rarely = mixed.rateFloor(targetRate: 0.001)!
        XCTAssertGreaterThan(rarely, weekly)
    }

    /// The strict budgets converge, and that is a property of the sample rather
    /// than a bug to hide. A quantile over n observations resolves rates only
    /// down to 1/n, so at capacity "monthly" (0.3%) and "rarely" (0.1%) both
    /// land on the single highest-scoring message. Pinned so nobody reports it
    /// as broken, and so nobody quietly inflates the capacity believing that
    /// fixes it — at 1000 observations 0.1% is still one message.
    func testStrictBudgetsConvergeAtThisSampleSize() {
        let b = baseline((0..<ScoreBaseline.capacity).map { Double($0) / Double(ScoreBaseline.capacity) })
        XCTAssertEqual(b.resolvableRate, 1.0 / Double(ScoreBaseline.capacity), accuracy: 1e-9)
        XCTAssertEqual(b.rateFloor(targetRate: 0.003)!, b.rateFloor(targetRate: 0.001)!,
                       "0.3% and 0.1% cannot be told apart from 300 samples")
        XCTAssertLessThan(b.rateFloor(targetRate: 0.010)!, b.rateFloor(targetRate: 0.001)!,
                          "1% is coarse enough to differ, and does")
    }

    /// Someone's writing changes, and a bar set from how they wrote a year ago
    /// is not personalisation.
    func testOldestObservationsFallOut() {
        var b = baseline(Array(repeating: 0.05, count: ScoreBaseline.capacity))
        for _ in 0..<ScoreBaseline.capacity { b.record(0.90) }
        XCTAssertEqual(b.count, ScoreBaseline.capacity)
        XCTAssertTrue(b.scores.allSatisfy { $0 == 0.90 }, "the old era should be gone")
    }

    /// Scores are kept coarse on purpose: the quantile does not need more
    /// precision, and less precision is less to explain about what is retained.
    func testScoresAreRoundedAndClamped() {
        var b = ScoreBaseline()
        b.record(0.123456); b.record(-5); b.record(42); b.record(.nan); b.record(.infinity)
        XCTAssertEqual(b.scores, [0.12, 0.0, 1.0], "non-finite values are dropped, not stored")
    }

    /// Nothing here may retain text. The whole reason this stores scores rather
    /// than embeddings is that a score has no path back to a sentence, while
    /// published inversion work recovers ~40% of personal details from
    /// sentence-length embeddings and 92% from short ones.
    func testTheBaselineIsNumbersOnly() throws {
        var b = ScoreBaseline()
        b.record(0.42)
        let json = String(data: try JSONEncoder().encode(b), encoding: .utf8)!
        XCTAssertFalse(json.contains("text"))
        XCTAssertTrue(json.contains("0.42"))
    }
}

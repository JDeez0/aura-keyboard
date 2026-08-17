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

    /// The founder's own case, exactly. His highest-scoring real message is 0.76
    /// against a 0.78 bar, so the bar never interrupts him and must not move —
    /// raising it would buy no reduction in interruptions he was never getting
    /// and would quietly cost him catches. The first version of this failed
    /// here, lifting him to 0.90 on every budget.
    func testAWriterWhoNeverReachesTheBarIsLeftAlone() {
        var b = ScoreBaseline()
        for v in [0.05, 0.12, 0.20, 0.31, 0.44, 0.58, 0.66, 0.71, 0.76] {
            for _ in 0..<6 { b.record(v) }
        }
        XCTAssertGreaterThanOrEqual(b.count, ScoreBaseline.minimumObservations)
        XCTAssertLessThan(b.scores.max()!, 0.78)
        for rate in [0.010, 0.003, 0.001] {
            XCTAssertEqual(b.effectiveThreshold(modelThreshold: 0.78, targetRate: rate), 0.78,
                           "his writing never reaches 0.78, so nothing needs raising")
        }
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
        let mixed = baseline((0..<200).map { Double($0) / 400 })   // tops out at 0.50
        let weekly = mixed.rateFloor(targetRate: 0.010)!
        let rarely = mixed.rateFloor(targetRate: 0.001)!
        XCTAssertGreaterThan(rarely, weekly)
    }

    /// Every budget the user can pick must do something different, or the
    /// setting lies. Rates the sample can express are answered by the quantile;
    /// rates finer than it can express sit above everything observed, further
    /// the rarer they asked for.
    func testEveryBudgetProducesADifferentBar() {
        let b = baseline((0..<ScoreBaseline.capacity).map { Double($0 % 76) / 100 })
        let weekly = b.rateFloor(targetRate: 0.010)!
        let monthly = b.rateFloor(targetRate: 0.003)!
        let rarely = b.rateFloor(targetRate: 0.001)!
        XCTAssertLessThan(weekly, monthly, "\(weekly) then \(monthly)")
        XCTAssertLessThan(monthly, rarely, "\(monthly) then \(rarely)")
        XCTAssertLessThanOrEqual(rarely, 1.0, "a bar above 1.0 could never be reached")
        XCTAssertGreaterThanOrEqual(monthly, b.scores.max()!,
                                    "a budget finer than the sample must clear everything seen")
    }

    /// The quantile still answers rates the sample CAN express, rather than
    /// everything being pushed above the maximum.
    func testACoarseRateStillUsesTheQuantile() {
        let b = baseline((0..<ScoreBaseline.capacity).map { Double($0 % 76) / 100 })
        XCTAssertLessThan(b.rateFloor(targetRate: 0.10)!, b.scores.max()!)
    }

    /// The raw QUANTILE still cannot separate the strict budgets, and that
    /// limit is real: a quantile over n observations resolves rates only down
    /// to 1/n, so 0.3% and 0.1% both land on the single highest-scoring
    /// message. `rateFloor` no longer stops there — it raises above the
    /// observed maximum instead — but the underlying limit is worth pinning so
    /// nobody "fixes" it by inflating the capacity, which does not help: at
    /// 1000 observations 0.1% is still one message.
    func testTheRawQuantileCannotSeparateStrictBudgets() {
        let b = baseline((0..<ScoreBaseline.capacity).map { Double($0 % 76) / 100 })
        XCTAssertEqual(b.resolvableRate, 1.0 / Double(ScoreBaseline.capacity), accuracy: 1e-9)
        XCTAssertEqual(PersonalCalibration.thresholdForRate(0.003, in: b.scores)!,
                       PersonalCalibration.thresholdForRate(0.001, in: b.scores)!)
        XCTAssertNotEqual(b.rateFloor(targetRate: 0.003)!, b.rateFloor(targetRate: 0.001)!,
                          "the bar the user actually gets does separate them")
    }

    /// A bar nothing can clear is worse than no bar: flagging is off while the
    /// setting still says it is on. Someone whose ordinary writing has touched
    /// the top of the range leaves no headroom, and the raising arithmetic must
    /// stop rather than hand them an unreachable number.
    func testTheBarIsNeverRaisedBeyondReach() {
        let saturated = baseline(Array(repeating: 0.99, count: ScoreBaseline.capacity - 1) + [1.0])
        for rate in [0.010, 0.003, 0.001] {
            let bar = saturated.rateFloor(targetRate: rate)!
            XCTAssertLessThanOrEqual(bar, ScoreBaseline.highestUsableBar)
            XCTAssertLessThan(bar, 1.0, "nothing could ever reach a bar of 1.0")
        }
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

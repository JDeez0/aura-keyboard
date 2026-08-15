//
//  CalibrationAnchorTests.swift
//  AuraKeyboardTests
//
//  The founder's question: can the slider keep working forever without keeping
//  the messages? These pin that it can, and that nothing keeps the messages.
//

import XCTest
@testable import AuraKeyboard
@testable import AuraSignalKit

final class CalibrationAnchorTests: XCTestCase {

    private let when = Date(timeIntervalSince1970: 1_700_000_000)

    private func anchor(hostility: Double, length: Double, z: Double,
                        model: String = "nb-v0") -> CalibrationAnchor {
        CalibrationAnchor(
            evidence: Evidence(absolute: [.hostility: hostility, .messageLength: length],
                               personal: [.messageLength: z]),
            modelVersion: model, capturedAt: when)
    }

    private func fiveExamples() -> CalibrationAnchors {
        var set = CalibrationAnchors()
        for (h, l, z) in [(0.94, 1400.0, 6.1), (0.97, 900.0, 4.2), (0.99, 2100.0, 9.0),
                          (0.95, 1100.0, 5.0), (0.96, 1600.0, 7.1)] {
            set.add(anchor(hostility: h, length: l, z: z))
        }
        return set
    }

    // MARK: The guarantee

    /// Structural, not a promise in a comment: encode a set and assert none of
    /// the pasted text could possibly be in there. The type has no field that
    /// can hold a message.
    func testNoMessageTextIsStored() throws {
        var set = CalibrationAnchors()
        set.add(anchor(hostility: 0.94, length: 1400, z: 6.1))
        let json = String(data: try JSONEncoder().encode(set), encoding: .utf8)!
        for word in ["you", "hate", "never", "worthless", "sorry", " "] {
            XCTAssertFalse(json.contains(word), "encoded anchors contain prose: \(json)")
        }
        XCTAssertTrue(json.contains("0.94"))
        XCTAssertTrue(json.contains("1400"))
    }

    // MARK: The slider keeps working

    /// The question that started this. Change the budget years later; the
    /// threshold follows, from numbers alone.
    func testAThresholdCanBeReDerivedAfterTheBudgetChanges() {
        let set = fiveExamples()
        let ordinary = (0..<400).map { Double($0 % 97) / 97.0 * 0.55 }
        let monthly = set.threshold(for: .hostility, ordinary: ordinary, budget: .monthly)!
        let rarely = set.threshold(for: .hostility, ordinary: ordinary, budget: .rarely)!
        XCTAssertGreaterThanOrEqual(rarely.threshold, monthly.threshold)
        XCTAssertEqual(monthly.caught, 5, "every message they called out is still caught")
        XCTAssertEqual(monthly.falseAlarms, 0)
    }

    /// A signal ADDED to the rule later can be calibrated from examples already
    /// given — the reason the whole Evidence is stored, not one score.
    func testASignalAddedLaterUsesTheExamplesAlreadyGiven() {
        let set = fiveExamples()
        XCTAssertNotNil(set.threshold(for: .messageLength, scale: .personal, budget: .monthly),
                        "length was measured at paste time even though the rule was about hostility")
        XCTAssertEqual(set.values(of: .messageLength, .personal).count, 5)
    }

    // MARK: What makes a slider safe to touch

    func testItReportsWhatMovingASliderWouldCost() {
        let set = fiveExamples()
        let strict = FlagRule.when(Condition(.hostility, .absolute, .atLeast, 0.98))
        let loose = FlagRule.when(Condition(.hostility, .absolute, .atLeast, 0.90))
        XCTAssertEqual(set.catches(loose), 5)
        XCTAssertEqual(set.catches(strict), 1, "raising it this far abandons four of their five")
        XCTAssertEqual(set.missed(by: strict).count, 4)
    }

    func testAConjunctionIsCheckedAgainstEveryStoredDimension() {
        let set = fiveExamples()
        let both = FlagRule.all([
            .when(Condition(.hostility, .absolute, .atLeast, 0.95)),
            .when(Condition(.messageLength, .personal, .atLeast, 5.0)),
        ])
        // 0.94/6.1 fails hostility; 0.97/4.2 fails length; three satisfy both.
        XCTAssertEqual(set.catches(both), 3)
    }

    // MARK: What numbers cannot fix

    /// A hostility score from an older model is not comparable to a newer one,
    /// and silently reusing it would move everyone's threshold without telling
    /// them.
    func testModelDerivedAnchorsExpireWhenTheModelChanges() {
        let set = fiveExamples()
        XCTAssertTrue(set.stale(against: "nb-v1").count == 5)
        XCTAssertTrue(set.stale(against: "nb-v0").isEmpty)
    }

    /// An anchor holding only length and time never expires — nothing about how
    /// those are measured has changed.
    func testAnchorsWithoutAModelSignalNeverExpire() {
        let lengthOnly = CalibrationAnchor(
            evidence: Evidence(absolute: [.messageLength: 1400, .hourOfDay: 23]),
            modelVersion: "nb-v0", capturedAt: when)
        XCTAssertFalse(lengthOnly.isStale(against: "nb-v9"))
    }

    /// Raw lengths are kept beside derived ones precisely so "long for me" can
    /// be recomputed as someone's writing changes — without the text.
    func testStoredLengthsFollowTheUserAsTheirWritingChanges() {
        var terse = PersonalBaseline()
        for n in [12, 18, 25, 31, 9, 44, 22, 16, 38, 27, 14, 52, 20, 33, 11,
                  29, 41, 17, 24, 36, 13, 48, 21, 30, 15, 26, 39, 19, 23, 35,
                  28, 42, 16, 31, 20] { terse.record(length: n) }
        var verbose = PersonalBaseline()
        for n in [380, 420, 510, 340, 620, 450, 390, 570, 480, 410, 350, 640,
                  430, 500, 370, 460, 540, 400, 470, 520, 360, 590, 440, 490,
                  330, 550, 410, 470, 380, 530, 420, 460, 400, 510, 450] { verbose.record(length: n) }

        let set = fiveExamples()
        let asTerse = set.reindexed(against: terse).values(of: .messageLength, .personal)
        let asVerbose = set.reindexed(against: verbose).values(of: .messageLength, .personal)
        XCTAssertGreaterThan(asTerse.min()!, asVerbose.max()!,
                             "the same messages are far less unusual for someone who writes long")
    }

    // MARK: Housekeeping

    func testTheSetIsBounded() {
        var set = CalibrationAnchors()
        for i in 0..<(CalibrationAnchors.capacity + 9) {
            set.add(anchor(hostility: 0.9, length: Double(500 + i), z: 4))
        }
        XCTAssertEqual(set.count, CalibrationAnchors.capacity)
    }

    func testAnchorsRoundTripThroughJSON() throws {
        let set = fiveExamples()
        let decoded = try JSONDecoder().decode(
            CalibrationAnchors.self, from: try JSONEncoder().encode(set))
        XCTAssertEqual(decoded, set)
    }

    /// An anchor written by a newer build loads in an older one, minus the
    /// signals it has never heard of.
    func testAnUnknownSignalIsIgnoredRatherThanFatal() throws {
        let json = Data(#"{"absolute":{"hostility":0.9,"telepathy":1.0},"personal":{}}"#.utf8)
        let evidence = try JSONDecoder().decode(Evidence.self, from: json)
        XCTAssertEqual(evidence.absolute[.hostility], 0.9)
        XCTAssertEqual(evidence.absolute.count, 1)
    }
}

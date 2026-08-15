import XCTest
@testable import AuraSignalKit

final class ComposeMetricsTests: XCTestCase {

    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)
    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    func testItCountsDeletionsWithoutCancellingThemOut() {
        var m = ComposeMetrics()
        for i in 0..<20 { m.recordInsertion(at: at(Double(i) * 0.2)) }
        for i in 0..<5 { m.recordDeletion(at: at(4 + Double(i) * 0.2)) }
        XCTAssertEqual(m.insertions, 20)
        XCTAssertEqual(m.deletions, 5, "deleting is the signal; it must not net to zero")
        XCTAssertEqual(m.correctionRate()!, 25, accuracy: 0.001)
    }

    /// Duration runs to the last keystroke, not to now — otherwise a message
    /// left open on a locked phone grows a duration of hours and trips a rule
    /// about labouring over something.
    func testDurationStopsAtTheLastKeystroke() {
        var m = ComposeMetrics()
        m.recordInsertion(at: at(0))
        m.recordInsertion(at: at(30))
        XCTAssertEqual(m.composeDuration(now: at(9999))!, 30, accuracy: 0.001)
    }

    func testCorrectionRateIsNilUntilThereIsEnoughToMeasure() {
        var m = ComposeMetrics()
        m.recordInsertion(at: at(0))
        m.recordInsertion(at: at(0.1))
        XCTAssertNil(m.correctionRate(), "two characters is not evidence of anything")

        for i in 2..<20 { m.recordInsertion(at: at(Double(i) * 0.1)) }
        m.recordDeletion(at: at(2))
        XCTAssertNotNil(m.correctionRate())
    }

    /// `ComposeMetrics` measures elapsed time and counts it is allowed to
    /// measure. It must never divide one by the other: characters per second is
    /// keystroke timing, which is biometric data (R30), and the version of this
    /// file that shipped on 2026-08-15 had exactly that. The rule language is
    /// the enforcement point, so that is what this pins.
    func testNoSignalIsATypingRate() {
        let names = SignalKind.allCases.map(\.rawValue)
        for banned in ["typingSpeed", "wpm", "cadence", "keystrokeInterval", "interKey"] {
            XCTAssertFalse(
                names.contains { $0.localizedCaseInsensitiveContains(banned) },
                "\(banned) is keystroke timing — see ComposeMetrics.swift and R30"
            )
        }
    }

    func testResetStartsAFreshMessage() {
        var m = ComposeMetrics()
        m.recordInsertion(count: 30, at: at(0))
        m.recordDeletion(at: at(1))
        m.reset()
        XCTAssertEqual(m.insertions, 0)
        XCTAssertEqual(m.deletions, 0)
        XCTAssertNil(m.composeDuration(now: at(5)))
    }

    func testAMessageThatStartsWithADeleteStillHasAStart() {
        var m = ComposeMetrics()
        m.recordDeletion(at: at(3))
        XCTAssertEqual(m.startedAt, at(3))
    }

    func testNothingTypedMeansNoOpinion() {
        let m = ComposeMetrics()
        XCTAssertNil(m.composeDuration(now: at(10)))
        XCTAssertNil(m.correctionRate())
    }
}

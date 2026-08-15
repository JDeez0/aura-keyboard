//
//  PersonalBaselineTests.swift
//  AuraKeyboardTests
//
//  The founder's own stated failure mode is length: "i send extremely lengthy
//  messages that i sometimes regret". These pin that "lengthy" is measured
//  against HIM, not against a constant — and, just as importantly, that the
//  detector stays silent rather than guessing.
//

import XCTest
@testable import AuraKeyboard
@testable import AuraSignalKit

final class PersonalBaselineTests: XCTestCase {

    /// A terse texter: mostly one-liners, with the occasional paragraph.
    private func terseTexter() -> PersonalBaseline {
        var b = PersonalBaseline()
        for n in [12, 18, 25, 31, 9, 44, 22, 16, 38, 27, 14, 52, 20, 33, 11,
                  29, 41, 17, 24, 36, 13, 48, 21, 30, 15, 26, 39, 19, 23, 35,
                  28, 42, 16, 31, 20] { b.record(length: n) }
        return b
    }

    /// Someone who writes essays as a matter of course.
    private func essayist() -> PersonalBaseline {
        var b = PersonalBaseline()
        for n in [380, 420, 510, 340, 620, 450, 390, 570, 480, 410, 350, 640,
                  430, 500, 370, 460, 540, 400, 470, 520, 360, 590, 440, 490,
                  330, 550, 410, 470, 380, 530, 420, 460, 400, 510, 450] { b.record(length: n) }
        return b
    }

    // MARK: The whole point

    /// The SAME message is unremarkable from one person and the event of the
    /// week from another. No global threshold can express this, which is why
    /// the old design could not serve the founder's actual problem.
    func testTheSameLengthIsUnusualForOnePersonAndNormalForAnother() {
        // 600 characters sits inside the essayist's ordinary range (they write
        // 330-640) and is twenty times the terse texter's median.
        let same = 600
        XCTAssertTrue(terseTexter().isUnusuallyLong(same),
                      "600 characters from someone who writes 25 is the thing they regret")
        XCTAssertFalse(essayist().isUnusuallyLong(same),
                       "600 characters from someone who writes 450 is a tuesday")

        // And the essayist is not un-flaggable — they have a bar too, it is
        // just their own. 900 is beyond anything they have ever sent.
        XCTAssertTrue(essayist().isUnusuallyLong(900))
    }

    func testOrdinaryMessagesAreNeverFlagged() {
        let terse = terseTexter()
        for length in [8, 15, 22, 30, 45, 60] {
            XCTAssertFalse(terse.isUnusuallyLong(length), "\(length) is ordinary for this person")
        }
        let essay = essayist()
        for length in [340, 420, 500, 610] {
            XCTAssertFalse(essay.isUnusuallyLong(length), "\(length) is ordinary for this person")
        }
    }

    // MARK: Silence over guessing

    func testAColdBaselineHasNoOpinion() {
        var b = PersonalBaseline()
        for n in [10, 20, 30] { b.record(length: n) }
        XCTAssertFalse(b.isReady)
        XCTAssertNil(b.unusualness(of: 5000))
        XCTAssertFalse(b.isUnusuallyLong(5000),
                       "a baseline of three messages must not interrupt anyone")
    }

    func testItBecomesReadyOnlyAtTheCalibrationFloor() {
        var b = PersonalBaseline()
        for i in 1...PersonalBaseline.minimumObservations {
            XCTAssertEqual(b.isReady, i > PersonalBaseline.minimumObservations)
            b.record(length: 20 + i)
        }
        XCTAssertTrue(b.isReady)
    }

    // MARK: The properties that made robust statistics necessary

    /// The reason mean and standard deviation were rejected: the long messages
    /// being detected are what inflate them, so each one raises the bar behind
    /// itself. The median does not move when the tail does.
    func testTheTailDoesNotDragTheThresholdUpBehindIt() {
        var b = terseTexter()
        let before = b.median!
        for _ in 0..<8 { b.record(length: 4000) }
        XCTAssertEqual(b.median!, before, accuracy: 6,
                       "eight enormous messages must not move the sense of normal")
        XCTAssertTrue(b.isUnusuallyLong(1200),
                      "and a long message must still register after them")
    }

    /// Zero MAD is reachable in real use — a terse texter whose window is more
    /// than half identical. The classical formula divides by zero and every
    /// message becomes infinitely unusual.
    func testAZeroSpreadWindowDoesNotDivideByZero() {
        var b = PersonalBaseline()
        for _ in 0..<40 { b.record(length: 3) }
        XCTAssertEqual(b.medianAbsoluteDeviation, 0)
        XCTAssertNil(b.unusualness(of: 900),
                     "no dispersion means no opinion, not an infinite one")
        XCTAssertFalse(b.isUnusuallyLong(900))

        // With a little genuine variation the fallback scale takes over.
        var mixed = PersonalBaseline()
        for _ in 0..<30 { mixed.record(length: 3) }
        for n in [4, 5, 3, 6, 3, 4, 5, 3, 4, 5] { mixed.record(length: n) }
        XCTAssertEqual(mixed.medianAbsoluteDeviation, 0)
        XCTAssertNotNil(mixed.unusualness(of: 900))
        XCTAssertTrue(mixed.isUnusuallyLong(900))
    }

    /// Short messages are not what anyone regrets, so the test is one-sided.
    func testAnUnusuallySHORTMessageIsNotFlagged() {
        let essay = essayist()
        XCTAssertNotNil(essay.unusualness(of: 2))
        XCTAssertLessThan(essay.unusualness(of: 2)!, 0)
        XCTAssertFalse(essay.isUnusuallyLong(2))
    }

    // MARK: Housekeeping

    func testTheWindowIsBounded() {
        var b = PersonalBaseline()
        for i in 0..<(PersonalBaseline.capacity + 120) { b.record(length: 10 + i % 40) }
        XCTAssertEqual(b.count, PersonalBaseline.capacity)
    }

    func testZeroAndNegativeLengthsAreIgnored() {
        var b = PersonalBaseline()
        b.record(length: 0)
        b.record(length: -5)
        XCTAssertEqual(b.count, 0)
    }

    /// So the user can be shown their own setting in characters rather than in
    /// standard deviations, which nobody thinks in.
    func testItCanReportTheThresholdInCharacters() {
        let terse = terseTexter()
        let cutoff = terse.lengthThreshold()!
        XCTAssertGreaterThan(cutoff, Int(terse.median!))
        XCTAssertTrue(terse.isUnusuallyLong(cutoff + 2))
        XCTAssertFalse(terse.isUnusuallyLong(cutoff - 20))
    }
}

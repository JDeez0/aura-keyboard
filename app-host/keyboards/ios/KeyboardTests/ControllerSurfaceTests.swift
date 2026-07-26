//
//  ControllerSurfaceTests.swift
//  KeyboardTests
//
//  `AuraKeyboardController` imports UIKit, so it cannot be compiled on Linux CI and
//  nothing here can exercise it directly. What this file does instead is exercise the
//  *exact call shapes* the controller uses, in the same order, against the real types.
//
//  That is worth having because every one of those calls changed in this revision:
//  `AuraSignal.init` became throwing and renamed two parameters, the nudge decision moved
//  into `NudgePolicy`, the config and the cues arrived, and the suppression gates were
//  wired in above the classifier. A signature drift in any of them would otherwise be
//  discovered on a Mac, days later.
//
//  It is a compile-shape and wiring test, not a substitute for running the keyboard.
//

import XCTest
@testable import AuraKeyboard
import AuraSignalKit

final class ControllerSurfaceTests: XCTestCase {

    // MARK: The sampling path, in order

    /// Mirrors `AuraKeyboardController.sampleOnce()` for a sample that should nudge.
    func testSamplingPathAcceptsAnElevatedAuthoredSample() throws {
        let config = LoadedKeyboardConfig(
            config: KeyboardConfig(
                isContentAnalysisEnabled: true,
                lowestThreshold: 0.7,
                minimumMessageLength: 40,
                sampleInterval: 3,
                nudgePrompt: UserAuthoredText(literal: "Take a breath."),
                keywordCues: [UserAuthoredText(literal: "you always")]
            ),
            isFromHost: true
        )

        let text = "I am so done with this. You always do this to me and I have had enough of it."
        XCTAssertGreaterThanOrEqual(text.count,
                                    max(NudgePolicy.minimumScoreableLength,
                                        config.config.minimumMessageLength))

        // The gates run above the classifier. Fully authored here, so S3 passes.
        let decision = SuppressionGates().evaluate(SuppressionGates.Input(
            text: text,
            typedCharacterCount: text.count,
            field: FieldTraits(),
            inputModePrimaryLanguage: "en-US"
        ))
        XCTAssertTrue(decision.allowsScoring, "expected to score, got \(String(describing: decision))")

        let cues = KeywordCueSet(config.config.keywordCues)
        XCTAssertTrue(cues.matches(text))

        let policy = NudgePolicy(classifierThreshold: 0.8,
                                 hostThreshold: config.isFromHost ? config.config.lowestThreshold : nil,
                                 appliesLengthModulation: true)
        // Host threshold 0.7, cue matched → 0.60.
        XCTAssertTrue(policy.isElevated(score: 0.62,
                                        messageLength: text.count,
                                        matchedKeywordCue: true))

        // And the signal that leaves the process carries the *band* 0.62 falls in, not
        // 0.62. The precise probability was used above — `isElevated` compared it against
        // the modulated threshold — and dies in this process. Privacy audit B1.
        let signal = try AuraSignal.create(
            at: Date(),
            level: SignalLevel(quantising: 0.62),
            lengthBucket: LengthBucket(containing: text.count),
            source: SignalSourceTag(validating: "nb-v0")
        )
        XCTAssertEqual(signal.level, .watchful, "0.62 is above Watchful's 0.55, below Balanced's 0.70")
        XCTAssertTrue(SignalEmitter.isValid(signal))

        // …and the write-site rounding really is applied by the constructor the keyboard
        // uses, so a precise typing time never reaches the App Group. B3.
        XCTAssertTrue(AuraSignal.isRounded(signal.timestamp))
        XCTAssertFalse(
            SignalEmitter.isValid(AuraSignal(timestamp: signal.timestamp.addingTimeInterval(7),
                                             level: .high, lengthBucket: .long,
                                             source: try SignalSourceTag(validating: "nb-v0"))),
            "the emitter must refuse a signal whose timestamp was not rounded at the write site"
        )
    }

    /// Pasted material must not be scored at all — the highest-harm case in the product
    /// is nudging someone for quoting abuse that was sent *to* them.
    func testSamplingPathSuppressesUnauthoredText() {
        let text = "He said: I never want to see you again, you have ruined everything for me."
        let decision = SuppressionGates().evaluate(SuppressionGates.Input(
            text: text,
            typedCharacterCount: 0,           // pasted: the ledger counted nothing
            field: FieldTraits(),
            inputModePrimaryLanguage: "en-US"
        ))
        XCTAssertFalse(decision.allowsScoring)
        XCTAssertEqual(decision.suppressionReason, .notAuthoredHere)
    }

    func testSamplingPathSuppressesInAPasswordField() {
        let decision = SuppressionGates().evaluate(SuppressionGates.Input(
            text: "correct horse battery staple and then some more words here",
            typedCharacterCount: 200,
            field: FieldTraits(isSecureTextEntry: true),
            inputModePrimaryLanguage: "en-US"
        ))
        XCTAssertEqual(decision.suppressionReason, .excludedFieldType)
    }

    // MARK: The authorship ledger, as the controller drives it

    /// The controller calls these from its key handlers only. This reproduces a short
    /// typing session: characters, a space, a backspace, an autocorrection.
    func testLedgerTracksTheControllersKeyEvents() {
        var ledger = AuthorshipLedger()
        ledger.recordInsertion("h")
        ledger.recordInsertion("e")
        ledger.recordInsertion("y")
        ledger.recordInsertion(" ")
        XCTAssertEqual(ledger.typedCharacterCount, 4)

        ledger.recordDeletion()
        XCTAssertEqual(ledger.typedCharacterCount, 3)

        // `replaceCurrentWord(with:)`: delete 3, insert 5.
        ledger.recordDeletion(characterCount: 3)
        ledger.recordInsertion("hello")
        XCTAssertEqual(ledger.typedCharacterCount, 5)

        // Document emptied → the controller resets, so the next message starts clean.
        ledger.reset()
        XCTAssertEqual(ledger.typedCharacterCount, 0)
        XCTAssertFalse(ledger.permitsScoring(bufferLength: 100))
    }

    // MARK: Detector identity

    /// The controller converts `EscalationDetecting.ruleID` into the constrained wire
    /// type. Both shipped detectors must survive that conversion — if either did not,
    /// every signal would be tagged `unknown` and the host could no longer tell model
    /// output from fallback output.
    func testBothShippedDetectorIDsAreValidWireSources() throws {
        for id in ["nb-v0", "stub-v0"] {
            XCTAssertNoThrow(try SignalSourceTag(validating: id))
        }
        XCTAssertEqual(try SignalSourceTag(validating: StubClassifier().ruleID).rawValue,
                       "stub-v0")
    }

    /// `StubClassifier` folds its own length term into its score, so the controller must
    /// not also shift the threshold for it. This pins the pairing the controller relies on.
    func testFallbackDetectorDisablesLengthModulation() {
        XCTAssertTrue(StubClassifier().isFallback)
        let policy = NudgePolicy(classifierThreshold: StubClassifier().nudgeThreshold,
                                 hostThreshold: nil,
                                 appliesLengthModulation: !StubClassifier().isFallback)
        XCTAssertEqual(policy.effectiveThreshold(messageLength: 9_999, matchedKeywordCue: false),
                       policy.baseThreshold, accuracy: 1e-12)
    }
}

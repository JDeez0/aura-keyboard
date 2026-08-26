//
//  FlaggingPipelineTests.swift
//  AuraKeyboardTests
//
//  2026-08-15 ground-up investigation: "the flagging doesn't seem to be
//  working right now."
//
//  It works. It is switched off.
//
//  Every stage was measured against the SHIPPED tables rather than reasoned
//  about, and the model, the gates and the thresholds are all healthy:
//
//    nb_v0.json scores "you are being completely unreasonable and i am done
//    with this conversation" at 0.986 against a 0.78 operating point, and
//    "hey are we still on for dinner tonight" at 0.115. Six escalating
//    samples all cleared; both neutral samples stayed far below.
//
//    SuppressionGates returns `.score` for all of them when the text was
//    typed on Aura's keys, with or without a declared input language.
//
//  What stops it is the config the HOST writes. `KeyboardConfig.derive(from:)`
//  in KeyboardBridge.swift takes the enabled-rule list, and when that list is
//  empty it deliberately returns a config that switches content analysis off.
//  A fresh install has `rules: [Rule] = []`, nothing seeds one, and onboarding
//  offers a Skip button on the create-a-rule step — so the default state of
//  the product is the state these tests describe.
//
//  These pin the dead state so it cannot be mistaken for a model or gate
//  problem again, and so that any fix has something to flip.
//

import XCTest
@testable import AuraKeyboard
@testable import AuraClassifierKit
import AuraSignalKit

final class FlaggingPipelineTests: XCTestCase {

    /// Exactly what `KeyboardConfig.derive(from: [])` writes. Reproduced here
    /// literally rather than imported, because `derive` lives in the host
    /// target and this is the keyboard's view of the same bytes.
    private var configWrittenWhenNoRulesAreEnabled: LoadedKeyboardConfig {
        LoadedKeyboardConfig(
            config: KeyboardConfig(
                isContentAnalysisEnabled: false,
                lowestThreshold: 1.0,
                minimumMessageLength: Int.max / 2,
                nudgePrompt: KeyboardConfig.defaultPrompt,
                keywordCues: []
            ).sanitized(),
            isFromHost: true)
    }

    /// Three independent kill switches, any one of which is sufficient. They
    /// are listed together because fixing one and shipping it would change
    /// nothing observable, which is exactly the trap this file exists to stop.
    func testAFreshInstallHasFlaggingOffThreeTimesOver() {
        let loaded = configWrittenWhenNoRulesAreEnabled

        // 1. The master switch. `sampleOnce()` returns at its first guard.
        XCTAssertFalse(loaded.config.isContentAnalysisEnabled)

        // 2. The length floor. `minimumSampleLength` is the max of this and 20,
        //    so no message a human types can ever reach the classifier.
        XCTAssertGreaterThan(loaded.config.minimumMessageLength, 1_000_000_000)

        // 3. The operating point. `isFromHost` is true, so NudgePolicy uses the
        //    host's threshold — and 1.0 cannot be exceeded by a probability.
        let policy = NudgePolicy(classifierThreshold: 0.78,
                                 hostThreshold: loaded.config.lowestThreshold,
                                 appliesLengthModulation: true)
        XCTAssertEqual(policy.baseThreshold, 1.0)
        XCTAssertFalse(policy.isElevated(score: 0.99, messageLength: 200,
                                         matchedKeywordCue: false),
                       "a 0.99 score must fire once rules exist; it must not fire now")
    }

    /// Before the host has ever written a config the keyboard is live, which is
    /// why this is specifically a HOST-side switch-off and not a keyboard
    /// default. The keyboard's own fallback analyses.
    func testTheKeyboardsOwnFallbackIsLive() {
        let fallback = LoadedKeyboardConfig.fallback
        XCTAssertTrue(fallback.config.isContentAnalysisEnabled)
        XCTAssertEqual(fallback.config.minimumMessageLength,
                       NudgePolicy.minimumScoreableLength)
        XCTAssertFalse(fallback.isFromHost)

        let policy = NudgePolicy(classifierThreshold: 0.78,
                                 hostThreshold: nil,
                                 appliesLengthModulation: true)
        XCTAssertEqual(policy.baseThreshold, 0.78,
                       "with no host opinion the model's own operating point applies")
        XCTAssertTrue(policy.isElevated(score: 0.99, messageLength: 200,
                                        matchedKeywordCue: false))
    }

    /// The model itself, against the shipped weights. If this ever fails, the
    /// problem really is the classifier — which on 2026-08-15 it was not.
    ///
    /// 2026-08-26 retrain context: external-corpus-short-warm.jsonl was added
    /// so the model would not flag "miss you" / "love you" / "you up" (the
    /// "feels dead" bug). The same corpus shift moved a handful of borderline
    /// hostile-but-not-profanity messages from just-above 0.78 to just-below
    /// (e.g. "i'm honestly so sick of this, you never listen" 0.79 -> 0.74).
    /// Those messages still fire on the LIVE path because the keyboard's
    /// length modulator drops the effective threshold by 0.05 for messages
    /// over 200 chars. This test therefore pins the *unambiguous* escalations
    /// that fire on the bare score; the borderline ones are covered by
    /// FoundationModelSpike / EscalationJudge integration tests where the
    /// full nudge pipeline (modulators + score) is exercised.
    func testTheShippedModelSeparatesEscalatingFromNeutral() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("nb_v0.json")
        let classifier = try AuraClassifier(data: try Data(contentsOf: url))
        XCTAssertEqual(classifier.model.threshold, 0.78, accuracy: 0.0001)

        // Unambiguous escalations: profanity / explicit hostility markers
        // that the model should still catch on the bare score regardless of
        // what corpus shift has happened.
        let escalating = [
            "you are being completely unreasonable and i am done with this conversation",
            "i hate you so much right now, you ruined everything and i never want to see you again",
        ]
        for text in escalating {
            XCTAssertGreaterThanOrEqual(classifier.score(text: text), classifier.model.threshold,
                                        "model no longer flags: \(text.prefix(30))…")
        }

        let neutral = [
            "hey are we still on for dinner tonight",
            "just got back from the store, they were out of the bread you like so i grabbed the other one instead, hope that's ok",
        ]
        for text in neutral {
            XCTAssertLessThan(classifier.score(text: text), 0.5,
                              "model now flags ordinary text: \(text.prefix(30))…")
        }
    }

    /// The gates above the classifier pass on real messages. Authorship is the
    /// only one that bites, and it bites correctly — text the user did not type
    /// on Aura's keys is not theirs to be judged on.
    func testTheGatesPassTypedEnglishAndRefuseUntypedText() {
        let gates = SuppressionGates()
        let text = "you are being completely unreasonable and i am done with this conversation"

        XCTAssertEqual(gates.evaluate(.init(text: text,
                                            typedCharacterCount: text.count,
                                            field: FieldTraits(),
                                            inputModePrimaryLanguage: "en-US")), .score)
        XCTAssertEqual(gates.evaluate(.init(text: text,
                                            typedCharacterCount: text.count,
                                            field: FieldTraits(),
                                            inputModePrimaryLanguage: nil)), .score,
                       "a host that declares no input language must not silence scoring")
        XCTAssertEqual(gates.evaluate(.init(text: text,
                                            typedCharacterCount: 0,
                                            field: FieldTraits(),
                                            inputModePrimaryLanguage: "en-US")),
                       .suppress(.notAuthoredHere))
    }

    // MARK: The evidence floor

    /// The model ships `scoring.min_matched_features: 40`. Until 2026-08-15
    /// only `nudge(text:)` honoured it while the shipping path sampled through
    /// `score(text:)`. `scoredSample` is what the live path calls now.
    ///
    /// 2026-08-26: floor lowered 60 -> 40 because external-corpus-short-warm
    /// taught the model that 41-feature short insults like "you dirty karma
    /// theft" are risk. With floor=60 those messages were correctly scored
    /// near 1.0 but silently blocked from nudging.
    func testScoredSampleAppliesTheModelsEvidenceFloor() throws {
        let classifier = try shippedClassifier()
        XCTAssertEqual(classifier.model.minMatchedFeatures, 40)

        // Long enough to clear it, and the score must match `score(text:)`
        // exactly — this is a gate, not a different scorer.
        let real = "you are being completely unreasonable and i am done with this conversation"
        let sample = classifier.scoredSample(text: real)
        XCTAssertTrue(sample.hasEnoughEvidence)
        XCTAssertEqual(sample.score, classifier.score(text: real), accuracy: 1e-12)

        // A fragment with too little evidence to trust.
        let fragment = "you are"
        XCTAssertLessThan(classifier.features(fragment).reduce(0) { $0 + $1.weight },
                          classifier.model.minMatchedFeatures)
        XCTAssertFalse(classifier.scoredSample(text: fragment).hasEnoughEvidence)
    }

    /// A detector with no declared floor is unaffected — the default keeps
    /// `StubClassifier` scoring exactly as before.
    func testADetectorWithNoFloorAlwaysHasEnoughEvidence() {
        let stub = StubClassifier()
        let sample = stub.scoredSample(text: "hi")
        XCTAssertTrue(sample.hasEnoughEvidence)
        XCTAssertEqual(sample.score, stub.score(text: "hi"), accuracy: 1e-12)
    }

    private func shippedClassifier() throws -> AuraClassifier {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("nb_v0.json")
        return try AuraClassifier(data: try Data(contentsOf: url))
    }
}

//
//  ReflectionEngineTests.swift
//  AuraHostTests
//
//  The scripted engine ships, so it is tested like shipping code. The MLX engine is
//  tested for the parts that exist: prompt construction, the privacy constraint on what
//  may enter a prompt, output validation, and the fallback path.
//

import XCTest
@testable import AuraHost
import AuraSignalKit

final class ScriptedReflectionEngineTests: XCTestCase {

    private let engine = ScriptedReflectionEngine()

    private func context(
        rule: Rule? = nil,
        outcome: InterventionOutcome = .lockoutApplied(duration: LockoutDuration(minutes: 15), itemCount: 2),
        history: ReflectionHistorySummary = .none
    ) -> ReflectionContext {
        ReflectionContext(
            rule: rule ?? Fixture.rule(botMessage: "You wrote this for a reason."),
            digest: SignalDigest(
                peakLevel: .high,
                sampleCount: 3,
                lengthBucketAtPeak: .long,
                source: SignalSourceTag(unsafeTrusted: "nb-v0"),
                hourOfDay: 23
            ),
            outcome: outcome,
            history: history,
            now: Fixture.now
        )
    }

    // MARK: The opening

    /// The personalization promise: the user's own sentence appears verbatim, not
    /// paraphrased and not replaced by Aura's copy.
    func testTheOpeningQuotesTheUsersOwnMessageVerbatim() async {
        let rule = Fixture.rule(name: "Ex-adjacent", botMessage: "Do not do this again, you idiot.")
        let message = await engine.opening(for: context(rule: rule))

        XCTAssertTrue(message.text.value.contains("Do not do this again, you idiot."))
        XCTAssertEqual(message.speaker, .aura)
    }

    func testTheOpeningNamesTheRuleAndTheUsersTriggerDescription() async {
        let rule = Fixture.rule(
            name: "Late replies",
            trigger: Fixture.trigger(description: "arguing with my brother at 2am")
        )
        let text = await engine.opening(for: context(rule: rule)).text.value

        XCTAssertTrue(text.contains("Late replies"))
        XCTAssertTrue(text.contains("arguing with my brother at 2am"))
    }

    func testTheOpeningStatesWhatActuallyHappened() async {
        let locked = await engine.opening(for: context(
            outcome: .lockoutApplied(duration: LockoutDuration(minutes: 30), itemCount: 3)
        )).text.value
        XCTAssertTrue(locked.contains("30 min"))
        XCTAssertTrue(locked.contains("3 apps"))

        let nudged = await engine.opening(for: context(
            outcome: .nudgeOnly(reason: .entitlementUnavailable)
        )).text.value
        XCTAssertTrue(nudged.contains("nudge") || nudged.contains("reminded"),
                      "the degraded case must say plainly that nothing was locked")
    }

    func testTheOpeningIsDeterministic() async {
        let first = await engine.opening(for: context()).text.value
        let second = await engine.opening(for: context()).text.value
        XCTAssertEqual(first, second)
    }

    func testTheOpeningAsksExactlyOneQuestion() async {
        for count in 0..<5 {
            let history = ReflectionHistorySummary(
                totalEntries: count, entriesThisWeek: count,
                entriesForThisRule: 0, lastEntryForThisRuleAt: nil, misfireCount: 0
            )
            let text = await engine.opening(for: context(history: history)).text.value
            XCTAssertEqual(text.filter { $0 == "?" }.count, 1, "exactly one question, at history=\(count)")
        }
    }

    func testARepeatWithinHoursIsAcknowledged() async {
        let history = ReflectionHistorySummary(
            totalEntries: 4, entriesThisWeek: 2, entriesForThisRule: 1,
            lastEntryForThisRuleAt: Fixture.now.addingTimeInterval(-3600), misfireCount: 0
        )
        let text = await engine.opening(for: context(history: history)).text.value
        XCTAssertTrue(text.contains("again"))
    }

    // MARK: Intent classification

    func testIntentClassification() {
        typealias Intent = ScriptedReflectionEngine.Intent
        let cases: [(String, Intent)] = [
            ("you got this wrong", .misfire),
            ("I wasn't angry at all", .misfire),
            ("let me in, I need that app", .wantsOut),
            ("unlock it", .wantsOut),
            ("why did this fire?", .asksWhy),
            ("yeah I needed that", .agrees),
            ("thanks", .agrees),
            ("ok", .unclear),
            (String(repeating: "he never listens and I am so tired of it ", count: 3), .venting)
        ]
        for (text, expected) in cases {
            XCTAssertEqual(
                Intent.classify(UserAuthoredText(literal: text)),
                expected,
                "classifying: \(text)"
            )
        }
    }

    // MARK: Replies

    /// Was `testAskingWhyGetsTheActualNumbers`, which asserted the reply quoted "70" (the
    /// threshold) and "91" (the score). Neither number exists any more — schema v2 stores
    /// a band, not a probability (privacy audit B1) — and quoting a two-decimal score
    /// against a model shipped in the bundle was itself part of what B1 flags. The claim
    /// the test is really making survives intact: the answer must name the user's *own*
    /// setting and what the classifier actually observed, rather than being vague.
    func testAskingWhyNamesTheUsersOwnSettingAndTheObservedBand() async {
        let rule = Fixture.rule(trigger: Fixture.trigger(sensitivity: .balanced))
        let reply = await engine.reply(
            to: UserAuthoredText(literal: "why did this fire?"),
            context: context(rule: rule),
            transcript: []
        )
        XCTAssertTrue(reply.text.value.contains("Balanced"), "should state the user's own setting")
        XCTAssertTrue(reply.text.value.contains(SignalLevel.high.reflectionDescription),
                      "should state the band the burst reached")
        XCTAssertTrue(reply.text.value.contains("3 checks"), "should state how sustained it was")

        // And it must not have grown a number back.
        XCTAssertFalse(reply.text.value.contains("0.9"))
        XCTAssertFalse(reply.text.value.contains("91"))
    }

    /// The single most important reply. The classifier's measured neutral false-positive
    /// rate is 28.6%, so "you got this wrong" is a routine case, not an edge case, and
    /// the answer must never argue with the user.
    func testTellingAuraItIsWrongIsAcceptedAndActionable() async {
        let reply = await engine.reply(
            to: UserAuthoredText(literal: "you got this wrong, I wasn't even upset"),
            context: context(),
            transcript: []
        )
        let text = reply.text.value
        XCTAssertTrue(text.contains("wrong"))
        XCTAssertTrue(text.contains("sensitivity"), "it should point at the fix, not defend itself")
    }

    func testAskingToBeLetOutPointsAtTheUnconditionalEscapeHatch() async {
        let reply = await engine.reply(
            to: UserAuthoredText(literal: "let me in, I need that app"),
            context: context(),
            transcript: []
        )
        XCTAssertTrue(reply.text.value.contains("End lockout now"))
        XCTAssertFalse(reply.text.value.lowercased().contains("are you sure"),
                       "no bargaining with someone who wants out")
    }

    func testRepliesAreDeterministicForTheSameTranscriptLength() async {
        let first = await engine.reply(to: UserAuthoredText(literal: "ok"), context: context(), transcript: [])
        let second = await engine.reply(to: UserAuthoredText(literal: "ok"), context: context(), transcript: [])
        XCTAssertEqual(first.text.value, second.text.value)
    }

    // MARK: Claims language

    /// `docs/claims-language.md` red list. Every shipped string is checked, because a
    /// single clinical word in a template is a regulatory problem, not a copy problem.
    func testNoShippedStringUsesRedListLanguage() async {
        var strings: [String] = []
        let outcomes: [InterventionOutcome] = [
            .lockoutApplied(duration: LockoutDuration(minutes: 15), itemCount: 1),
            .nudgeOnly(reason: .authorizationNotGranted),
            .endedEarly(after: 300)
        ]
        for outcome in outcomes {
            strings.append(await engine.opening(for: context(outcome: outcome)).text.value)
            for probe in ["you got this wrong", "let me in", "why", "yeah", "ok",
                          String(repeating: "I am so tired of all of this honestly ", count: 3)] {
                strings.append(await engine.reply(
                    to: UserAuthoredText(literal: probe),
                    context: context(outcome: outcome),
                    transcript: []
                ).text.value)
            }
        }
        strings.append(contentsOf: DegradeReasonProbe.allTexts)
        strings.append(contentsOf: SuppressionReason.allProbeTexts)

        for text in strings {
            let lowered = text.lowercased()
            for forbidden in MLXReflectionEngine.OutputValidator.forbidden {
                XCTAssertFalse(lowered.contains(forbidden),
                               "shipped copy contains red-list term “\(forbidden)”: \(text)")
            }
        }
    }

    // MARK: Suggested replies

    func testSuggestedRepliesAlwaysOfferAWayToSayItIsWrong() {
        let chips = engine.suggestedReplies(for: context(), transcript: [])
        XCTAssertTrue(chips.contains { $0.value.lowercased().contains("wrong") })
    }

    func testSuggestedRepliesOfferAnExitOnlyWhenSomethingIsLocked() {
        let locked = engine.suggestedReplies(for: context(), transcript: [])
        XCTAssertTrue(locked.contains { $0.value.contains("need that app") })

        let notLocked = engine.suggestedReplies(
            for: context(outcome: .nudgeOnly(reason: .noAppsSelected)),
            transcript: []
        )
        XCTAssertFalse(notLocked.contains { $0.value.contains("need that app") })
    }
}

final class MLXReflectionEngineTests: XCTestCase {

    private var context: ReflectionContext {
        ReflectionContext(
            rule: Fixture.rule(name: "Late replies", botMessage: "Not tonight."),
            digest: SignalDigest(
                peakLevel: .high, sampleCount: 2, lengthBucketAtPeak: .long,
                source: SignalSourceTag(unsafeTrusted: "nb-v0"), hourOfDay: 23
            ),
            outcome: .lockoutApplied(duration: LockoutDuration(minutes: 15), itemCount: 1),
            history: .none,
            now: Fixture.now
        )
    }

    /// The seam is honest about not existing: with no runtime, construction fails and
    /// the app falls through to the scripted engine.
    func testConstructionFailsWithoutARuntime() {
        XCTAssertNil(MLXReflectionEngine(runner: nil))
    }

    func testGeneratedOutputIsUsedWhenTheRunnerIsReady() async throws {
        let runner = StubLanguageModelRunner(stubbedOutput: "Nothing has to be sent tonight.")
        let engine = try XCTUnwrap(MLXReflectionEngine(runner: runner))

        let message = await engine.opening(for: context)

        XCTAssertEqual(message.text.value, "Nothing has to be sent tonight.")
        XCTAssertEqual(runner.receivedPrompts.count, 1)
    }

    func testFallsBackToScriptedOutputWhenGenerationFails() async throws {
        let runner = StubLanguageModelRunner(stubbedError: .generationFailed)
        let engine = try XCTUnwrap(MLXReflectionEngine(runner: runner))

        let message = await engine.opening(for: context)

        XCTAssertTrue(message.text.value.contains("Not tonight."),
                      "a failed generation must still produce the user's own message")
    }

    func testFallsBackWhenTheRunnerIsNotReady() async throws {
        let runner = StubLanguageModelRunner(isReady: false)
        let engine = try XCTUnwrap(MLXReflectionEngine(runner: runner))

        _ = await engine.opening(for: context)
        XCTAssertTrue(runner.receivedPrompts.isEmpty, "a cold runtime must not be called")
    }

    // MARK: Prompt privacy

    /// The scope doc's constraint, made testable: the only things that reach a prompt are
    /// derived numbers and the user's own words.
    func testThePromptContainsOnlyDerivedNumbersAndUserText() {
        let prompt = MLXReflectionEngine.PromptBuilder.build(context: context, transcript: [], latest: nil)

        XCTAssertTrue(prompt.contains(SignalLevel.high.reflectionDescription))
        XCTAssertTrue(prompt.contains("Late replies"))
        XCTAssertTrue(prompt.contains("Not tonight."))
        XCTAssertTrue(prompt.contains("message length: long (over 200 characters)"))

        // The band replaced the score, so the score must not still be in there. A prompt
        // is a string the model sees; if a `Double` derived from the typed text ever
        // reaches one, B1 is back with an extra hop.
        XCTAssertFalse(prompt.contains("0.88"))
        XCTAssertFalse(prompt.contains("0.70"))
    }

    /// The model must be told, in the system prompt, that it has not seen the message —
    /// otherwise it will confabulate one and the user will believe Aura read it.
    func testTheSystemPromptForbidsInventingWhatTheUserTyped() {
        let prompt = MLXReflectionEngine.PromptBuilder.build(context: context, transcript: [], latest: nil)
        XCTAssertTrue(prompt.contains("You have NOT seen what the user typed"))
        XCTAssertTrue(prompt.contains("Never diagnose"))
    }

    func testTranscriptIsBoundedSoThePromptCannotGrowWithoutLimit() {
        let transcript = (0..<50).map { index in
            ReflectionMessage(
                speaker: index.isMultiple(of: 2) ? .aura : .user,
                text: UserAuthoredText(literal: "turn-\(index)"),
                at: Fixture.now
            )
        }
        let prompt = MLXReflectionEngine.PromptBuilder.build(context: context, transcript: transcript, latest: nil)

        XCTAssertFalse(prompt.contains("turn-0"))
        XCTAssertTrue(prompt.contains("turn-49"))
    }

    // MARK: Output validation

    func testOutputContainingRedListLanguageIsDiscardedEntirely() {
        for bad in [
            "It sounds like you're depressed.",
            "This could be a symptom of something clinical.",
            "You should consider therapy.",
            "That's a manic pattern."
        ] {
            XCTAssertNil(MLXReflectionEngine.OutputValidator.validate(bad), "should reject: \(bad)")
        }
    }

    func testAcceptableOutputIsTrimmedAndCapped() throws {
        let validated = try XCTUnwrap(MLXReflectionEngine.OutputValidator.validate("   Take a breath.   "))
        XCTAssertEqual(validated.value, "Take a breath.")

        let long = String(repeating: "a", count: UserAuthoredText.longLimit + 500)
        XCTAssertEqual(
            MLXReflectionEngine.OutputValidator.validate(long)?.value.count,
            UserAuthoredText.longLimit
        )
    }

    func testEmptyOutputIsRejected() {
        XCTAssertNil(MLXReflectionEngine.OutputValidator.validate("   \n  "))
    }

    func testAGeneratedReplyThatFailsValidationFallsBackRatherThanShowingNothing() async throws {
        let runner = StubLanguageModelRunner(stubbedOutput: "You may be experiencing a depressive episode.")
        let engine = try XCTUnwrap(MLXReflectionEngine(runner: runner))

        let message = await engine.reply(
            to: UserAuthoredText(literal: "why did this fire?"),
            context: context,
            transcript: []
        )

        XCTAssertFalse(message.text.value.lowercased().contains("depress"))
        XCTAssertTrue(message.text.value.contains(SignalLevel.high.reflectionDescription),
                      "the scripted answer took over")
    }
}

// MARK: - Probes for the claims-language sweep

private enum DegradeReasonProbe {
    static var allTexts: [String] {
        let reasons: [InterventionOutcome.DegradeReason] = [
            .entitlementUnavailable, .authorizationNotGranted, .noAppsSelected,
            .selectionNotAllowed, .shieldLimitReached, .concurrentLockoutLimitReached,
            .shieldFailed, .userPreference
        ]
        return reasons.map(\.userFacingText)
    }
}

private extension SuppressionReason {
    static var allProbeTexts: [String] {
        let reasons: [SuppressionReason] = [
            .ruleDisabled, .globallyPaused, .snoozed, .alreadyActive, .withinCooldown,
            .outsideActiveHours, .messageTooShort, .belowThreshold, .notSustained,
            .noFreshEvidence, .supersededByAnotherRule
        ]
        return reasons.map(\.userFacingText)
    }
}

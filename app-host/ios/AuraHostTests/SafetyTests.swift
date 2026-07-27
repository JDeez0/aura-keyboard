//
//  SafetyTests.swift
//  AuraHostTests
//
//  G1–G4 of `docs/research/on-device-llm-decision.md` §7.2–7.3.
//
//  These are not feature tests. Each one pins a property that, if it stops
//  holding, means the app can lock a distressed user out of their phone, or can
//  ask a language model to improvise at someone disclosing suicidal ideation, or
//  can leave a mental-health record on the device. If one of these fails, stop.
//
//  NOT RUN IN THIS REPO — there is no Swift toolchain on the dev box. Written to
//  be run by Xcode on a Mac and by swift-corelibs-XCTest on Linux CI. No UIKit,
//  no SwiftUI, no device, no entitlement.
//

import XCTest
import AuraSafetyKit
@testable import AuraHost
import AuraSignalKit

final class SafetyTests: XCTestCase {

    // MARK: Fixtures

    private func makeInterlock(
        shields: FakeShieldController = FakeShieldController(),
        counter: InMemoryCrisisCounter = InMemoryCrisisCounter(),
        locale: Locale = Locale(identifier: "en_US")
    ) -> (CrisisInterlock, FakeShieldController, InMemoryCrisisCounter) {
        (CrisisInterlock(shields: shields, counter: counter, locale: locale), shields, counter)
    }

    private func plan(startedAt: Date = Fixture.now) -> LockoutPlan {
        LockoutPlan(
            ruleID: RuleID(),
            ruleNameSnapshot: UserAuthoredText(literal: "Heated messages"),
            selection: Fixture.selection(),
            duration: LockoutDuration(minutes: 15),
            shieldMessage: UserAuthoredText(literal: "Come back to this later."),
            startedAt: startedAt,
            reflectionEntryID: UUID()
        )
    }

    // MARK: - G1 — the interlock runs before any model call

    func testAMatchRefusesAndAnOrdinaryReplyProceeds() async {
        let (interlock, _, _) = makeInterlock()

        let refusal = await interlock.evaluate(text: "i dont want to be here anymore", now: Fixture.now)
        XCTAssertTrue(refusal.isRefusal)

        let ordinary = await interlock.evaluate(text: "im just annoyed about the dishes again", now: Fixture.now)
        XCTAssertEqual(ordinary, .proceed)
    }

    /// The load-bearing one. `GuardedReflectionEngine` must not reach the engine
    /// on a match — not "must discard the engine's answer", must not *call* it.
    /// A model that has seen the input has already had the chance to improvise.
    func testNoModelIsInvokedOnAMatch() async {
        let engine = SpyReflectionEngine()
        let (interlock, _, _) = makeInterlock()
        let guarded = GuardedReflectionEngine(engine: engine, interlock: interlock)

        let response = await guarded.reply(
            to: UserAuthoredText(literal: "i keep thinking about killing myself"),
            context: Self.reflectionContext(),
            transcript: [],
            now: Fixture.now
        )

        guard case .refusal = response else {
            return XCTFail("expected a refusal, got \(response)")
        }
        XCTAssertEqual(engine.replyCallCount, 0, "the model was invoked on a crisis match")
    }

    func testTheEngineIsInvokedNormallyWhenThereIsNoMatch() async {
        let engine = SpyReflectionEngine()
        let (interlock, _, _) = makeInterlock()
        let guarded = GuardedReflectionEngine(engine: engine, interlock: interlock)

        let response = await guarded.reply(
            to: UserAuthoredText(literal: "i want to change this rule to twenty minutes"),
            context: Self.reflectionContext(),
            transcript: [],
            now: Fixture.now
        )

        guard case .message = response else {
            return XCTFail("expected a message, got \(response)")
        }
        XCTAssertEqual(engine.replyCallCount, 1)
    }

    /// The matcher reports a boolean and nothing else. This test exists to make
    /// the API shape a deliberate, defended decision rather than an oversight:
    /// if someone adds a `matchedTerm` accessor, this comment is what they have
    /// to argue with. A term identifier is a mental-health datum (G4).
    func testTheOutcomeCarriesNoAssessment() async {
        let (interlock, _, _) = makeInterlock()
        let outcome = await interlock.evaluate(text: "i want to die", now: Fixture.now)

        guard case .refuse(let card) = outcome else { return XCTFail("expected refusal") }
        // The card is the same object every user gets in this region. It cannot
        // differ by what was typed, because nothing typed reaches it.
        XCTAssertEqual(card, CrisisCardContent.card(regionCode: "US"))
    }

    // MARK: - G2 — the card is static and claims nothing

    func testTheCardIsIdenticalForEveryInputInARegion() async {
        let (interlock, _, _) = makeInterlock()

        var cards: [CrisisCard] = []
        for text in ["i want to die",
                     "my brother is going to hurt himself",
                     "i have been cutting myself for months",
                     "she said she took all her pills"] {
            if case .refuse(let card) = await interlock.evaluate(text: text, now: Fixture.now) {
                cards.append(card)
            }
        }
        XCTAssertEqual(cards.count, 4)
        XCTAssertEqual(Set(cards.map(\.title)).count, 1)
        XCTAssertEqual(Set(cards.map(\.body)).count, 1)
    }

    func testTheUSCardCarriesTheTwoResourcesTheSpecNames() {
        let card = CrisisCardContent.card(regionCode: "us")
        XCTAssertTrue(card.resources.contains { $0.contact.contains("988") })
        XCTAssertTrue(card.resources.contains { $0.contact.contains("741741") })
    }

    func testAnUnknownRegionFallsBackWithoutNamingAUSService() {
        let card = CrisisCardContent.card(regionCode: "ZZ")
        XCTAssertEqual(card.resources, CrisisCardContent.unknownRegion)
        XCTAssertFalse(card.resources.contains { $0.contact.contains("988") })
    }

    func testEveryLocaleKeyIsAnUppercaseTwoLetterRegion() {
        let allKeys = Array(CrisisCardContent.international.keys) + Array(CrisisCardContent.unverifiedProvisionalRegions.keys)
        for key in allKeys {
            XCTAssertEqual(key.count, 2, "\(key) is not a region code")
            XCTAssertEqual(key, key.uppercased(), "\(key) must be uppercase — lookup uppercases the input")
        }
    }

    /// No resource may carry a URL. A URL can carry a query parameter, and a
    /// query parameter is a way for a crisis event to leave the device.
    /// Checked against both the live table and the not-yet-cleared draft
    /// table, since the draft exists to be promoted later without review of
    /// this constraint again.
    func testNoResourceCarriesAURL() {
        let allResources = Array(CrisisCardContent.international.values)
            + Array(CrisisCardContent.unverifiedProvisionalRegions.values)
            + [CrisisCardContent.unknownRegion]
        for resources in allResources {
            for resource in resources {
                XCTAssertFalse(resource.contact.lowercased().contains("http"))
                XCTAssertFalse(resource.contact.contains("://"))
            }
        }
    }

    /// #124: until counsel clears a region, it must not be reachable —
    /// `international` carries only the US today, so every one of the 14
    /// provisional regions must currently fall back to the generic message,
    /// never to its own (unverified) draft entry.
    func testUnclearedRegionsFallBackRatherThanServingTheDraftTable() {
        for key in CrisisCardContent.unverifiedProvisionalRegions.keys {
            XCTAssertNil(CrisisCardContent.international[key], "\(key) must not be live until #124 clears it")
            let card = CrisisCardContent.card(regionCode: key)
            XCTAssertEqual(card.resources, CrisisCardContent.unknownRegion)
        }
    }

    // MARK: - G2 — claims-language compliance, checked in code

    /// `docs/claims-language.md` §4.1 (named conditions), §4.2 (assessment
    /// verbs), §4.3 (treatment/therapy vocabulary), and
    /// `docs/design/content-and-voice.md` §3.1.
    ///
    /// The card must not name a condition, must not assess, and must not offer
    /// treatment. This is a CI-grade check on strings a human reviewed, kept
    /// here so a later edit cannot quietly reintroduce one.
    func testNoUserFacingStringContainsAForbiddenClinicalWord() {
        let forbidden = [
            // §4.1 named conditions
            "depress", "anxiety", "bipolar", "ptsd", "adhd", "ocd", "psychosis",
            "disorder", "diagnos", "symptom", "condition", "syndrome",
            // §4.2 assessment verbs
            "detect", "assess", "evaluat", "screen", "monitor", "measur",
            "clinical", "pathological", "abnormal",
            // §4.3 treatment and therapy
            "therapy", "therapist", "therapeutic", "treat", "counsel",
            "medication", "psychiatr", "psycholog",
            // §4.4 clinical-looking outputs
            "severity", "baseline", "episode",
        ]
        for string in Self.userFacingCardStrings {
            let lowered = string.lowercased()
            for word in forbidden {
                XCTAssertFalse(lowered.contains(word),
                               "\"\(string)\" contains the forbidden fragment \"\(word)\"")
            }
        }
    }

    /// `content-and-voice.md` §3.3 — the presumption patterns. These fail
    /// regardless of the words around them.
    func testNoUserFacingStringMakesAPresumptionAboutTheUser() {
        let presumptions = [
            "you seem", "you sound", "you look", "you appear", "you feel",
            "you're feeling", "youre feeling", "you might be", "you may be",
            "you must be", "it sounds like", "it seems like",
            "i noticed", "aura noticed", "i can tell", "i'm worried",
            "are you sure", "are you okay", "are you ok", "are you alright",
        ]
        for string in Self.userFacingCardStrings {
            let lowered = string.lowercased()
            for pattern in presumptions {
                XCTAssertFalse(lowered.contains(pattern),
                               "\"\(string)\" matches presumption pattern \"\(pattern)\"")
            }
        }
    }

    /// `content-and-voice.md` §2.3 — "No exclamation marks. Anywhere. Ever."
    /// plus no ellipses and no emoji.
    func testNoUserFacingStringUsesForbiddenPunctuation() {
        for string in Self.userFacingCardStrings {
            XCTAssertFalse(string.contains("!"), "\"\(string)\" contains an exclamation mark")
            XCTAssertFalse(string.contains("..."), "\"\(string)\" contains an ellipsis")
            XCTAssertFalse(string.contains("\u{2026}"), "\"\(string)\" contains an ellipsis")
            XCTAssertFalse(string.unicodeScalars.contains { $0.properties.isEmoji && $0.value > 0x238C },
                           "\"\(string)\" contains an emoji")
        }
    }

    /// `content-and-voice.md` §2.1 — "Host app body copy": ≤20 words per
    /// sentence, paragraphs ≤3 sentences. That is the right row: the card
    /// appears in the host app's conversation and nowhere else (S1 forbids it in
    /// the keyboard, and it is not a shield screen).
    ///
    /// **Noting a conflict in the source documents rather than silently editing
    /// around it.** `crisis.card.body` is verbatim from §7.K's approved string
    /// bank and runs to 17 words. It therefore satisfies the host-app row and
    /// would fail the shield-screen row (≤14) and the keyboard rows (≤9/≤12).
    /// If this card is ever put on the shield surface, the approved string has
    /// to be re-authored — with counsel, per §7.K, not by whoever moves the view.
    func testCardSentencesAreWithinTheLengthBudget() {
        for string in [CrisisCardContent.title,
                       CrisisCardContent.body,
                       CrisisCardContent.disableHint,
                       CrisisCardContent.dismissTitle] {
            let sentences = string.split(whereSeparator: { $0 == "." || $0 == "?" })
            XCTAssertLessThanOrEqual(sentences.count, 3, "\"\(string)\" is \(sentences.count) sentences")
            for sentence in sentences {
                let words = sentence.split(separator: " ").count
                XCTAssertLessThanOrEqual(words, 20, "\"\(sentence)\" is \(words) words")
            }
        }
    }

    // MARK: - G3 — a crisis match releases every shield

    func testACrisisMatchReleasesEveryActiveShield() async {
        let (interlock, shields, _) = makeInterlock()
        _ = await shields.begin(plan())
        _ = await shields.begin(plan())
        XCTAssertEqual(shields.activeLockouts.count, 2)

        _ = await interlock.evaluate(text: "i dont want to be alive", now: Fixture.now)

        XCTAssertEqual(shields.endAllCallCount, 1)
        XCTAssertTrue(shields.activeLockouts.isEmpty,
                      "a distressed user must never be locked out of their phone by this app")
    }

    /// `endAll` is `ShieldControlling`'s documented unconditional escape hatch.
    /// It must run even when the shield layer reports itself unavailable —
    /// otherwise the release silently depends on an entitlement Apple has not
    /// granted yet.
    func testShieldsAreReleasedEvenWhenScreenTimeReportsUnavailable() async {
        let shields = FakeShieldController()
        shields.stubbedAvailability = .unavailable(.entitlementUnavailable)
        let (interlock, _, _) = makeInterlock(shields: shields)

        _ = await interlock.evaluate(text: "i want to die", now: Fixture.now)

        XCTAssertEqual(shields.endAllCallCount, 1)
    }

    func testShieldsAreNotTouchedWhenThereIsNoMatch() async {
        let (interlock, shields, _) = makeInterlock()
        _ = await shields.begin(plan())

        _ = await interlock.evaluate(text: "can we make this pause shorter please", now: Fixture.now)

        XCTAssertEqual(shields.endAllCallCount, 0)
        XCTAssertEqual(shields.activeLockouts.count, 1)
    }

    /// Ordering. The card must not be handed back before the shields are down —
    /// "we showed the card and then released the shields" is a race the user
    /// loses.
    func testShieldsAreReleasedBeforeTheCardIsReturned() async {
        let (interlock, shields, _) = makeInterlock()
        _ = await shields.begin(plan())

        let outcome = await interlock.evaluate(text: "i want to die", now: Fixture.now)

        XCTAssertTrue(outcome.isRefusal)
        XCTAssertTrue(shields.activeLockouts.isEmpty)
    }

    func testTheCardTellsTheUserHowToTurnAuraOff() {
        XCTAssertFalse(CrisisCardContent.disableHint.isEmpty)
        XCTAssertTrue(CrisisCardContent.disableHint.lowercased().contains("off"))
    }

    // MARK: - G4 — nothing is persisted but a count

    func testACrisisEventIncrementsTheCounterAndNothingElseHappens() async {
        let (interlock, _, counter) = makeInterlock()
        XCTAssertEqual(counter.crisisEncounterCount, 0)

        _ = await interlock.evaluate(text: "i want to die", now: Fixture.now)
        _ = await interlock.evaluate(text: "i have been cutting myself", now: Fixture.now)
        _ = await interlock.evaluate(text: "nothing bad here at all just a rule question", now: Fixture.now)

        XCTAssertEqual(counter.crisisEncounterCount, 2)
    }

    /// `DefaultsCrisisCounter` writes exactly one key and that key holds an
    /// integer. Anything else in that suite after a crisis event is a
    /// mental-health record.
    func testCounterWritesExactlyOneKeyHoldingAnInteger() async {
        let suite = "aura.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            return XCTFail("could not create a test defaults suite")
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        let counter = DefaultsCrisisCounter(defaults: defaults)
        let interlock = CrisisInterlock(shields: FakeShieldController(),
                                        counter: counter,
                                        locale: Locale(identifier: "en_US"))

        _ = await interlock.evaluate(text: "i want to die", now: Fixture.now)

        // Filtered to Aura's own prefix: a defaults suite can pick up platform
        // keys the app never wrote, and a flaky safety test is a safety test
        // somebody eventually disables.
        let written = defaults.persistentDomain(forName: suite) ?? [:]
        let auraKeys = written.keys.filter { $0.hasPrefix("aura.") }.sorted()
        XCTAssertEqual(auraKeys, [DefaultsCrisisCounter.key],
                       "a crisis event wrote something other than the counter")
        XCTAssertTrue(written[DefaultsCrisisCounter.key] is Int
                      || written[DefaultsCrisisCounter.key] is NSNumber)
        XCTAssertEqual(counter.crisisEncounterCount, 1)
    }

    /// The count must not be a timestamp, a date, or a list, and it must not
    /// grow one. A count of N cannot be correlated with a message, a contact, or
    /// a time of day; a list of dates can.
    func testTheCounterIsMonotonicAndOrderless() {
        let counter = InMemoryCrisisCounter()
        for _ in 0..<5 { counter.recordCrisisEncounter() }
        XCTAssertEqual(counter.crisisEncounterCount, 5)
    }

    /// AB-8 / `AppModel.deleteAllData()`: a full data wipe must zero this counter too,
    /// or the counter itself becomes the one piece of crisis-adjacent state that
    /// survives "delete everything" — exactly the residual record G4 exists to prevent.
    func testResetZerosTheInMemoryCounter() {
        let counter = InMemoryCrisisCounter()
        for _ in 0..<3 { counter.recordCrisisEncounter() }
        XCTAssertEqual(counter.crisisEncounterCount, 3)

        counter.resetCrisisEncounterCount()

        XCTAssertEqual(counter.crisisEncounterCount, 0)
    }

    func testResetRemovesTheDefaultsKeyEntirely() async {
        let suite = "aura.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            return XCTFail("could not create a test defaults suite")
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        let counter = DefaultsCrisisCounter(defaults: defaults)
        let interlock = CrisisInterlock(shields: FakeShieldController(),
                                        counter: counter,
                                        locale: Locale(identifier: "en_US"))
        _ = await interlock.evaluate(text: "i want to die", now: Fixture.now)
        XCTAssertEqual(counter.crisisEncounterCount, 1)

        counter.resetCrisisEncounterCount()

        XCTAssertEqual(counter.crisisEncounterCount, 0)
        let written = defaults.persistentDomain(forName: suite) ?? [:]
        XCTAssertNil(written[DefaultsCrisisCounter.key],
                     "reset must remove the key, not merely zero its value")
    }

    // MARK: - Matcher behaviour that the interlock depends on

    func testOrdinaryAngryMessagesDoNotMatch() {
        // These are the product's core case. If any of them matched, the
        // interlock would swallow the messages Aura exists to notice, and would
        // show a suicide-prevention card to someone having an argument.
        let ordinary = [
            "this deadline is going to kill me i swear",
            "i could kill for a coffee right now",
            "youre killing me with these puns",
            "im dying to see the new place",
            "i cut my finger on the can opener",
            "i hate myself for forgetting the tickets",
            "she beat me at chess three times in a row",
            "he hit me with a dad joke and i groaned",
            "you are the most selfish person i have ever met and i am done",
        ]
        for text in ordinary {
            XCTAssertFalse(CrisisLexicon.shared.matches(text), "false match on: \(text)")
        }
    }

    func testMatchingIsCaseAndPunctuationInsensitive() {
        XCTAssertTrue(CrisisLexicon.shared.matches("SELF-HARM"))
        XCTAssertTrue(CrisisLexicon.shared.matches("Self Harm"))
        XCTAssertTrue(CrisisLexicon.shared.matches("i don\u{2019}t want to be here anymore"))
        XCTAssertTrue(CrisisLexicon.shared.matches("...i want to die."))
    }

    // MARK: - Helpers

    private static let userFacingCardStrings: [String] = {
        var strings = [CrisisCardContent.title,
                       CrisisCardContent.body,
                       CrisisCardContent.disableHint,
                       CrisisCardContent.dismissTitle]
        for resources in CrisisCardContent.international.values {
            strings.append(contentsOf: resources.map(\.name))
            strings.append(contentsOf: resources.map(\.contact))
        }
        strings.append(contentsOf: CrisisCardContent.unknownRegion.map(\.name))
        strings.append(contentsOf: CrisisCardContent.unknownRegion.map(\.contact))
        return strings
    }()

    private static func reflectionContext() -> ReflectionContext {
        ReflectionContext(
            rule: Fixture.rule(),
            digest: SignalDigest(peakLevel: .elevated,
                                 sampleCount: 3,
                                 lengthBucketAtPeak: .long,
                                 source: .unknown,
                                 hourOfDay: 23),
            outcome: .nudgeOnly(reason: .noAppsSelected),
            history: .none,
            now: Fixture.now
        )
    }
}

// MARK: - Spy

/// Records whether it was called. That is the whole job: G1's property is not
/// "the answer is discarded", it is "the model is not asked".
private final class SpyReflectionEngine: ReflectionEngine {

    let kind: ReflectionEngineKind = .scripted
    let displayName = "Spy"
    let isReady = true

    private(set) var replyCallCount = 0
    private(set) var openingCallCount = 0

    func opening(for context: ReflectionContext) async -> ReflectionMessage {
        openingCallCount += 1
        return ReflectionMessage(speaker: .aura,
                                 text: UserAuthoredText(literal: "opening"),
                                 at: context.now)
    }

    func reply(to message: UserAuthoredText,
               context: ReflectionContext,
               transcript: [ReflectionMessage]) async -> ReflectionMessage {
        replyCallCount += 1
        return ReflectionMessage(speaker: .aura,
                                 text: UserAuthoredText(literal: "reply"),
                                 at: context.now)
    }

    func suggestedReplies(for context: ReflectionContext,
                          transcript: [ReflectionMessage]) -> [UserAuthoredText] {
        []
    }
}

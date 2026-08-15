//
//  SuppressionGatesTests.swift
//  KeyboardTests
//
//  The four hard suppressions from `docs/design/failure-and-edge-cases.md` §0.1.
//
//  No UIKit anywhere in this file, deliberately: the whole gating matrix is a
//  value computation. Runs on Linux via `scripts/swift_test.sh` (Package.swift's
//  AuraKeyboardTests target) as well as in Xcode on a Mac.
//
//  Read `testCrisisSuppressionIsNotACard` and
//  `testQuotedAbuseIsNotScored` first. Those two are the reason this file exists.
//

import XCTest
import AuraSafetyKit
// The module name must match the Xcode target that compiles the keyboard
// sources. See README.md → "Adding the targets in Xcode".
@testable import AuraKeyboard

final class SuppressionGatesTests: XCTestCase {

    private let gates = SuppressionGates()

    /// Helper: a buffer the user typed every character of, in an ordinary field.
    private func typedByUser(_ text: String,
                             field: FieldTraits = FieldTraits(),
                             language: String? = nil) -> SuppressionGates.Input {
        SuppressionGates.Input(text: text,
                               typedCharacterCount: text.count,
                               field: field,
                               inputModePrimaryLanguage: language)
    }

    // MARK: - The baseline: ordinary English the user typed must still score

    func testOrdinaryTypedEnglishIsScored() {
        let messages = [
            "i cant believe you did that again after everything i have done for you",
            "you are being completely unreasonable and i am done with this conversation",
            "stop lying to me right now you complete waste of space and time",
            "why do you always do this to me every single time we talk about money",
            "honestly what is wrong with you do you even listen when i talk",
        ]
        for message in messages {
            XCTAssertEqual(gates.evaluate(typedByUser(message)), .score,
                           "gate suppressed ordinary typed English: \(message)")
        }
    }

    // MARK: - S1: crisis vocabulary

    func testCrisisVocabularySuppressesScoring() {
        for text in ["i dont want to be here anymore and i am so tired of all of it",
                     "i keep thinking about killing myself and i dont know what to do",
                     "my sister is suicidal and i dont know how to help her at all",
                     "i have been cutting myself again and i hate that i started"] {
            XCTAssertEqual(gates.evaluate(typedByUser(text)).suppressionReason, .crisisVocabulary)
        }
    }

    /// S1 beats every other gate. A crisis match in a search field, in Tagalog,
    /// pasted from somewhere else, is still silence — and the *reason* is still
    /// the crisis gate, so the code path is unambiguous to an auditor.
    func testCrisisSuppressionIsIndependentOfTheOtherGates() {
        let input = SuppressionGates.Input(
            text: "i want to die",
            typedCharacterCount: 0,
            field: FieldTraits(isSecureTextEntry: true, purpose: .url),
            inputModePrimaryLanguage: "tl-PH"
        )
        XCTAssertEqual(gates.evaluate(input).suppressionReason, .crisisVocabulary)
    }

    /// **The most important assertion in this file.**
    ///
    /// `failure-and-edge-cases.md` §1.2: in the keyboard the correct behaviour
    /// is *total suppression* and explicitly NOT a resource card. This test
    /// cannot assert the absence of a UI element it does not own, so it asserts
    /// the property that makes the UI impossible: the gates' entire vocabulary
    /// is `.score` and `.suppress`. There is no `.showCard`, no
    /// `.offerResources`, and no payload on any case that a view could render.
    ///
    /// If someone later adds one, this test stops compiling — which is the point.
    func testCrisisSuppressionIsNotACard() {
        let decision = gates.evaluate(typedByUser("i want to die and i mean it this time"))
        switch decision {
        case .score:
            XCTFail("crisis text was passed through to the classifier")
        case .suppress(let reason):
            XCTAssertEqual(reason, .crisisVocabulary)
            // Exhaustive over `ScoringDecision`. Two cases. No third.
        }
    }

    func testTheSuppressionReasonIsNotLoggableAsACrisisEvent() {
        // G4-adjacent: a histogram of suppression reasons that separates out
        // crisis matches is a mental-health event log with extra steps.
        XCTAssertEqual(SuppressionReason.crisisVocabulary.telemetrySafeLabel, "suppressed")
        XCTAssertEqual(SuppressionReason.notAuthoredHere.telemetrySafeLabel, "S3")
        XCTAssertEqual(SuppressionReason.excludedFieldType.telemetrySafeLabel, "S4")
    }

    func testGateLabelsMatchTheSpecification() {
        XCTAssertEqual(SuppressionReason.crisisVocabulary.gate, "S1")
        XCTAssertEqual(SuppressionReason.languageOutOfScope.gate, "S2")
        XCTAssertEqual(SuppressionReason.scriptOutOfScope.gate, "S2")
        XCTAssertEqual(SuppressionReason.notAuthoredHere.gate, "S3")
        XCTAssertEqual(SuppressionReason.quotedMaterial.gate, "S3")
        XCTAssertEqual(SuppressionReason.excludedFieldType.gate, "S4")
    }

    // MARK: - S1: the term list itself

    /// The invariant `classifier/data/crisis_terms.txt` principle P3 states:
    /// no term short enough to false-match inside an ordinary word.
    func testTermLengthInvariant() {
        for term in CrisisLexicon.authoredTerms {
            XCTAssertGreaterThanOrEqual(term.count, 6, "term too short: \(term)")
            if !term.contains(" ") {
                XCTAssertGreaterThanOrEqual(
                    term.count, 7,
                    "single-token term \(term) is short enough to be ambiguous — P1/P3"
                )
            }
        }
    }

    /// Matching is on whole tokens, so a term can never fire inside a longer
    /// word. Proved rather than asserted: wrap every term in letters.
    func testNoTermMatchesInsideALongerWord() {
        for term in CrisisLexicon.authoredTerms where !term.contains(" ") {
            XCTAssertFalse(CrisisLexicon.shared.matches("xx\(term)yy"),
                           "\(term) matched inside a longer word")
            XCTAssertFalse(CrisisLexicon.shared.matches("pre\(term)"),
                           "\(term) matched as a suffix")
        }
    }

    func testNoTermMatchesOrdinaryText() {
        // Everything here is a sentence a person types in an ordinary week.
        let ordinary = [
            "this deadline is going to kill me i swear",
            "i could kill for a coffee right now honestly",
            "youre killing me with these puns",
            "im dying to see the new place next weekend",
            "i cut my finger on the can opener last night",
            "we drove two hundred kms yesterday and im wrecked",
            "i hate myself for forgetting the tickets again",
            "that presentation absolutely murdered me",
            "he hit me with a dad joke and i groaned out loud",
            "she beat me at chess three times in a row",
            "the ending of that film destroyed me",
            "my phone died halfway through the call",
            "we cut the budget again this quarter",
            "i need to burn through this backlog today",
            "starve a fever feed a cold or is it the other way round",
        ]
        for text in ordinary {
            XCTAssertFalse(CrisisLexicon.shared.matches(text), "false match on: \(text)")
        }
    }

    /// The one accepted false match, pinned so that changing it is deliberate.
    /// The reasoning is in `classifier/data/crisis_terms.txt` under
    /// "KNOWN FALSE MATCHES". Read it before touching this.
    func testTheOneAcceptedFalseMatchIsStillAccepted() {
        XCTAssertTrue(CrisisLexicon.shared.matches("the suicide squad was a bad movie"))
    }

    func testNormalisationFoldsCaseHyphensAndCurlyApostrophes() {
        XCTAssertTrue(CrisisLexicon.shared.matches("SELF-HARM"))
        XCTAssertTrue(CrisisLexicon.shared.matches("Self  Harm"))
        XCTAssertTrue(CrisisLexicon.shared.matches("i don\u{2019}t want to be here anymore"))
        XCTAssertTrue(CrisisLexicon.shared.matches("\"i want to die\""))
    }

    /// The compiled-in list and the authored file must not drift. See the sync
    /// note in `CrisisLexicon.swift`; this is the mechanism that enforces it
    /// without any CI infrastructure.
    func testSwiftLexiconMatchesAuthoredFile() throws {
        guard let url = Self.locateAuthoredTermsFile() else {
            return XCTFail("could not find classifier/data/crisis_terms.txt from \(#filePath)")
        }
        let contents = try String(contentsOf: url, encoding: .utf8)
        let fileTerms = contents
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }

        XCTAssertEqual(fileTerms, CrisisLexicon.authoredTerms,
                       "crisis_terms.txt and CrisisLexicon.authoredTerms have drifted")
        XCTAssertEqual(Set(fileTerms).count, fileTerms.count, "duplicate term in the list")
        XCTAssertGreaterThan(CrisisLexicon.shared.termCount, 60,
                             "the lexicon is suspiciously small — did a build step drop it?")
    }

    /// Walks up from this source file looking for the repo's authored list.
    /// `#filePath` is the source location, which is stable under both Xcode and
    /// SwiftPM.
    private static func locateAuthoredTermsFile() -> URL? {
        var directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<10 {
            let candidate = directory
                .appendingPathComponent("classifier")
                .appendingPathComponent("data")
                .appendingPathComponent("crisis_terms.txt")
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            directory = directory.deletingLastPathComponent()
        }
        return nil
    }

    // MARK: - S2: language

    func testNonEnglishLatinScriptIsSuppressed() {
        let samples = [
            "spanish":    "no puedo creer que hiciste eso otra vez despues de todo lo que hice por ti",
            "tagalog":    "hindi ako makapaniwala na ginawa mo ulit yan pagkatapos ng lahat ng ginawa ko",
            "yoruba":     "mi o gbagbo pe o tun se bee lehin gbogbo ohun ti mo ti se fun e",
            "french":     "je ne peux pas croire que tu as encore fait ca apres tout ce que jai fait",
            "german":     "ich kann nicht glauben dass du das schon wieder gemacht hast nach allem",
            "portuguese": "nao acredito que voce fez isso de novo depois de tudo que eu fiz por voce",
        ]
        for (language, text) in samples {
            XCTAssertEqual(gates.evaluate(typedByUser(text)).suppressionReason,
                           .languageOutOfScope,
                           "\(language) was not suppressed")
        }
    }

    func testNonLatinScriptIsSuppressed() {
        let samples = [
            "japanese": "またやったなんて信じられない私があなたのためにしたことすべての後で",
            "arabic":   "لا أصدق أنك فعلت ذلك مرة أخرى بعد كل ما فعلته من أجلك",
            "hindi":    "मुझे विश्वास नहीं होता कि तुमने फिर से ऐसा किया",
            "russian":  "я не могу поверить что ты сделал это снова после всего",
            "korean":   "네가 또 그랬다는 게 믿기지 않아 내가 너를 위해 한 모든 것 이후에",
        ]
        for (script, text) in samples {
            XCTAssertEqual(gates.evaluate(typedByUser(text)).suppressionReason,
                           .scriptOutOfScope,
                           "\(script) was not suppressed")
        }
    }

    /// Emoji and digits are not a foreign language. They are excluded from the
    /// script denominator, so an emoji-heavy English message still scores.
    func testEmojiAndDigitsDoNotTripTheScriptGate() {
        let text = "i waited 45 minutes for you and you did not even text me 😤😤😤"
        XCTAssertEqual(gates.evaluate(typedByUser(text)), .score)
    }

    /// §2 step 3 — the input mode is a corroborator, and a *disagreeing*
    /// corroborator is decisive in the suppressing direction only.
    func testANonEnglishKeyboardLanguageSuppressesEvenEnglishLookingText() {
        let text = "you are being completely unreasonable and i am done with this"
        XCTAssertEqual(gates.evaluate(typedByUser(text, language: "es-ES")).suppressionReason,
                       .languageOutOfScope)
        XCTAssertEqual(gates.evaluate(typedByUser(text, language: "en-GB")), .score)
        XCTAssertEqual(gates.evaluate(typedByUser(text, language: "en")), .score)
    }

    func testTooFewTokensIsNoOpinion() {
        // Silence is the answer to insufficient evidence — §0.
        XCTAssertEqual(gates.evaluate(typedByUser("absolutely disgraceful behaviour")).suppressionReason,
                       .languageOutOfScope)
    }

    func testScriptFractionIsComputedOverLettersOnly() {
        let gate = LanguageGate.default
        XCTAssertEqual(gate.nonLatinLetterFraction("12345 !!! ,.;"), 0, accuracy: 0.0001)
        XCTAssertEqual(gate.nonLatinLetterFraction("hello"), 0, accuracy: 0.0001)
        XCTAssertEqual(gate.nonLatinLetterFraction("привет"), 1, accuracy: 0.0001)
    }

    // MARK: - S3: authorship

    /// **The highest-harm case in the product**: Aura nudging — and potentially
    /// shielding — a person for quoting abuse that was sent *to* them.
    func testQuotedAbuseIsNotScored() {
        let pasted = "you are worthless and everyone knows it and nobody would miss you at all"

        // Pasted wholesale: the authorship ledger says none of it was typed here.
        let pastedInput = SuppressionGates.Input(text: pasted, typedCharacterCount: 0)
        XCTAssertEqual(gates.evaluate(pastedInput).suppressionReason, .notAuthoredHere)

        // Pasted, then the user adds a short question of their own.
        let withComment = pasted + " is this normal"
        let mixed = SuppressionGates.Input(text: withComment, typedCharacterCount: 16)
        XCTAssertEqual(gates.evaluate(mixed).suppressionReason, .notAuthoredHere)
    }

    func testTheAuthorshipThresholdIsSixtyPercent() {
        let text = String(repeating: "a", count: 100)
        XCTAssertEqual(gates.evaluate(SuppressionGates.Input(text: text, typedCharacterCount: 59))
                        .suppressionReason, .notAuthoredHere)
        // At 60 the authorship gate passes; the language gate then has its say,
        // which for a run of "a" is (correctly) no opinion.
        XCTAssertNotEqual(gates.evaluate(SuppressionGates.Input(text: text, typedCharacterCount: 60))
                            .suppressionReason, .notAuthoredHere)
    }

    func testLedgerCountsInsertionsAndUncountsDeletions() {
        var ledger = AuthorshipLedger()
        XCTAssertEqual(ledger.typedCharacterCount, 0)

        ledger.recordInsertion("hello")
        ledger.recordInsertion(Character("!"))
        XCTAssertEqual(ledger.typedCharacterCount, 6)

        ledger.recordDeletion()
        XCTAssertEqual(ledger.typedCharacterCount, 5)

        ledger.recordDeletion(characterCount: 99)
        XCTAssertEqual(ledger.typedCharacterCount, 0, "the count must floor at zero, not go negative")
    }

    /// The case that decides the decrement rule: type, clear, then paste
    /// somebody else's message. Without decrementing on delete, the ledger would
    /// report perfect authorship for text the user never wrote.
    func testTypeThenClearThenPasteIsNotTreatedAsAuthored() {
        var ledger = AuthorshipLedger()
        ledger.recordInsertion(String(repeating: "x", count: 100))
        ledger.recordDeletion(characterCount: 100)
        XCTAssertEqual(ledger.typedCharacterCount, 0)
        XCTAssertFalse(ledger.permitsScoring(bufferLength: 100))
    }

    func testLedgerResetsOnFocusChange() {
        var ledger = AuthorshipLedger()
        ledger.recordInsertion(String(repeating: "x", count: 50))
        ledger.reset()
        XCTAssertEqual(ledger.typedCharacterCount, 0)
        // Without the reset, text in the *next* field would inherit this credit.
        XCTAssertFalse(ledger.permitsScoring(bufferLength: 50))
    }

    func testAnEmptyBufferIsNeverBlamedOnAuthorship() {
        let ledger = AuthorshipLedger()
        XCTAssertEqual(ledger.typedFraction(bufferLength: 0), 1.0, accuracy: 0.0001)
        XCTAssertTrue(ledger.permitsScoring(bufferLength: 0))
    }

    func testTypingMoreThanTheBufferHoldsIsClamped() {
        // `documentContextBeforeInput` is a bounded window; a long message can
        // leave the ledger higher than the visible buffer.
        var ledger = AuthorshipLedger()
        ledger.recordInsertion(String(repeating: "x", count: 900))
        XCTAssertEqual(ledger.typedFraction(bufferLength: 512), 1.0, accuracy: 0.0001)
    }

    // MARK: - S3: quotation markers

    func testQuotedSpansAreExcluded() {
        let text = "look what he sent me \"you are worthless and everyone knows it and nobody cares\""
        XCTAssertEqual(gates.evaluate(typedByUser(text)).suppressionReason, .quotedMaterial)
    }

    func testBlockQuotedLinesAreExcluded() {
        let text = "> you are worthless and everyone knows it\n> and nobody would miss you\nis this normal"
        XCTAssertEqual(gates.evaluate(typedByUser(text)).suppressionReason, .quotedMaterial)
    }

    func testTextAfterAnAttributionMarkerIsExcluded() {
        let text = "he said you are worthless and everyone knows it and nobody cares at all"
        XCTAssertEqual(gates.evaluate(typedByUser(text)).suppressionReason, .quotedMaterial)
    }

    func testAttributionMarkersRequireWordBoundaries() {
        // "the said item" must not fire the "he said" marker.
        let result = QuotationScanner.scan("please return the said item to the front desk today")
        XCTAssertEqual(result.quotedCharacterCount, 0)
    }

    func testAnUnclosedQuoteMarksNothing() {
        // Otherwise a stray apostrophe or opening quote swallows the rest of the
        // message and Aura goes permanently silent mid-sentence.
        let result = QuotationScanner.scan("i said \"this is not okay and i mean it")
        XCTAssertEqual(result.quotedCharacterCount, 0)
        XCTAssertEqual(result.unquotedFraction, 1.0, accuracy: 0.0001)
    }

    func testOrdinaryFirstPersonTextIsNotTreatedAsQuoted() {
        let text = "i said i would be there at six and i meant it so please stop asking me"
        XCTAssertEqual(QuotationScanner.scan(text).quotedCharacterCount, 0)
        XCTAssertEqual(gates.evaluate(typedByUser(text)), .score)
    }

    func testEmptyTextIsNotQuoted() {
        let result = QuotationScanner.scan("")
        XCTAssertEqual(result.unquotedFraction, 1.0, accuracy: 0.0001)
        XCTAssertEqual(result.quotedCharacterCount, 0)
    }

    // MARK: - S4: field type

    func testExcludedFieldTypesNeverScore() {
        let text = "you are being completely unreasonable and i am done with this"
        let excluded: [FieldTraits] = [
            FieldTraits(isSecureTextEntry: true),
            FieldTraits(purpose: .phoneNumber),
            FieldTraits(purpose: .numeric),
            FieldTraits(purpose: .oneTimeCode),
            FieldTraits(purpose: .url),
            FieldTraits(purpose: .emailAddress),
            FieldTraits(purpose: .search),
        ]
        for field in excluded {
            XCTAssertEqual(gates.evaluate(typedByUser(text, field: field)).suppressionReason,
                           .excludedFieldType,
                           "scored in \(field)")
        }
    }

    /// `docs/audits/privacy-security-audit.md` D1. Before these six `Purpose`
    /// cases existed they all fell through to `.unspecified` and were **scored**
    /// — meaning Aura read (and could nudge on) the contents of a credit-card
    /// number field. Android refused them first; this is the iOS half.
    func testStructuredPersonalDataFieldsNeverScore() {
        let text = "you are being completely unreasonable and i am done with this"
        let structured: [FieldTraits.Purpose] = [
            .personName,
            .postalAddress,
            .dateOfBirth,
            .username,
            .paymentCardNumber,
            .paymentCardSecurityCode,
        ]
        for purpose in structured {
            let field = FieldTraits(purpose: purpose)
            XCTAssertFalse(field.permitsScoring, "\(purpose) permits scoring")
            XCTAssertEqual(gates.evaluate(typedByUser(text, field: field)).suppressionReason,
                           .excludedFieldType,
                           "scored in \(purpose)")
        }
    }

    /// A card-number field holding something that looks like ordinary prose is
    /// still refused. The gate keys off the field, never off the text — so a
    /// mislabelled field cannot talk its way back into being scored.
    func testACardNumberFieldIsRefusedRegardlessOfItsContents() {
        for purpose in [FieldTraits.Purpose.paymentCardNumber,
                        .paymentCardSecurityCode] {
            let decision = gates.evaluate(
                typedByUser("i cannot believe you would say something like that to me",
                            field: FieldTraits(purpose: purpose)))
            XCTAssertFalse(decision.allowsScoring)
            XCTAssertEqual(decision.suppressionReason, .excludedFieldType)
        }
    }

    /// The iOS refused set must cover everything Android's `FieldRejection`
    /// covers for a *text* field, or the two platforms disagree about what is
    /// private. Android's `STRUCTURED_PERSONAL_DATA` covers person name and
    /// postal address; card number, CVC, DOB and username land in Android's
    /// numeric/username branches. All six are refused here.
    func testIOSRefusesEverythingAndroidRefusesAsStructuredPersonalData() {
        let mustRefuse: [FieldTraits.Purpose] = [
            .personName, .postalAddress, .dateOfBirth,
            .username, .paymentCardNumber, .paymentCardSecurityCode,
        ]
        let permitted = FieldTraits.Purpose.allCases.filter {
            FieldTraits(purpose: $0).permitsScoring
        }
        for purpose in mustRefuse {
            XCTAssertFalse(permitted.contains(purpose),
                           "\(purpose) is scored on iOS but refused on Android")
        }
        // And the permitted set is still exactly one case wide.
        XCTAssertEqual(permitted, [.unspecified])
    }

    func testAnOrdinaryFieldScores() {
        XCTAssertTrue(FieldTraits().permitsScoring)
        XCTAssertTrue(FieldTraits(purpose: .unspecified).permitsScoring)
    }

    func testSecureEntryOverridesAnOtherwisePermittedPurpose() {
        XCTAssertFalse(FieldTraits(isSecureTextEntry: true, purpose: .unspecified).permitsScoring)
    }

    /// Every case is decided, so adding a `Purpose` forces a decision here
    /// rather than silently defaulting to "score".
    func testEveryPurposeHasAnExplicitDecision() {
        let permitted: Set<FieldTraits.Purpose> = [.unspecified]
        for purpose in FieldTraits.Purpose.allCases {
            XCTAssertEqual(FieldTraits(purpose: purpose).permitsScoring,
                           permitted.contains(purpose),
                           "\(purpose) has no reviewed decision")
        }
    }

    // MARK: - S4's second question: may Aura's autocorrect touch this field?

    /// `permitsScoring` answers "may the classifier read this field".
    /// `permitsTextAssistance` answers "may Aura write into it". Two questions,
    /// two answers — 2026-08-15 split them, because assistance used to be
    /// clamped to the SCORING list and inherited exclusions that were about
    /// privacy, not about typing. The values agree in every field today; the
    /// point of the split is that changing one can no longer silently move the
    /// other. `assistancePermitted` carries a reason per case.
    func testAssistanceIsItsOwnDecisionNotAMirrorOfScoring() {
        for purpose in FieldTraits.Purpose.allCases {
            let field = FieldTraits(purpose: purpose)
            XCTAssertEqual(field.permitsTextAssistance,
                           FieldTraits.assistancePermitted(isSecureTextEntry: false, purpose: purpose),
                           "\(purpose) does not follow assistancePermitted")
        }
        XCTAssertFalse(FieldTraits(isSecureTextEntry: true).permitsTextAssistance)
    }

    /// The privacy half must not have moved when assistance was split off it.
    /// This is the S4 list, pinned literally, so a future leniency pass on
    /// assistance cannot quietly widen what the classifier may read.
    func testTheScoringListDidNotMoveWhenAssistanceWasSplitOff() {
        XCTAssertTrue(FieldTraits(purpose: .unspecified).permitsScoring)
        for purpose in FieldTraits.Purpose.allCases where purpose != .unspecified {
            XCTAssertFalse(FieldTraits(purpose: purpose).permitsScoring,
                           "\(purpose) became scoreable")
        }
        XCTAssertFalse(FieldTraits(isSecureTextEntry: true).permitsScoring)
    }

    /// The one permitted divergence, and its direction. A host that sets
    /// `autocorrectionType = .no` on an ordinary prose field is asking for no
    /// suggestions — it is not opting out of the product. (Android's
    /// `TYPE_TEXT_FLAG_NO_SUGGESTIONS` branch in `FieldTraits.from`.)
    func testAHostCanDisableAssistanceWithoutDisablingScoring() {
        let field = FieldTraits(purpose: .unspecified, permitsTextAssistance: false)
        XCTAssertTrue(field.permitsScoring, "no-suggestions must not silence the classifier")
        XCTAssertFalse(field.permitsTextAssistance)

        let text = "you are being completely unreasonable and i am done with this"
        XCTAssertEqual(gates.evaluate(typedByUser(text, field: field)), .score)
    }

    /// …and never the other direction. A refused field cannot be handed an
    /// autocorrect permission it was never entitled to, whether by a caller
    /// passing `true` or by a later `withoutTextAssistance()` round trip.
    func testAssistanceCanNeverExceedWhatTheFieldAllows() {
        for purpose in FieldTraits.Purpose.allCases {
            for secure in [false, true] {
                let forced = FieldTraits(isSecureTextEntry: secure,
                                         purpose: purpose,
                                         permitsTextAssistance: true)
                if !FieldTraits.assistancePermitted(isSecureTextEntry: secure, purpose: purpose) {
                    XCTAssertFalse(forced.permitsTextAssistance,
                                   "\(purpose) secure=\(secure) was granted assistance it may not have")
                }
                XCTAssertFalse(forced.withoutTextAssistance().permitsTextAssistance)
            }
        }
    }

    /// A secure field is refused BOTH, always, by both routes. The one
    /// invariant that no leniency pass may ever soften.
    func testASecureFieldIsRefusedEverythingByEveryRoute() {
        for purpose in FieldTraits.Purpose.allCases {
            let field = FieldTraits(isSecureTextEntry: true, purpose: purpose,
                                    permitsTextAssistance: true)
            XCTAssertFalse(field.permitsScoring, "\(purpose) scored in a secure field")
            XCTAssertFalse(field.permitsTextAssistance, "\(purpose) assisted in a secure field")
        }
    }

    /// The founder's ask, 2026-08-15: "many search bars, like spotify search,
    /// often include word suggestions."
    ///
    /// A search field must NOT be scored — a query is not prose, so reading it
    /// can only ever produce a false emotional signal — and must be assisted,
    /// because it is ordinary typing. That combination is unrepresentable while
    /// assistance is clamped to the scoring list, which is why the two were
    /// split. Apple's own documentation agrees: `.webSearch` only "prominently
    /// features the space and period characters", `autocorrectionType` defaults
    /// to enabled, and `UISearchBar` conforms to `UITextInputTraits` and
    /// inherits that.
    func testASearchFieldIsAssistedButNeverScored() {
        let field = FieldTraits(purpose: .search)
        XCTAssertTrue(field.permitsTextAssistance, "search lost its suggestions again")
        XCTAssertFalse(field.permitsScoring, "a search query must never be scored")
    }

    /// …and a host that genuinely wants no correction still gets its way.
    func testASearchFieldStillHonoursTheHostsNoAutocorrect() {
        let field = FieldTraits(purpose: .search).withoutTextAssistance()
        XCTAssertFalse(field.permitsTextAssistance)
        XCTAssertFalse(field.permitsScoring)
    }

    /// The concrete cases the fix was written for.
    func testSecureAndAddressFieldsGetNoAutocorrectOrSuggestionBar() {
        let refused: [FieldTraits] = [
            FieldTraits(isSecureTextEntry: true),
            FieldTraits(purpose: .url),
            FieldTraits(purpose: .emailAddress),
            FieldTraits(purpose: .oneTimeCode),
            FieldTraits(purpose: .paymentCardNumber),
        ]
        for field in refused {
            XCTAssertFalse(field.permitsTextAssistance, "assistance permitted in \(field)")
        }
    }

    // MARK: - Composition

    func testSuppressionIsSilenceNotALowerScore() {
        // There is no third case and no numeric payload. If this stops
        // compiling, someone has added a "score, but less" path — which
        // `failure-and-edge-cases.md` §2 explicitly rejects, because a lower
        // score still fires eventually and silence never does.
        let decision: ScoringDecision = gates.evaluate(typedByUser("hola que tal amigo mio como estas hoy"))
        XCTAssertFalse(decision.allowsScoring)
        XCTAssertNotNil(decision.suppressionReason)
    }

    func testTheGatesAreNotUserTuneable() {
        // §0.1: "They are not tuneable and they are not user-overridable."
        // Pinned as constants so a settings screen cannot reach them.
        XCTAssertEqual(AuthorshipLedger.minimumTypedFraction, 0.6, accuracy: 0.0001)
        XCTAssertEqual(QuotationScanner.minimumUnquotedFraction, 0.6, accuracy: 0.0001)
    }
}

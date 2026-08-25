import XCTest
@testable import AuraKeyboard

/// The curated exception to "a real word is never auto-corrected".
///
/// The `mustNotChange` cases are the point of this file. LanguageTool ships its
/// equivalent rule with four *accepted* false positives ("prison cant",
/// "William Cant"); here they are fixtures that must pass, not losses.
final class ConfusionSetCorrectorTests: XCTestCase {

    private func correct(_ literal: String, after previous: String?) -> String? {
        ConfusionSetCorrector.correction(for: literal, previousWord: previous)
    }

    // MARK: Fires where the preceding word decides it

    func testContractsAfterASubjectPronoun() {
        XCTAssertEqual(correct("cant", after: "i"), "can't")
        XCTAssertEqual(correct("cant", after: "you"), "can't")
        XCTAssertEqual(correct("wont", after: "they"), "won't")
        XCTAssertEqual(correct("wont", after: "it"), "won't")
    }

    func testContractsAtSentenceStartWhereThatIsDecisive() {
        XCTAssertEqual(correct("lets", after: nil), "let's")
        XCTAssertEqual(correct("ill", after: nil), "I'll")
        XCTAssertEqual(correct("lets", after: "and"), "let's")
    }

    func testPreservesTheTypedCapital() {
        // Sentence start, so the mid-sentence proper-noun guard does not apply.
        XCTAssertEqual(correct("Lets", after: nil), "Let's")
    }

    // MARK: Must not change — the whole point

    func testLeavesTheNounReadings() {
        // "cant" = hypocritical talk; "wont" = habit.
        for previous in ["the", "political", "prison", "of", "religious"] {
            XCTAssertNil(correct("cant", after: previous), "\"\(previous) cant\" is the noun")
        }
        for previous in ["his", "her", "was", "as"] {
            XCTAssertNil(correct("wont", after: previous), "\"\(previous) wont\" is the noun")
        }
    }

    func testLeavesLetsAsAVerb() {
        for previous in ["it", "that", "which", "he", "she", "who"] {
            XCTAssertNil(correct("lets", after: previous), "\"\(previous) lets\" is the verb")
        }
    }

    func testLeavesIllAsAnAdjective() {
        for previous in ["was", "is", "feels", "terminally", "seriously", "very"] {
            XCTAssertNil(correct("ill", after: previous), "\"\(previous) ill\" is the adjective")
        }
    }

    // MARK: Companions to the texting-vocabulary pack (2026-08-25)

    /// "sm" and "gpt" entered the lexicon as protected texting vocabulary, and
    /// each sits one adjacent key from a very common word (am, got). These
    /// entries give the shielded slip its fix back — they ship WITH the
    /// lexicon additions and must be removed together.
    func testSlipIntoProtectedTextingWordsIsStillFixed() {
        XCTAssertEqual(correct("sm", after: "i"), "am")
        XCTAssertEqual(correct("gpt", after: "i"), "got")
        XCTAssertEqual(correct("gpt", after: "just"), "got")
        XCTAssertEqual(correct("gpt", after: "she"), "got")
    }

    func testTextingReadingsOfSmAndGptSurvive() {
        // "love you sm" — nothing before it triggers, so it stands.
        XCTAssertNil(correct("sm", after: "you"))
        XCTAssertNil(correct("sm", after: nil))
        // The model reading: named after determiners, "use", "chat", "ask".
        for previous in ["the", "use", "chat", "ask", "with", "about"] {
            XCTAssertNil(correct("gpt", after: previous), "\"\(previous) gpt\" is the model")
        }
        // "that gpt update" is the model, so "that" is deliberately no trigger.
        XCTAssertNil(correct("gpt", after: "that"))
    }

    func testNeverTouchesAWordCapitalisedMidSentence() {
        // The "Fable" guard: a capital mid-sentence is a name, not a typo.
        XCTAssertNil(correct("Cant", after: "william"))
        XCTAssertNil(correct("Lets", after: "the"))
    }

    func testIgnoresShoutingAndDigits() {
        XCTAssertNil(correct("CANT", after: "i"))
        XCTAssertNil(correct("cant2", after: "i"))
    }

    func testSilentWhenTheEvidenceIsAbsent() {
        // A preceding word that is neither trigger nor blocker proves nothing,
        // so the default is silence rather than a guess.
        XCTAssertNil(correct("cant", after: "yesterday"))
        XCTAssertNil(correct("wont", after: "tomorrow"))
        // And "ill" only ever contracts at a sentence start.
        XCTAssertNil(correct("ill", after: "yesterday"))
    }

    func testWordsOutsideTheTableAreUntouchable() {
        // The absolute rule still governs everything not named in the table.
        for word in ["fable", "witty", "its", "your", "were", "their", "well", "id"] {
            XCTAssertNil(correct(word, after: "the"))
            XCTAssertNil(correct(word, after: "i"))
            XCTAssertNil(correct(word, after: nil))
        }
    }

    // MARK: Tier 0 guard

    func testPluralNounReadingBlocksApostropheRestoration() {
        // "the hows and whys" must survive removing "hows" from the lexicon.
        XCTAssertTrue(ConfusionSetCorrector.isPluralisedNoun(literal: "hows", previousWord: "the"))
        XCTAssertTrue(ConfusionSetCorrector.isPluralisedNoun(literal: "whats", previousWord: "the"))
        XCTAssertFalse(ConfusionSetCorrector.isPluralisedNoun(literal: "hows", previousWord: "she"))
        XCTAssertFalse(ConfusionSetCorrector.isPluralisedNoun(literal: "hows", previousWord: nil))
    }
}

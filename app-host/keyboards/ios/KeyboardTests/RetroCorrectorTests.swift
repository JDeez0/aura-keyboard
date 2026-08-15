import XCTest
@testable import AuraKeyboard

/// Founder request 2026-08-14: read the word that follows and go back and fix
/// the contraction. The `mustNotChange` half is the important half — rewriting
/// a word the user already looked at is worse than never fixing it.
final class RetroCorrectorTests: XCTestCase {

    private func fix(_ previous: String, before: String? = nil, next: String) -> String? {
        RetroCorrector.correction(previousWord: previous, beforePrevious: before, nextWord: next)
    }

    // MARK: Fires

    func testGerundAfterSentenceInitialWereGivesWeAre() {
        XCTAssertEqual(fix("were", next: "going"), "we're")
        XCTAssertEqual(fix("Were", next: "going"), "We're")
        XCTAssertEqual(fix("were", next: "heading"), "we're")
    }

    func testGerundDecidesYoure() {
        XCTAssertEqual(fix("your", before: "hope", next: "going"), "you're")
    }

    /// "its been" is unconditional — a possessive cannot precede "been".
    func testBeenDecidesIts() {
        XCTAssertEqual(fix("its", before: "know", next: "been"), "it's")
    }

    /// Two determiners cannot stack, so a determiner rules the possessive out.
    func testStackedDeterminerDecidesTheyre() {
        XCTAssertEqual(fix("their", before: "think", next: "the"), "they're")
        XCTAssertEqual(fix("their", before: "said", next: "a"), "they're")
    }

    /// Attributive gerunds are why "its"/"their" do NOT use the -ing test:
    /// "its running costs" and "their running shoes" are ordinary possessives.
    /// (LanguageTool rates this pattern medium precision at best.)
    func testAttributiveGerundsAfterPossessivesAreLeftAlone() {
        XCTAssertNil(fix("its", before: "cut", next: "running"))
        XCTAssertNil(fix("its", before: "check", next: "opening"))
        XCTAssertNil(fix("their", before: "wore", next: "running"))
    }

    /// "of your going" is a legitimate noun phrase.
    func testPrepositionBeforeYourBlocksTheGerundRule() {
        for preposition in ["of", "about", "to", "in", "for", "with"] {
            XCTAssertNil(fix("your", before: preposition, next: "going"),
                         "\"\(preposition) your going\" is a noun phrase")
        }
    }

    func testPredicateAdjectiveDecidesYoure() {
        XCTAssertEqual(fix("your", before: "and", next: "welcome"), "you're")
        XCTAssertEqual(fix("your", before: "so", next: "right"), "you're")
    }

    /// Sentence-initial only. "lets you" is a fifth of all occurrences of
    /// "lets" and is the correct third-person verb, and the subject can be any
    /// noun at all, so no blocker list could ever be complete.
    func testBaseVerbDecidesLetsOnlyAtASentenceStart() {
        XCTAssertEqual(fix("lets", next: "go"), "let's")
        XCTAssertEqual(fix("lets", next: "meet"), "let's")
        XCTAssertNil(fix("lets", before: "phone", next: "go"))
        XCTAssertNil(fix("lets", before: "so", next: "go"))
    }

    // MARK: Must not fire — the half that matters

    func testPluralSubjectProvesTheVerbIsCorrect() {
        // "they were going" is correct English and must survive.
        for subject in ["they", "we", "you", "there", "these", "people"] {
            XCTAssertNil(fix("were", before: subject, next: "going"),
                         "\"\(subject) were going\" is correct")
        }
    }

    func testWereOnlyCorrectsAtASentenceStart() {
        // Mid-sentence the subject decides, and we cannot see far enough back.
        XCTAssertNil(fix("were", before: "kids", next: "playing"))
        XCTAssertNil(fix("were", before: "everyone", next: "waiting"))
    }

    func testLetsStaysAVerbAfterAnySubjectAtAll() {
        // Including nouns a blocker list would never have contained.
        for subject in ["it", "that", "which", "he", "she", "who", "phone",
                        "app", "feature", "setting"] {
            XCTAssertNil(fix("lets", before: subject, next: "go"),
                         "\"\(subject) lets go\" is the verb")
        }
    }

    func testPossessivesBeforeOrdinaryNounsAreUntouched() {
        XCTAssertNil(fix("your", before: "in", next: "car"))
        XCTAssertNil(fix("its", before: "on", next: "tail"))
        XCTAssertNil(fix("their", before: "at", next: "house"))
        XCTAssertNil(fix("your", before: "of", next: "house"))
    }

    func testNounsEndingInIngAreNotGerunds() {
        // "your thing" — the -ing test must not fire on these.
        XCTAssertNil(fix("your", before: "hey", next: "thing"))
        XCTAssertFalse(RetroCorrector.isGerund("thing"))
        XCTAssertFalse(RetroCorrector.isGerund("king"))
        XCTAssertTrue(RetroCorrector.isGerund("going"))
    }

    func testNeverRewritesACapitalMidSentence() {
        XCTAssertNil(fix("Your", before: "hey", next: "going"))
    }

    func testWordsOutsideTheTableAreUntouched() {
        for word in ["fable", "witty", "well", "cant", "there"] {
            XCTAssertNil(fix(word, next: "going"))
        }
    }

    // MARK: The edit itself

    func testReplacementPlanCountsTheWholeTail() {
        // Document ends "were going " — 11 characters back to the start of
        // "were" — and is retyped as "we're going ".
        let plan = RetroCorrector.replacementPlan(previousWord: "were",
                                                  nextWord: "going",
                                                  replacement: "we're")
        XCTAssertEqual(plan.deleteCount, 11)
        XCTAssertEqual(plan.insert, "we're going ")
        XCTAssertEqual(plan.deleteCount, "were going ".count)
    }
}

/// "i" is the one single-letter proper noun in English and people type it
/// lower case constantly (founder report 2026-08-14). Changing case is not a
/// spelling correction, so it sits outside the rule protecting real words.
final class AlwaysCapitalizedTests: XCTestCase {

    func testLowerCaseIIsAlwaysFixed() {
        XCTAssertEqual(AlwaysCapitalized.form(of: "i"), "I")
        XCTAssertEqual(AlwaysCapitalized.form(of: "i'm"), "I'm")
        XCTAssertEqual(AlwaysCapitalized.form(of: "i've"), "I've")
        XCTAssertEqual(AlwaysCapitalized.form(of: "i\u{2019}m"), "I\u{2019}m")
    }

    func testAlreadyCorrectFormsAreLeftAlone() {
        XCTAssertNil(AlwaysCapitalized.form(of: "I"))
        XCTAssertNil(AlwaysCapitalized.form(of: "I'm"))
    }

    func testAmbiguousLookalikesAreNotTouched() {
        // "id", "ill" and "ive" are real words or abbreviations in their own
        // right; capitalising them blind would be a different word.
        for word in ["id", "ill", "ive", "im", "in", "is", "it"] {
            XCTAssertNil(AlwaysCapitalized.form(of: word), "\(word) must not be capitalised")
        }
    }

    func testTheCorrectorAppliesIt() {
        let lexicon = Lexicon(entries: [("i", 0), ("in", 1), ("the", 2)].map {
            (word: $0.0, rank: Int32($0.1))
        })
        let decision = TapAwareCorrector.decide(
            literal: "i", taps: nil, keyboard: nil, previousWord: "and",
            lexicon: lexicon, languageModel: UniformLanguageModel())
        guard case .autocorrect(let word) = decision else {
            return XCTFail("expected a capitalisation, got \(decision)")
        }
        XCTAssertEqual(word, "I")
    }
}

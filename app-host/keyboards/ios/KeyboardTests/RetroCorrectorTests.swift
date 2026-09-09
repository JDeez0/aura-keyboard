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

    // MARK: Widened contraction coverage (2026-09-09)
    // The following-word set for the predicate pairs was widened to the
    // everyday complements people actually type after we're/you're/they're/it's —
    // "your here", "their tired", "its done", "Were so happy" (sentence
    // start). Auto-commit so a valid possessive is never silently rewritten.

    func testEverydayPredicativeComplementsFire() {
        for next in ["happy", "sorry", "ready", "tired", "bored", "scared",
                     "glad", "proud", "excited", "hungry", "alone", "done",
                     "gone", "here", "there"] {
            XCTAssertEqual(fix("your", before: "and", next: next), "you're",
                           "'your \(next)' is the error for 'you're \(next)'")
        }
        for next in ["not", "never", "just", "really", "too", "about",
                     "able", "gonna", "probably", "already", "always", "finally",
                     "now", "also", "even"] {
            XCTAssertEqual(fix("your", before: "hope", next: next), "you're",
                           "'your \(next)' / 'you're \(next)'")
        }
        // "so" / "very" are sentence-start-only (were) because "your
        // so-called" / "your very own" are real possessives.
        XCTAssertNil(fix("your", before: "hope", next: "so"))
        XCTAssertNil(fix("your", before: "hope", next: "very"))
    }

    func testWereFiresOnIntensifierAtSentenceStart() {
        // Past-tense "Were" cannot head a bare subject-less fragment, so each
        // of these is the contraction — the widest safe auto-commit for "we're".
        for next in ["so", "very", "really", "too", "gonna", "about",
                     "here", "back", "home", "not", "never", "probably",
                     "happy", "tired", "done", "ready"] {
            XCTAssertEqual(fix("were", next: next), "we're", "'Were \(next)'")
        }
    }

    func testWereIntensifiersNeedSentenceStart() {
        // Mid-sentence the intensifier is ambiguous — "they were so happy"
        // is correct English and must survive.
        for subject in ["they", "we", "people", "you"] {
            for next in ["so", "very", "really", "probably", "happy", "tired"] {
                XCTAssertNil(fix("were", before: subject, next: next),
                             "'\(subject) were \(next)' is correct")
            }
        }
    }

    /// "their here" / "their not" — the common there/they're/their error plus
    /// a determiner that the they're reading decides.
    func testTheirFiresOnHereAndDeterminers() {
        XCTAssertEqual(fix("their", before: "know", next: "here"), "they're")
        XCTAssertEqual(fix("their", before: "said", next: "not"), "they're")
        XCTAssertEqual(fix("their", before: "think", next: "tired"), "they're")
    }

    func testItsFiresOnHereAndFunctionWords() {
        XCTAssertEqual(fix("its", before: "know", next: "here"), "it's")
        XCTAssertEqual(fix("its", before: "know", next: "done"), "it's")
        XCTAssertEqual(fix("its", before: "know", next: "about"), "it's")
    }

    /// The widening must NOT rewrite a genuine possessive. Each follower is a
    /// common NOUN that a possessive can take; only sentence-initial "were"
    /// reaches home/back (via wereSentenceStartFollowers), never your/their/its.
    func testPossessiveCollocationsAreStillUntouched() {
        for next in ["home", "back", "open", "closed", "free", "safe", "next"] {
            XCTAssertNil(fix("your", before: "at", next: next), "'your \(next)' noun")
            XCTAssertNil(fix("your", before: "is", next: next), "'is your \(next)'")
        }
        XCTAssertNil(fix("their", before: "at", next: "home"))
        XCTAssertNil(fix("their", before: "left", next: "back"))
        XCTAssertNil(fix("its", before: "cut", next: "open"))
    }


    /// "id you want" -> "if you want" (founder report 2026-08-25). The
    /// space-press corrector may not touch "id" — it is a real word — so the
    /// following word is the only evidence that can reach it.
    func testFollowerDecidesIdIsIf() {
        XCTAssertEqual(fix("id", before: "see", next: "you"), "if")
        XCTAssertEqual(fix("id", before: "even", next: "that"), "if")
        XCTAssertEqual(fix("id", before: "asking", next: "anyone"), "if")
        XCTAssertEqual(fix("id", before: "know", next: "possible"), "if")
        XCTAssertEqual(fix("id", next: "you"), "if")            // sentence start
        XCTAssertEqual(fix("Id", next: "the"), "If")            // carries case
    }

    /// The other reading of the same token: a dropped apostrophe from "I'd".
    /// Verbs and modal-adverbs follow "I'd" but can never follow "if" or the
    /// noun, so the two id-rules cannot collide.
    func testFollowerDecidesIdIsIWould() {
        XCTAssertEqual(fix("id", before: "said", next: "love"), "I'd")
        XCTAssertEqual(fix("id", before: "but", next: "rather"), "I'd")
        XCTAssertEqual(fix("id", next: "probably"), "I'd")      // sentence start
        XCTAssertEqual(fix("Id", next: "love"), "I'd")          // keeps its capital
    }

    /// "photo id", "my id", "user id" — the noun stays a noun no matter what
    /// follows. Every blocker is also a word "if" cannot follow, so blocking
    /// costs nothing.
    func testIdNounMarkersBlockBothIdRules() {
        for marker in ["photo", "student", "user", "my", "your", "the", "an"] {
            XCTAssertNil(fix("id", before: marker, next: "you"),
                         "\"\(marker) id\" is the noun")
            XCTAssertNil(fix("id", before: marker, next: "love"),
                         "\"\(marker) id\" is the noun")
        }
    }

    /// Followers deliberately excluded from the I'd rule because they are real
    /// "if" continuations: "if, say, ten people", "if just one", "if still
    /// needed". Precision beats reach here.
    func testAmbiguousIdFollowersFireNeitherRule() {
        for follower in ["say", "just", "still", "already", "also", "card"] {
            XCTAssertNil(fix("id", before: "see", next: follower))
        }
    }

    /// "dint knoq" -> "don't know" (founder report 2026-08-26). The noun
    /// reading exists only as "by dint of", so "by" is the whole blocker
    /// list, and a bare verb after "dint" belongs to the auxiliary alone.
    func testDintBeforeAVerbIsDont() {
        XCTAssertEqual(fix("dint", before: "i", next: "know"), "don't")
        XCTAssertEqual(fix("dint", next: "even"), "don't")        // sentence start
        XCTAssertEqual(fix("Dint", next: "care"), "Don't")        // carries case
        XCTAssertNil(fix("dint", before: "by", next: "know"), "by dint of")
        XCTAssertNil(fix("dint", before: "i", next: "of"), "not a follower")
    }

    /// The retro halves of cant/wont: the immediate ConfusionSet entries need
    /// a subject pronoun on the left; these catch "cant believe this" at a
    /// sentence start via the verb that follows.
    func testCantAndWontBeforeAVerb() {
        XCTAssertEqual(fix("cant", next: "believe"), "can't")
        XCTAssertEqual(fix("cant", before: "sorry", next: "make"), "can't")
        XCTAssertEqual(fix("wont", before: "she", next: "stop"), "won't")
        XCTAssertNil(fix("cant", before: "political", next: "really"), "the noun")
        XCTAssertNil(fix("wont", before: "his", next: "never"), "the habit noun")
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

    // MARK: Where the sentence starts

    /// The bug that made the two sentence-initial rules unreachable in practice
    /// (founder report 2026-08-14): a terminator has to reset the left context,
    /// or "Hi. Were going" reports "Hi" as the word before "Were".
    func testATerminatorStartsANewSentence() {
        for text in ["Hi. Were going", "ok! Were going", "really? Were going",
                     "first line\nWere going"] {
            let ctx = RetroCorrector.context(before: text)
            XCTAssertNil(ctx?.beforePrevious, "\(text) starts a sentence at Were")
            XCTAssertEqual(fix(ctx?.previous ?? "", before: ctx?.beforePrevious,
                               next: ctx?.thisWord ?? ""), "We're",
                           "\(text) must correct")
        }
    }

    /// Typing test phrases back to back in one field is exactly how this gets
    /// tried, and without a terminator the left context is real.
    func testNoTerminatorMeansTheLeftContextStillCounts() {
        let ctx = RetroCorrector.context(before: "they were going")
        XCTAssertEqual(ctx?.beforePrevious, "they")
        XCTAssertNil(fix("were", before: "they", next: "going"))
    }

    func testContextNeedsTwoWordsInThisSentence() {
        XCTAssertNil(RetroCorrector.context(before: "going"))
        XCTAssertNil(RetroCorrector.context(before: "all done. going"))
        XCTAssertNil(RetroCorrector.context(before: ""))
    }

    func testContextReadsTheLastThreeWords() {
        let ctx = RetroCorrector.context(before: "i hope your going")
        XCTAssertEqual(ctx?.beforePrevious, "hope")
        XCTAssertEqual(ctx?.previous, "your")
        XCTAssertEqual(ctx?.thisWord, "going")
    }

    func testApostrophesStayInsideWords() {
        let ctx = RetroCorrector.context(before: "it's lets go")
        XCTAssertEqual(ctx?.beforePrevious, "it's")
    }

    /// Sentence-initial "Lets go" after a full stop — the other half of the
    /// same report.
    func testLetsCorrectsAfterATerminator() {
        let ctx = RetroCorrector.context(before: "sounds good. Lets go")
        XCTAssertNil(ctx?.beforePrevious)
        XCTAssertEqual(fix(ctx!.previous, before: ctx!.beforePrevious,
                           next: ctx!.thisWord), "Let's")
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
        // right; capitalising them blind would be a different word. "im" and
        // "ive" reach "I'm"/"I've" through apostrophe restoration instead.
        for word in ["id", "ill", "ive", "im", "in", "is", "it"] {
            XCTAssertNil(AlwaysCapitalized.form(of: word), "\(word) must not be capitalised")
        }
    }

    func testCalendarAndDeviceNames() {
        XCTAssertEqual(AlwaysCapitalized.form(of: "monday"), "Monday")
        XCTAssertEqual(AlwaysCapitalized.form(of: "sunday"), "Sunday")
        XCTAssertEqual(AlwaysCapitalized.form(of: "february"), "February")
        XCTAssertEqual(AlwaysCapitalized.form(of: "iphone"), "iPhone")
        XCTAssertEqual(AlwaysCapitalized.form(of: "youtube"), "YouTube")
        XCTAssertEqual(AlwaysCapitalized.form(of: "ios"), "iOS")
        XCTAssertNil(AlwaysCapitalized.form(of: "Monday"))
    }

    /// The entry bar is ambiguity, not frequency. Each of these has an ordinary
    /// lower-case meaning, so capitalising it would change the word.
    func testWordsWithAnOrdinaryMeaningAreExcluded() {
        for word in ["march", "may", "august", "polish", "turkey", "china",
                     "apple", "google", "will", "mark", "bill"] {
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

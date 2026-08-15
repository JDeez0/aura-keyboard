//
//  AutocorrectTests.swift
//  KeyboardTests
//
//  UIKit-free, so this runs on Linux via `scripts/swift_test.sh` (Package.swift's
//  AuraKeyboardTests target) as well as in Xcode on a Mac.
//

import XCTest
// The module name must match the Xcode target that compiles the keyboard
// sources. See README.md → "Adding the targets in Xcode".
@testable import AuraKeyboard

final class AutocorrectTests: XCTestCase {

    // MARK: Fixtures

    /// A tiny hand-built lexicon so the assertions do not depend on the shipped
    /// word list.
    private func makeLexicon() -> Lexicon {
        Lexicon(entries: [
            ("the", 0), ("that", 1), ("this", 2), ("there", 3), ("their", 4),
            ("they", 5), ("them", 6), ("then", 7), ("these", 8),
            ("hello", 20), ("help", 21), ("held", 22), ("hell", 500),
            ("world", 30), ("word", 31), ("work", 32), ("worse", 33),
            ("never", 40), ("nerve", 900),
            ("listen", 50), ("listed", 800),
            ("about", 60), ("above", 61),
        ])
    }

    private func makeEngine() -> LexiconSuggestionEngine {
        LexiconSuggestionEngine(lexicon: makeLexicon())
    }

    // MARK: Lexicon

    func testLexiconLookup() {
        let lexicon = makeLexicon()
        XCTAssertTrue(lexicon.contains("hello"))
        XCTAssertTrue(lexicon.contains("HELLO"))
        XCTAssertFalse(lexicon.contains("hellooo"))
        XCTAssertEqual(lexicon.rank(of: "the"), 0)
    }

    func testLexiconDeduplicates() {
        let lexicon = Lexicon(entries: [("cat", 1), ("cat", 2), ("dog", 3)])
        XCTAssertEqual(lexicon.count, 2)
    }

    func testCompletionsAreRankOrdered() {
        let completions = makeLexicon().completions(prefix: "the", limit: 3)
        XCTAssertEqual(completions.first, "the")
        XCTAssertTrue(completions.contains("them") || completions.contains("there"))
        XCTAssertLessThanOrEqual(completions.count, 3)
    }

    func testCompletionsOnUnknownPrefixAreEmpty() {
        XCTAssertTrue(makeLexicon().completions(prefix: "zzz", limit: 3).isEmpty)
    }

    func testEmptyLexiconIsSafe() {
        let engine = LexiconSuggestionEngine(lexicon: Lexicon(entries: []))
        XCTAssertNil(engine.autocorrection(for: "helo"))
        XCTAssertEqual(engine.suggestions(forPartialWord: "helo",
                                          precedingText: "helo",
                                          limit: 3).count, 1,
                       "the literal must still be offered")
    }

    // MARK: Edit distance

    func testEditDistanceBasics() {
        func distance(_ a: String, _ b: String, cutoff: Int = 3) -> Int {
            EditDistance.damerauLevenshtein(Array(a), Array(b), cutoff: cutoff)
        }
        XCTAssertEqual(distance("cat", "cat"), 0)
        XCTAssertEqual(distance("cat", "cot"), 1)          // substitution
        XCTAssertEqual(distance("cat", "cats"), 1)         // insertion
        XCTAssertEqual(distance("cats", "cat"), 1)         // deletion
        XCTAssertEqual(distance("cat", "act"), 1)          // transposition
        XCTAssertEqual(distance("teh", "the"), 1)
    }

    func testEditDistanceHonoursCutoff() {
        let distance = EditDistance.damerauLevenshtein(Array("abcdef"), Array("uvwxyz"), cutoff: 2)
        XCTAssertEqual(distance, 3, "should bail out at cutoff + 1")
    }

    func testEditDistanceEmptyStrings() {
        XCTAssertEqual(EditDistance.damerauLevenshtein([], Array("abc"), cutoff: 5), 3)
        XCTAssertEqual(EditDistance.damerauLevenshtein(Array("abc"), [], cutoff: 5), 3)
        XCTAssertEqual(EditDistance.damerauLevenshtein([], [], cutoff: 5), 0)
    }

    // MARK: Adjacency

    func testQWERTYAdjacency() {
        XCTAssertTrue(QWERTYAdjacency.areAdjacent("q", "w"))
        XCTAssertTrue(QWERTYAdjacency.areAdjacent("a", "s"))
        XCTAssertFalse(QWERTYAdjacency.areAdjacent("q", "p"))
    }

    // MARK: Autocorrect policy

    func testCorrectsAnObviousTypo() {
        let engine = makeEngine()
        let correction = engine.autocorrection(for: "helo")
        XCTAssertEqual(correction?.text, "hello")
        XCTAssertEqual(correction?.isDefault, true)
    }

    func testDoesNotCorrectShortWords() {
        // "im", "ur", "hes" — correcting these is where autocorrect earns its
        // reputation. Below the minimum length we never fire.
        let engine = makeEngine()
        XCTAssertNil(engine.autocorrection(for: "hel"))
        XCTAssertNil(engine.autocorrection(for: "th"))
    }

    func testDoesNotCorrectAWordThatIsAlreadyCommon() {
        let engine = makeEngine()
        XCTAssertNil(engine.autocorrection(for: "there"),
                     "a common real word must never be swapped")
    }

    func testCorrectsARareRealWordOnlyWithALargeRankAdvantage() {
        let engine = makeEngine()
        // "listed" (rank 800) is one edit from "listen" (rank 50) — a rank gap
        // well over `rankAdvantageRequired`, so it corrects.
        XCTAssertEqual(engine.autocorrection(for: "listed")?.text, "listen")
        // "never" (rank 40) has no better-ranked neighbour, so it is left alone.
        XCTAssertNil(engine.autocorrection(for: "never"))
    }

    func testTwoEditsApartIsNotACorrectionForShortWords() {
        // "nerve" and "never" are two edits apart (v-e-r vs r-v-e is not a
        // single adjacent transposition), so a five-letter word does not reach.
        let engine = makeEngine()
        XCTAssertNil(engine.autocorrection(for: "nerve"))
    }

    func testCorrectsARareWordWhenTheCandidateIsFarMoreCommon() {
        // "hell" (rank 500) → "hello" (rank 20): one edit, 480 ranks better.
        // Documented deliberately — this is the class of correction to watch in
        // beta, because the "right" answer depends on the user, not the corpus.
        let engine = makeEngine()
        XCTAssertNotNil(engine.autocorrection(for: "hell"))
    }

    func testDoesNotCorrectNonAlphabeticInput() {
        let engine = makeEngine()
        XCTAssertNil(engine.autocorrection(for: "he11o"))
        XCTAssertNil(engine.autocorrection(for: "1234"))
    }

    func testRememberedWordsAreNeverCorrectedAgain() {
        let engine = makeEngine()
        XCTAssertNotNil(engine.autocorrection(for: "helo"))
        engine.rememberUserChoice("helo")
        XCTAssertNil(engine.autocorrection(for: "helo"))
    }

    func testClearSessionStateForgetsUserWords() {
        let engine = makeEngine()
        engine.rememberUserChoice("helo")
        engine.clearSessionState()
        XCTAssertNotNil(engine.autocorrection(for: "helo"))
    }

    /// Focus moving to another field is a new field's worth of user decisions,
    /// but it is not a reason to throw away the OS's text replacements — nothing
    /// re-requests those until the keyboard next appears, so clearing them on a
    /// field change would silently kill "omw" for the rest of the session.
    func testClearFieldSessionStateKeepsTheSystemLexicon() {
        let engine = makeEngine()
        engine.setSupplementaryEntries([(userInput: "omw", documentText: "On my way!")])
        engine.rememberUserChoice("helo")

        engine.clearFieldSessionState()

        XCTAssertNotNil(engine.autocorrection(for: "helo"), "field rejections must not survive")
        XCTAssertEqual(engine.suggestions(forPartialWord: "omw", precedingText: "omw", limit: 3)
                        .first(where: { $0.isDefault })?.text,
                       "On my way!",
                       "the system lexicon is not field state")

        // Dismissal still drops everything.
        engine.clearSessionState()
        XCTAssertNil(engine.suggestions(forPartialWord: "omw", precedingText: "omw", limit: 3)
                        .first(where: { $0.isDefault }))
    }

    // MARK: Suggestion bar contract

    func testLiteralIsAlwaysTheFirstSuggestion() {
        let engine = makeEngine()
        let suggestions = engine.suggestions(forPartialWord: "helo",
                                             precedingText: "say helo",
                                             limit: 3)
        XCTAssertEqual(suggestions.first?.kind, .literal)
        XCTAssertEqual(suggestions.first?.text, "helo")
    }

    func testSuggestionsRespectTheLimit() {
        let engine = makeEngine()
        let suggestions = engine.suggestions(forPartialWord: "the",
                                             precedingText: "the",
                                             limit: 3)
        XCTAssertLessThanOrEqual(suggestions.count, 3)
    }

    func testNoSuggestionsForAnEmptyWord() {
        let engine = makeEngine()
        XCTAssertTrue(engine.suggestions(forPartialWord: "", precedingText: "", limit: 3).isEmpty)
    }

    func testTextReplacementsWinTheDefaultSlot() {
        let engine = makeEngine()
        engine.setSupplementaryEntries([(userInput: "omw", documentText: "On my way!")])
        let suggestions = engine.suggestions(forPartialWord: "omw", precedingText: "omw", limit: 3)
        XCTAssertEqual(suggestions.first(where: { $0.isDefault })?.text, "On my way!")
    }

    // MARK: Case matching

    func testCaseMatching() {
        XCTAssertEqual(LexiconSuggestionEngine.matchCase(of: "helo", to: "hello"), "hello")
        XCTAssertEqual(LexiconSuggestionEngine.matchCase(of: "Helo", to: "hello"), "Hello")
        XCTAssertEqual(LexiconSuggestionEngine.matchCase(of: "HELO", to: "hello"), "HELLO")
        XCTAssertEqual(LexiconSuggestionEngine.matchCase(of: "", to: "hello"), "hello")
    }

    // MARK: Word boundaries

    func testCurrentWord() {
        XCTAssertEqual(TextEditing.currentWord(before: "hello wor"), "wor")
        XCTAssertEqual(TextEditing.currentWord(before: "hello "), "")
        XCTAssertEqual(TextEditing.currentWord(before: ""), "")
        XCTAssertEqual(TextEditing.currentWord(before: "don't"), "don't")
        XCTAssertEqual(TextEditing.currentWord(before: "well-known"), "well-known")
        XCTAssertEqual(TextEditing.currentWord(before: "end."), "")
        XCTAssertEqual(TextEditing.currentWord(before: "line1\nline2"), "line2")
    }

    func testReplacementPlan() {
        let plan = TextEditing.replacementPlan(precedingText: "say helo", replacement: "hello")
        XCTAssertEqual(plan.deleteCount, 4)
        XCTAssertEqual(plan.insert, "hello")
    }

    func testReplacementPlanOnBoundaryDeletesNothing() {
        let plan = TextEditing.replacementPlan(precedingText: "say ", replacement: "hello")
        XCTAssertEqual(plan.deleteCount, 0)
    }

    func testCommitCharacters() {
        XCTAssertTrue(TextEditing.commitsAutocorrection(" "))
        XCTAssertTrue(TextEditing.commitsAutocorrection("."))
        XCTAssertTrue(TextEditing.commitsAutocorrection("\n"))
        XCTAssertFalse(TextEditing.commitsAutocorrection("a"))
    }

    func testRevertPlanDeletesTheCorrectionAndTheTriggeringSpace() {
        // "im" -> "I'm" committed by a space: 3 characters for the correction
        // plus 1 for the space that isn't part of either word.
        let plan = TextEditing.revertPlan(literal: "im", corrected: "I'm")
        XCTAssertEqual(plan.deleteCount, 4)
        XCTAssertEqual(plan.insert, "im")
    }

    func testRevertPlanWhenCorrectedIsShorterThanLiteral() {
        // A typo with an extra letter corrected down to something shorter.
        let plan = TextEditing.revertPlan(literal: "helllo", corrected: "hello")
        XCTAssertEqual(plan.deleteCount, 6)
        XCTAssertEqual(plan.insert, "helllo")
    }

    // MARK: Loader

    func testLoaderSkipsCommentsAndBlanks() {
        let lexicon = LexiconLoader.parse("""
        # a comment
        the

        that
        """)
        XCTAssertEqual(lexicon.count, 2)
        XCTAssertTrue(lexicon.contains("the"))
        XCTAssertTrue(lexicon.contains("that"))
    }

    func testLoaderUsesLineOrderAsImplicitRank() {
        let lexicon = LexiconLoader.parse("alpha\nbeta\ngamma")
        XCTAssertEqual(lexicon.rank(of: "alpha"), 0)
        XCTAssertEqual(lexicon.rank(of: "beta"), 1)
        XCTAssertEqual(lexicon.rank(of: "gamma"), 2)
    }

    func testLoaderReadsExplicitRanks() {
        let lexicon = LexiconLoader.parse("alpha\t900\nbeta\t5")
        XCTAssertEqual(lexicon.rank(of: "alpha"), 900)
        XCTAssertEqual(lexicon.rank(of: "beta"), 5)
    }
}

/// "placing a period after a word should activate autocorrect the same way
/// putting a space does ... or a comma or question mark" — founder, 2026-08-14.
final class PunctuationCommitsWordTests: XCTestCase {

    func testSentenceAndClauseEndingMarksCommit() {
        for mark in [".", ",", "!", "?", ";", ":"] {
            XCTAssertTrue(TextEditing.commitsPendingWord(mark), "\(mark) should commit")
        }
    }

    /// These live INSIDE a word or open a new one, so the word before them is
    /// not finished. The apostrophe and hyphen are not even word boundaries.
    func testIntraWordAndOpeningMarksDoNotCommit() {
        for mark in ["'", "\u{2019}", "-", "(", "[", "\"", "@", "/", "#", " ", ""] {
            XCTAssertFalse(TextEditing.commitsPendingWord(mark), "\(mark) must not commit")
        }
    }

    func testOnlySingleCharactersCommit() {
        XCTAssertFalse(TextEditing.commitsPendingWord("..."))
        XCTAssertFalse(TextEditing.commitsPendingWord(". "))
    }

    /// The mark is inserted after the commit, so the word it closes is the one
    /// the corrector sees — a period does not become part of the word.
    func testAWordIsStillReadableRightBeforeTheMark() {
        XCTAssertEqual(TextEditing.currentWord(before: "hello wrold"), "wrold")
        XCTAssertEqual(TextEditing.currentWord(before: "hello wrold."), "")
    }
}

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

    func testGerundDecidesTheOtherContractions() {
        XCTAssertEqual(fix("your", before: "hope", next: "going"), "you're")
        XCTAssertEqual(fix("its", before: "know", next: "raining"), "it's")
        XCTAssertEqual(fix("their", before: "think", next: "coming"), "they're")
    }

    func testPredicateAdjectiveDecidesYoure() {
        XCTAssertEqual(fix("your", before: "and", next: "welcome"), "you're")
        XCTAssertEqual(fix("your", before: "so", next: "right"), "you're")
    }

    func testBaseVerbDecidesLets() {
        XCTAssertEqual(fix("lets", before: "so", next: "go"), "let's")
        XCTAssertEqual(fix("lets", next: "meet"), "let's")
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

    func testLetsStaysAVerbAfterAThirdPersonSubject() {
        for subject in ["it", "that", "which", "he", "she", "who"] {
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
        // "your thing", "its ceiling" — the -ing test must not fire on these.
        XCTAssertNil(fix("your", before: "of", next: "thing"))
        XCTAssertNil(fix("its", before: "of", next: "ceiling"))
        XCTAssertNil(fix("their", before: "of", next: "building"))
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

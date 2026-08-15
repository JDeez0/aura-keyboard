//
//  LexiconCoverageTests.swift
//  AuraKeyboardTests
//
//  Against the REAL shipped lexicon. A word missing from it is not merely
//  unknown to the keyboard — it is treated as a TYPO, and if a near neighbour
//  exists the corrector will "fix" it. So lexicon coverage is not a data
//  question, it is a correctness question, and it belongs in tests.
//
//  These pin the 2026-08-15 pass (scripts/extend_lexicon_american.py). Before
//  it, the shipped lexicon was SymSpell's British-leaning 82k list and the
//  user is American, so every one of the words below was silently rewritten:
//
//      ok -> on          theater -> "the after"     favorites -> favourite
//      tv -> to          catalog -> "cat log"       traveled  -> "tray led"
//      uk -> up          offense -> "off else"      centered  -> "cent red"
//      oh -> of          airplane -> "air lane"     counseling-> "count selling"
//      mr / ms -> me     afterward -> "after ward"  rumor     -> ruler
//      dr -> de          mom -> more                armor     -> armed
//
//  The split-word failures ("cat log") are second-order: an out-of-vocabulary
//  token with no single-word neighbour is exactly what SplitWordCorrector is
//  built to attack, so a missing spelling does not merely go uncorrected, it
//  gets torn in half.
//

import XCTest
@testable import AuraKeyboard

final class LexiconCoverageTests: XCTestCase {

    private static var cached: (lexicon: Lexicon, lm: ContextLanguageModel)?

    private func realData() throws -> (lexicon: Lexicon, lm: ContextLanguageModel) {
        if let cached = Self.cached { return cached }
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let lex = try String(contentsOf: dir.appendingPathComponent("lexicon-en.txt"), encoding: .utf8)
        let uni = try String(contentsOf: dir.appendingPathComponent("unigram-en.txt"), encoding: .utf8)
        let big = try String(contentsOf: dir.appendingPathComponent("bigram-en.txt"), encoding: .utf8)
        let lexicon = LexiconLoader.parse(lex)
        let base = LanguageModelLoader.parse(unigram: uni, bigram: big)
        let loaded: (lexicon: Lexicon, lm: ContextLanguageModel) =
            (lexicon, LexiconBackedLanguageModel(base: base, lexicon: lexicon))
        Self.cached = loaded
        return loaded
    }

    /// What the engine actually does with a typed word, in context.
    private func result(_ literal: String, after previous: String? = nil) throws -> String {
        let (lexicon, lm) = try realData()
        switch TapAwareCorrector.decide(literal: literal, taps: nil, keyboard: nil,
                                        previousWord: previous, lexicon: lexicon,
                                        languageModel: lm) {
        case .autocorrect(let word): return word
        case .suggest, .leaveLiteral: return literal
        }
    }

    /// Left alone in isolation AND after a determiner — "after the" is where
    /// several of these used to break even when the bare form survived
    /// ("mom" -> "more", "colors" -> "covers", "humor" -> "human").
    private func assertUntouched(_ words: [String],
                                 file: StaticString = #filePath, line: UInt = #line) throws {
        let (lexicon, _) = try realData()
        for word in words {
            XCTAssertNotNil(lexicon.rank(of: word), "\(word) missing from the lexicon",
                            file: file, line: line)
            XCTAssertEqual(try result(word), word, "\(word) was rewritten", file: file, line: line)
            XCTAssertEqual(try result(word, after: "the"), word,
                           "\(word) was rewritten after 'the'", file: file, line: line)
        }
    }

    // MARK: Everyday words that were being destroyed

    func testEverydayInformalWordsSurvive() throws {
        try assertUntouched(["ok", "tv", "uk", "usa", "oh", "ha", "um", "mom",
                             "math", "mr", "ms", "dr", "vs"])
    }

    func testAmericanOrEndingsSurvive() throws {
        try assertUntouched(["color", "colors", "colored", "favorite", "favorites",
                             "humor", "labor", "neighbor", "neighbors", "harbor",
                             "honor", "honored", "behavior", "flavor", "rumor",
                             "armor", "vapor", "endeavor", "savior", "splendor",
                             "odor", "valor"])
    }

    func testAmericanErEndingsSurvive() throws {
        try assertUntouched(["center", "centers", "centered", "theater", "theaters",
                             "liter", "meter", "fiber", "fibers", "somber"])
    }

    func testAmericanSingleLSpellingsSurvive() throws {
        try assertUntouched(["traveled", "traveling", "traveler", "canceled",
                             "canceling", "modeling", "labeled", "counseling",
                             "fueled", "signaling"])
    }

    func testAmericanIzeAndMiscSpellingsSurvive() throws {
        try assertUntouched(["analyze", "analyzed", "organize", "realize",
                             "catalog", "dialog", "offense", "defense",
                             "aluminum", "airplane", "afterward", "gray"])
    }

    // MARK: The guards that keep the additions from doing harm

    /// SCOWL is case-bearing, and title-case-only entries are surnames, places
    /// and chemical symbols. Adding one makes it a correction TARGET — a real
    /// typo could be "corrected" into somebody's name — so `read_scowl` rejects
    /// them. `beyer` is the one that actually got through on the first run.
    func testSurnamesAndChemicalSymbolsWereNotAdded() throws {
        let (lexicon, _) = try realData()
        for word in ["beyer", "le", "di", "si", "na", "au"] {
            XCTAssertNil(lexicon.rank(of: word),
                         "\(word) is title-case-only in SCOWL and must not be a lexicon word")
        }
    }

    /// The regression the first run DID ship, caught here: `apostropheRestoration`
    /// only fires while the apostrophe-less spelling is not itself a word, so
    /// adding SCOWL's plurals "hes" and "shes" silently killed "he's" and
    /// "she's". Every stripped contraction form is now reserved.
    func testContractionRestorationSpellingsWereNotClaimed() throws {
        let (lexicon, _) = try realData()
        for stripped in ["hes", "shes", "im", "ive", "youre", "dont", "theyre", "wont"] {
            if lexicon.apostropheRestoration(of: stripped) != nil {
                XCTAssertNil(lexicon.rank(of: stripped),
                             "\(stripped) became a word and broke its contraction restoration")
            }
        }
        XCTAssertEqual(try result("hes"), "he's")
        XCTAssertEqual(try result("shes"), "she's")
    }

    /// And the other direction — 526 new words are 526 new competitors, so
    /// ordinary typos must still be corrected.
    func testOrdinaryTyposStillCorrect() throws {
        let expected = [("teh", "the"), ("recieve", "receive"), ("seperate", "separate"),
                        ("occured", "occurred"), ("beleive", "believe"),
                        ("tommorow", "tomorrow"), ("untill", "until"),
                        ("freind", "friend"), ("becuase", "because"),
                        ("acheive", "achieve"), ("goign", "going"), ("taht", "that"),
                        ("adn", "and"), ("jsut", "just"), ("woudl", "would"),
                        ("thsi", "this"), ("yku", "you"), ("tiday", "today")]
        for (typo, fixed) in expected {
            XCTAssertEqual(try result(typo), fixed, "\(typo) no longer corrects")
        }
    }
}

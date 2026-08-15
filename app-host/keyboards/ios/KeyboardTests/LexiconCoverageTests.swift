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
                             "math", "mr", "ms", "dr", "vs", "def", "lol", "omg",
                             "idk", "yeah", "nah", "hey"])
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

    // MARK: Proper nouns (founder, 2026-08-15: "capitalize all common proper nouns")

    func testCommonProperNounsAreCapitalised() throws {
        let expected = [("america", "America"), ("american", "American"),
                        ("england", "England"), ("english", "English"),
                        ("france", "France"), ("german", "German"),
                        ("london", "London"), ("europe", "Europe"),
                        ("india", "India"), ("canada", "Canada"),
                        ("mexico", "Mexico"), ("japanese", "Japanese"),
                        ("california", "California"), ("chicago", "Chicago"),
                        ("james", "James"), ("william", "William"),
                        ("christian", "Christian"), ("jewish", "Jewish"),
                        ("monday", "Monday"), ("iphone", "iPhone")]
        for (typed, capitalised) in expected {
            XCTAssertEqual(try result(typed), capitalised, "\(typed) was not capitalised")
        }
    }

    /// The entry bar is AMBIGUITY, not frequency. Every word here is also an
    /// ordinary English word, so capitalising it would turn a word the user
    /// meant into one they did not — the exact thing the absolute rule forbids.
    /// SCOWL attests all of them in lower case, which is how the generator
    /// rejects them without being told.
    func testWordsThatAreAlsoOrdinaryWordsAreNeverCapitalised() throws {
        for word in ["march", "may", "august", "turkey", "china", "polish",
                     "apple", "google", "will", "mark", "bill", "rose", "grace",
                     "hope", "summer", "amber", "jasmine", "violet", "lily",
                     "daisy", "frank", "nice", "mobile", "reading", "phoenix",
                     "ruby", "art", "dawn", "rich", "sandy", "randy"] {
            XCTAssertEqual(try result(word), word,
                           "\(word) is an ordinary word and must not be capitalised")
        }
    }

    /// Internal-capital names are not expressible in SCOWL's casing, so the
    /// hand-written list has to win over the generated one — otherwise "iphone"
    /// becomes "Iphone".
    func testInternalCapitalBrandsBeatTheGeneratedList() throws {
        XCTAssertEqual(try result("iphone"), "iPhone")
        XCTAssertEqual(try result("ipad"), "iPad")
        XCTAssertEqual(try result("ebay"), "eBay")
        XCTAssertEqual(try result("youtube"), "YouTube")
    }

    // MARK: Two-letter tokens are almost all traps

    /// A self-inflicted regression, found by the founder within a day: "it's
    /// crazy ti code" would not correct, because the 2026-08-15 lexicon pass
    /// added `ti` — SCOWL attests the musical note — and a word in the lexicon
    /// is protected by the absolute rule.
    ///
    /// About ninety two-letter entries went in, and nearly every one is a single
    /// edit from a very common word, so each silently switched off the
    /// correction of a real typo. The test that separates the keepers is not "is
    /// it a word", which SCOWL already answered yes to for all of them, but
    /// whether the string is more often INTENDED than mistyped.
    func testTwoLetterTyposStillCorrect() throws {
        let cases = [("ti", "crazy", "to"), ("ta", "go", "to"),
                     ("ne", "i", "be"), ("se", "i", "see")]
        for (typo, previous, _) in cases {
            let (lexicon, _) = try realData()
            XCTAssertNil(lexicon.rank(of: typo),
                         "\(typo) is in the lexicon, so the absolute rule protects it from correction")
            XCTAssertNotEqual(try result(typo, after: previous), typo,
                              "\(typo) after \(previous) was left alone")
        }
    }

    /// The ten that earn their place: more often typed on purpose than by
    /// accident. Units (kg, cm, ft) are real words and are deliberately absent —
    /// they are rare in messages, and `ft` blocking `it` costs more than it earns.
    func testTheTwoLetterWordsWorthKeepingAreKept() throws {
        try assertUntouched(["ok", "tv", "uk", "oh", "ha", "um", "mr", "ms", "dr", "vs"])
        let (lexicon, _) = try realData()
        for unit in ["kg", "cm", "ml", "mg", "ft", "lb"] {
            XCTAssertNil(lexicon.rank(of: unit),
                         "\(unit) is a trap: rare in messages, one edit from something common")
        }
    }

    // MARK: Slurs are neither protected nor reachable

    /// "kike" typed for "like" — k and l are adjacent — was left standing,
    /// because the word was in the lexicon and the absolute rule protects a real
    /// word from correction. The keyboard was silently leaving a slur in
    /// someone's message (founder report, 2026-08-15).
    func testSlursCorrectAwayRatherThanStanding() throws {
        let (lexicon, _) = try realData()
        // "kike" -> "like" is the founder's exact case and is pinned exactly.
        XCTAssertNil(lexicon.rank(of: "kike"))
        XCTAssertEqual(try result("kike"), "like")

        // For the rest the requirement is weaker and more honest: they must not
        // survive, and what replaces them must be ordinary. Asserting a specific
        // target would pin a ranking that is allowed to move — "gook" lands on
        // "took" rather than "look", and both are fine answers.
        for slur in ["gook", "chink", "coon", "wop"] {
            XCTAssertNil(lexicon.rank(of: slur),
                         "\(slur) is in the lexicon, so the absolute rule protects it")
            let corrected = try result(slur)
            XCTAssertNotEqual(corrected, slur, "\(slur) was left standing in the message")
            XCTAssertNotNil(lexicon.rank(of: corrected.lowercased()),
                            "\(slur) became \(corrected), which is not a word")
        }
    }

    /// The other direction, which is worse: a garbled word must never RESOLVE to
    /// a slur. Out-of-vocabulary means unreachable as a target.
    func testNoTypoCanBeCorrectedIntoASlur() throws {
        let (lexicon, _) = try realData()
        for slur in ["kike", "gook", "chink", "coon", "wop", "fag", "spic", "retard"] {
            XCTAssertNil(lexicon.rank(of: slur), "\(slur) is reachable as a correction target")
        }
        // A garbled neighbour of several of them lands somewhere ordinary.
        for typo in ["lok", "goood", "thinl"] {
            let out = try result(typo).lowercased()
            XCTAssertFalse(["gook", "chink", "kike"].contains(out), "\(typo) resolved to \(out)")
        }
    }

    /// Not a profanity filter. Ordinary swearing is what people mean, and
    /// correcting it away would be the keyboard editing someone's voice.
    func testOrdinarySwearingIsUntouched() throws {
        try assertUntouched(["damn", "hell", "crap"])
    }

    // MARK: A capital mid-sentence is a name

    /// The valid-word rule only ever protected words in the LEXICON, so the
    /// names of the people someone actually texts were corrected as freely as a
    /// typo. That is the real lesson of "Fable" -> "table", which the blanket
    /// rule only caught by accident: what made it wrong to touch was the
    /// capital, not the dictionary.
    func testCapitalisedNamesMidSentenceAreLeftAlone() throws {
        for name in ["Deen", "Priya", "Ngozi", "Sarai", "Bex", "Kaya"] {
            XCTAssertEqual(try result(name, after: "with"), name,
                           "\(name) was corrected — a capital mid-sentence is a name")
        }
    }

    /// But a capital at the START of a sentence carries no such signal: it is
    /// just how sentences begin, so an ordinary typo there must still correct.
    func testACapitalAtTheStartOfASentenceStillCorrects() throws {
        XCTAssertEqual(try result("Teh"), "The")
        XCTAssertEqual(try result("Recieve"), "Receive")
    }

    // MARK: A letter typed where the space was meant

    /// "keyboardnon" for "keyboard on" (founder report, 2026-08-15). N sits
    /// directly above the space bar, so a space landing on it is one of the most
    /// likely slips on the keyboard — and the correct reading was being thrown
    /// away by the three-letter floor, because "on" is two letters. What was
    /// left, "keyboard non", is two real words and so looked entirely fine.
    func testALetterTypedWhereTheSpaceWasMeant() throws {
        XCTAssertEqual(try result("keyboardnon"), "keyboard on")
    }

    /// The plain missed space, with a very common two-letter second half.
    func testAMissedSpaceBeforeAShortCommonWord() throws {
        XCTAssertEqual(try result("goingto"), "going to")
    }

    /// The three-letter floor still does its job: a split is only believed when
    /// a short half is one of the most common words in the language, so an
    /// obscure two-letter entry cannot manufacture one.
    func testObscureTwoLetterHalvesStillCannotSplitAWord() throws {
        for word in ["genes", "cargo", "banal", "cameo", "video"] {
            XCTAssertEqual(try result(word), word, "\(word) was split apart")
        }
    }
}

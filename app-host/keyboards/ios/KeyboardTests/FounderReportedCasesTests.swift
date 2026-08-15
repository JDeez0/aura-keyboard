import XCTest
@testable import AuraKeyboard

/// End-to-end against the REAL shipped lexicon and language model — not
/// fixtures. Every case here is something the founder actually reported typing
/// on the device, and the point of the file is that unit tests passing against
/// hand-made data proves nothing about the tables we ship.
final class FounderReportedCasesTests: XCTestCase {

    /// Loaded once: parsing an 82k lexicon plus 70k n-grams per test made this
    /// file take 26 seconds on its own.
    private static var cached: (lexicon: Lexicon, lm: ContextLanguageModel)?

    private func realData() throws -> (lexicon: Lexicon, lm: ContextLanguageModel) {
        if let cached = Self.cached { return cached }
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // KeyboardTests
            .deletingLastPathComponent()   // ios
        let lex = try String(contentsOf: dir.appendingPathComponent("lexicon-en.txt"), encoding: .utf8)
        let uni = try String(contentsOf: dir.appendingPathComponent("unigram-en.txt"), encoding: .utf8)
        let big = try String(contentsOf: dir.appendingPathComponent("bigram-en.txt"), encoding: .utf8)
        let lexicon = LexiconLoader.parse(lex)
        let base = LanguageModelLoader.parse(unigram: uni, bigram: big)
        // Matches what the controller ships: rank-backed, so the 72k lexicon
        // words absent from the 10k unigram table are reachable.
        let loaded: (lexicon: Lexicon, lm: ContextLanguageModel) =
            (lexicon, LexiconBackedLanguageModel(base: base, lexicon: lexicon))
        Self.cached = loaded
        return loaded
    }

    private func decide(_ literal: String, after previous: String? = nil) throws -> CorrectionDecision {
        let (lexicon, lm) = try realData()
        return TapAwareCorrector.decide(literal: literal, taps: nil, keyboard: nil,
                                        previousWord: previous, lexicon: lexicon,
                                        languageModel: lm)
    }

    private func result(_ literal: String, after previous: String? = nil) throws -> String {
        switch try decide(literal, after: previous) {
        case .autocorrect(let w): return w
        case .suggest, .leaveLiteral: return literal
        }
    }

    /// "i'm needs to autocorrect to I'm" — 2026-08-14.
    ///
    /// It never could: an apostrophe is not a letter, so the letters-only guard
    /// in `rankedDecide` returned `.leaveLiteral` before the capitalisation rule
    /// was reached. Bare "i" was the only form that ever worked, and the only
    /// form the old test covered.
    func testTheIContractionsAreCapitalised() throws {
        XCTAssertEqual(try result("i'm"), "I'm")
        XCTAssertEqual(try result("i've"), "I've")
        XCTAssertEqual(try result("i'll"), "I'll")
        XCTAssertEqual(try result("i'd"), "I'd")
        XCTAssertEqual(try result("i"), "I")
    }

    /// The keyboard types a typographic apostrophe wherever smart quotes are
    /// on, so that form has to be in the table too.
    func testTypographicApostropheContractionsAreCapitalised() throws {
        XCTAssertEqual(try result("i\u{2019}m"), "I\u{2019}m")
        XCTAssertEqual(try result("i\u{2019}ve"), "I\u{2019}ve")
    }

    /// Restoring the apostrophe PRODUCES a form needing a capital: "im" becomes
    /// "i'm", which is still wrong. Case is carried from the input, so it has to
    /// be re-applied to the output.
    func testRestoredContractionsAlsoGetTheCapital() throws {
        XCTAssertEqual(try result("im"), "I'm")
        XCTAssertEqual(try result("ive"), "I've")
    }

    func testDaysMonthsAndDeviceNamesAreCapitalised() throws {
        XCTAssertEqual(try result("monday"), "Monday")
        XCTAssertEqual(try result("friday"), "Friday")
        XCTAssertEqual(try result("january"), "January")
        XCTAssertEqual(try result("december"), "December")
        XCTAssertEqual(try result("iphone"), "iPhone")
    }

    /// The ambiguous ones stay exactly as typed — capitalising these would turn
    /// a word the user meant into one they did not.
    func testAmbiguousLookalikesAreNotCapitalised() throws {
        for word in ["march", "may", "august", "polish", "turkey", "china"] {
            XCTAssertEqual(try result(word), word, "\(word) must be left alone")
        }
    }

    /// "ill" is NOT in the capitalisation table — it is a real adjective. It
    /// still reaches "I'll" at a sentence start, but through the confusion-set
    /// table and its blocker list, which is a narrower and context-aware route.
    /// Pinned here because the two mechanisms overlap on this one word.
    func testIllTakesTheConfusionSetRouteNotTheCapitalisationOne() throws {
        XCTAssertNil(AlwaysCapitalized.form(of: "ill"))
        XCTAssertEqual(try result("ill"), "I'll")                 // sentence start
        XCTAssertEqual(try result("ill", after: "feel"), "ill")   // "feel ill"
        XCTAssertEqual(try result("ill", after: "so"), "ill")     // "so ill"
    }

    /// "youre is ALWAYS corrected to your" — 2026-08-14.
    func testDroppedApostropheIsRestoredNotFlattened() throws {
        XCTAssertEqual(try result("youre"), "you're")
        XCTAssertEqual(try result("theyre"), "they're")
        XCTAssertEqual(try result("dont"), "don't")
    }

    /// Tier 0: these six were only in the lexicon as frequency-list artefacts.
    func testLexiconArtefactsNowRestore() throws {
        XCTAssertEqual(try result("shes"), "she's")
        XCTAssertEqual(try result("hes"), "he's")
        XCTAssertEqual(try result("heres"), "here's")
        XCTAssertEqual(try result("hows"), "how's")
        XCTAssertEqual(try result("wheres"), "where's")
        XCTAssertEqual(try result("whats"), "what's")
    }

    /// ...but the plural-noun reading has to survive.
    func testPluralNounReadingSurvives() throws {
        XCTAssertEqual(try result("hows", after: "the"), "hows")
        XCTAssertEqual(try result("whats", after: "the"), "whats")
    }

    /// The curated real-word exception, on real data.
    func testCuratedConfusionPairs() throws {
        XCTAssertEqual(try result("cant", after: "i"), "can't")
        XCTAssertEqual(try result("wont", after: "they"), "won't")
        XCTAssertEqual(try result("lets"), "let's")
        // ...and the noun readings are untouched.
        XCTAssertEqual(try result("cant", after: "political"), "cant")
        XCTAssertEqual(try result("wont", after: "his"), "wont")
        XCTAssertEqual(try result("lets", after: "it"), "lets")
    }

    /// The words that caused the absolute rule to exist. Nothing added since
    /// may touch them, in any context.
    func testTheAbsoluteRuleStillHolds() throws {
        for previous in [nil, "the", "i", "a", "very"] as [String?] {
            XCTAssertEqual(try result("witty", after: previous), "witty")
            XCTAssertEqual(try result("Fable", after: previous), "Fable")
            XCTAssertEqual(try result("its", after: previous), "its")
            XCTAssertEqual(try result("were", after: previous), "were")
            XCTAssertEqual(try result("your", after: previous), "your")
            XCTAssertEqual(try result("well", after: previous), "well")
        }
    }

    /// "thisnworking" — a letter landed where the space was meant.
    func testTwoWordsTypedAsOne() throws {
        XCTAssertEqual(try result("thisnworking"), "this working")
        XCTAssertEqual(try result("thisworking"), "this working")
    }

    /// "would" became the four-letter "wild"; "por" became "or", then "per",
    /// then "pod" as each fix exposed the next layer.
    func testLengthAndKeyDistanceAreRespected() throws {
        XCTAssertEqual(try result("por"), "pot")
        XCTAssertEqual(try result("woild"), "would")
        // Two typed letters should stay two letters: "for" adds one.
        XCTAssertEqual(try result("fo"), "to")
    }

    /// Ordinary misspellings must never be read as two words. Running the
    /// splitter before the normal search turned these into "rec eve" and
    /// "oct red" -- both halves real words, both over the length floor.
    func testCommonMisspellingsAreNotSplit() throws {
        XCTAssertEqual(try result("recieve"), "receive")
        XCTAssertEqual(try result("occured"), "occurred")
        XCTAssertEqual(try result("thier"), "their")
        XCTAssertEqual(try result("teh"), "the")
        XCTAssertEqual(try result("adn"), "and")
    }

    /// "awesome" came out as "are one" (founder report 2026-08-14). Splitting
    /// must be rare and confident: a mistyped long word is a mistyped long
    /// word, not a sentence.
    func testMistypedLongWordsAreNeverSplit() throws {
        for typo in ["awesone", "awexome", "awdsome", "aqesome", "awrsome", "awesime", "aweosme"] {
            XCTAssertEqual(try result(typo), "awesome", "\(typo) must not be split")
        }
        // And the correctly-spelled word is untouched, despite containing
        // "awe" + "some".
        XCTAssertEqual(try result("awesome"), "awesome")
    }

    /// ...while the genuine cases still split, including both halves misspelled.
    func testGenuineSplitsSurviveTheTightening() throws {
        XCTAssertEqual(try result("thisworking"), "this working")
        XCTAssertEqual(try result("thisnworking"), "this working")
        XCTAssertEqual(try result("thsinworkign"), "this working")
    }

    /// Key distance is graded, not binary: "o" and "e" are six keys apart.
    func testKeyDistanceIsGeometricNotBinary() {
        let adjacent = QWERTYAdjacency.keyDistance(from: "r", to: "t") ?? 0
        let across = QWERTYAdjacency.keyDistance(from: "o", to: "e") ?? 0
        XCTAssertEqual(adjacent, 1.0, accuracy: 0.01)
        XCTAssertGreaterThan(across, 5.0)
    }

    /// "id" after "i" autocorrected to "is" — a real word silently replaced by
    /// another real word, which is the one thing this product does not do
    /// (founder report, 2026-08-15).
    ///
    /// Every ContextSlipCorrector guard passed honestly: d and s are adjacent,
    /// "i id" is absent from the bigram table, "i is" is not, and "is" is far
    /// commoner. The guard that was missing was length — one substitution in a
    /// two-letter word changes half of it. See ContextSlipCorrector.
    func testTwoLetterRealWordsAreNeverSlipped() throws {
        XCTAssertEqual(try result("id", after: "i"), "id")
        XCTAssertEqual(try result("id", after: "the"), "id")
        XCTAssertEqual(try result("id"), "id")
        // The neighbours a two-letter slip would otherwise walk between.
        for (word, previous) in [("on", "i"), ("as", "it"), ("of", "a"),
                                 ("he", "and"), ("in", "we"), ("am", "i")] {
            XCTAssertEqual(try result(word, after: previous), word,
                           "\(word) after \(previous) was slipped to another word")
        }
    }

    /// And the case the corrector exists for still fires — the length floor is
    /// three, not "off".
    func testTheThreeLetterSlipStillWorks() throws {
        XCTAssertEqual(try result("van", after: "i"), "can")
    }
}

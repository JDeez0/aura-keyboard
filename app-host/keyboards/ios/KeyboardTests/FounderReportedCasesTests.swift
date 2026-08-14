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
        let loaded = (LexiconLoader.parse(lex), LanguageModelLoader.parse(unigram: uni, bigram: big))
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

    /// "would" became the four-letter "wild"; "por" became "or".
    func testLengthAndFirstLetterAreRespected() throws {
        XCTAssertNotEqual(try result("por"), "or")
        XCTAssertNotEqual(try result("woild"), "wild")
    }
}

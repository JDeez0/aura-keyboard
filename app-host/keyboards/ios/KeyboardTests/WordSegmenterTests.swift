import XCTest
@testable import AuraKeyboard

/// The multi-word segmenter (founder device report 2026-08-25: "Inamntesinf"
/// meant "I am testing" and nothing could reach it — three words, a
/// one-letter part, and a two-edit repair in one token).
final class WordSegmenterTests: XCTestCase {

    private func makeLexicon() -> Lexicon {
        let ranked: [(String, Int32)] = [
            ("the", 0), ("i", 1), ("a", 2), ("to", 3), ("you", 8), ("are", 15),
            ("how", 20), ("so", 25), ("here", 30), ("what", 35), ("am", 40),
            ("see", 50), ("ok", 60), ("i'm", 70), ("working", 300),
            ("soon", 400), ("seen", 700), ("testing", 900), ("doing", 950),
            ("qi", 4000),
        ]
        return Lexicon(entries: ranked.map { (word: $0.0, rank: $0.1) })
    }

    func testThreeWordsWithFuzzyTail() {
        // i | n | am | n | tesinf->testing : the founder's exact case.
        let result = WordSegmenter.segment(literal: "inamntesinf", lexicon: makeLexicon())
        XCTAssertEqual(result?.words, ["i", "am", "testing"])
        XCTAssertEqual(result?.usedFuzzy, true)
    }

    func testThreeExactWords() {
        XCTAssertEqual(
            WordSegmenter.segment(literal: "hownarenyou", lexicon: makeLexicon())?.words,
            ["how", "are", "you"])
        XCTAssertEqual(
            WordSegmenter.segment(literal: "iamnhere", lexicon: makeLexicon())?.words,
            ["i", "am", "here"])
    }

    func testOneLetterPartsAreOnlyIAndA() {
        // "qi" is a word in the fixture but "q" alone can never be a part, so
        // nothing parses.
        XCTAssertNil(WordSegmenter.segment(literal: "qnworkingnow", lexicon: makeLexicon()))
    }

    func testSeparatorsMustBeSpaceRow() {
        // "how x are" — x is not a key bordering the space bar; a dropped x is
        // a typo, not a space slip.
        XCTAssertNil(WordSegmenter.segment(literal: "howxarenyou", lexicon: makeLexicon()))
        // Same shape with tap evidence at the x IS believed.
        XCTAssertEqual(
            WordSegmenter.segment(literal: "howxarenyou", lexicon: makeLexicon(),
                                  likelySpaceSlipIndices: [3])?.words,
            ["how", "are", "you"])
    }

    func testShortTokensAreRefused() {
        XCTAssertNil(WordSegmenter.segment(literal: "sonwhat", lexicon: makeLexicon()),
                     "seven letters belongs to SplitWordCorrector, not here")
    }

    func testOnlyOneFuzzyPartPerToken() {
        // Both parts damaged: "tesinf" and "workinf". One repair is reading
        // the user's letters; two is a sentence someone else wrote — with a
        // single fuzzy budget, no complete parse exists.
        XCTAssertNil(WordSegmenter.segment(literal: "tesinfnworkinf", lexicon: makeLexicon()))
    }

    func testEndToEndThroughTheCorrector() {
        // The whole pipeline: OOV token, no single-word candidate, splitter
        // says nothing, segmenter answers — with the pronoun capitalised.
        let model = BigramLanguageModel(unigramLogProbabilities: ["the": -1.0],
                                        bigramLogProbabilities: [:])
        let decision = TapAwareCorrector.decide(
            literal: "Inamntesinf", taps: nil, keyboard: nil, previousWord: nil,
            lexicon: makeLexicon(), languageModel: model)
        XCTAssertEqual(decision, .autocorrect("I am testing"))
    }
}

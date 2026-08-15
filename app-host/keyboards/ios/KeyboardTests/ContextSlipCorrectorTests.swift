import XCTest
@testable import AuraKeyboard

/// "I van" for "I can" (founder report 2026-08-14): a finger one key over
/// produces a REAL word, which no amount of spelling analysis can see.
///
/// Run against the real shipped tables, because the whole feature is calibrated
/// on their actual contents — a fixture would prove nothing about the
/// thresholds.
final class ContextSlipCorrectorTests: XCTestCase {

    private static var cached: (lexicon: Lexicon, lm: ContextLanguageModel)?
    private func data() throws -> (lexicon: Lexicon, lm: ContextLanguageModel) {
        if let c = Self.cached { return c }
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let l = try String(contentsOf: dir.appendingPathComponent("lexicon-en.txt"), encoding: .utf8)
        let u = try String(contentsOf: dir.appendingPathComponent("unigram-en.txt"), encoding: .utf8)
        let b = try String(contentsOf: dir.appendingPathComponent("bigram-en.txt"), encoding: .utf8)
        let lexicon = LexiconLoader.parse(l)
        let base = LanguageModelLoader.parse(unigram: u, bigram: b)
        let loaded: (lexicon: Lexicon, lm: ContextLanguageModel) =
            (lexicon, LexiconBackedLanguageModel(base: base, lexicon: lexicon))
        Self.cached = loaded
        return loaded
    }

    private func slip(_ word: String, after previous: String?) throws -> String? {
        let (lexicon, lm) = try data()
        return ContextSlipCorrector.correction(for: word, previousWord: previous,
                                               lexicon: lexicon, model: lm)
    }

    // MARK: Fires — geometry and context agree

    func testAdjacentKeySlipIsCorrected() throws {
        XCTAssertEqual(try slip("van", after: "i"), "can")
        XCTAssertEqual(try slip("van", after: "we"), "can")
        XCTAssertEqual(try slip("van", after: "you"), "can")
    }

    // MARK: Must not fire — this is a hole in the absolute rule, so it stays small

    func testCorrectlyTypedWordsSurvive() throws {
        // The measured danger set. "a van" is the one that made the strength
        // floor necessary: P(can | a) exists but is weak at -5.15.
        XCTAssertNil(try slip("van", after: "a"))
        XCTAssertNil(try slip("van", after: "my"))
        XCTAssertNil(try slip("van", after: "the"))
        XCTAssertNil(try slip("van", after: "your"))
        XCTAssertNil(try slip("cat", after: "the"))
        XCTAssertNil(try slip("car", after: "his"))
        XCTAssertNil(try slip("bat", after: "the"))
    }

    func testDistantKeysAreNotSlips() throws {
        // "man" is a perfectly good word after "i"... and c/m are across the
        // keyboard, so even if context preferred "can" this must not fire.
        XCTAssertNil(try slip("man", after: "i"))
    }

    func testNoLeftContextMeansNoEvidence() throws {
        XCTAssertNil(try slip("van", after: nil))
    }

    func testCapitalisedWordsAreNeverTouched() throws {
        XCTAssertNil(try slip("Van", after: "i"))
    }

    func testTheWordsThatCreatedTheAbsoluteRuleAreSafe() throws {
        for (word, previous) in [("witty", "so"), ("fable", "a"), ("well", "as"),
                                 ("were", "they"), ("its", "of")] {
            XCTAssertNil(try slip(word, after: previous),
                         "\(previous) \(word) must survive")
        }
    }

    /// A model that cannot distinguish real evidence from a backed-off guess
    /// must disable the feature outright, rather than act on invented context.
    func testAModelWithoutEvidenceDisablesTheFeature() throws {
        let (lexicon, _) = try data()
        XCTAssertNil(ContextSlipCorrector.correction(for: "van", previousWord: "i",
                                                     lexicon: lexicon,
                                                     model: UniformLanguageModel()))
    }
}

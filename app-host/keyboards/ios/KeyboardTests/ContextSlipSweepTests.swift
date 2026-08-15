import XCTest
@testable import AuraKeyboard

/// A standing false-positive guard for the one deliberate hole in the absolute
/// rule. ContextSlipCorrector can replace a correctly-spelled word, so it is
/// swept over ordinary correct English on every run: anything it changes here
/// is a word someone meant, and the count must stay at zero.
final class ContextSlipSweepTests: XCTestCase {
    func testOrdinaryEnglishIsNeverRewritten() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let l = try String(contentsOf: dir.appendingPathComponent("lexicon-en.txt"), encoding: .utf8)
        let u = try String(contentsOf: dir.appendingPathComponent("unigram-en.txt"), encoding: .utf8)
        let b = try String(contentsOf: dir.appendingPathComponent("bigram-en.txt"), encoding: .utf8)
        let lex = LexiconLoader.parse(l)
        let lm: ContextLanguageModel = LexiconBackedLanguageModel(
            base: LanguageModelLoader.parse(unigram: u, bigram: b), lexicon: lex)

        // Ordinary correct English. Nothing here may change.
        let sentences = [
            "i have a van in the garage", "the cat sat on the mat",
            "my car is red and his bat is old", "we can go to the bar tonight",
            "she has a big dog and a small cat", "the man in the hat has a bag",
            "i put the box on the bed", "he ran to the top of the hill",
            "you can call me at ten", "the sun set over the sea",
            "i like to eat rice and beans", "they had fun at the fair",
            "the kids ate the last cake", "i saw him at the gym",
            "we met her mom and dad", "the bus was late for work",
        ]
        var changed: [String] = []
        for sentence in sentences {
            let words = sentence.split(separator: " ").map(String.init)
            for (i, w) in words.enumerated() where i > 0 {
                if let fix = ContextSlipCorrector.correction(
                    for: w, previousWord: words[i - 1], lexicon: lex, model: lm) {
                    changed.append("\(words[i-1]) [\(w) -> \(fix)]")
                }
            }
        }
        XCTAssertEqual(changed, [], "these are correctly-typed words and must survive")

        // ...and the case the feature exists for still fires.
        XCTAssertEqual(
            ContextSlipCorrector.correction(for: "van", previousWord: "i",
                                            lexicon: lex, model: lm), "can")
    }
}

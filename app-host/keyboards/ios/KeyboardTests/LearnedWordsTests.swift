import XCTest
@testable import AuraKeyboard

/// The learned-vocabulary store (pre-flight/03 §"Learned vocabulary").
/// Admission gates and the wipe contract are the point: this file stores
/// typed text, so every guard is load-bearing.
final class LearnedWordsTests: XCTestCase {

    private func store(blocked: Set<String> = []) -> LearnedWordsStore {
        var s = LearnedWordsStore()
        s.blockedWords = blocked
        return s
    }

    // MARK: Admission

    func testTwoKeptUsesLearnAWord() {
        var s = store()
        s.observeKeptWord("tryna")
        XCTAssertFalse(s.contains("tryna"), "one use is as likely a typo as a word")
        s.observeKeptWord("tryna")
        XCTAssertTrue(s.contains("tryna"))
    }

    func testRevertLearnsImmediately() {
        var s = store()
        s.learnFromRevert("delulu")
        XCTAssertTrue(s.contains("delulu"))
    }

    func testLearnedWordsAreCaseInsensitive() {
        var s = store()
        s.learnFromRevert("Priya")
        XCTAssertTrue(s.contains("priya"))
        XCTAssertTrue(s.contains("PRIYA"))
    }

    // MARK: Refusals

    func testRefusesNonWordsAndExtremes() {
        var s = store()
        for bad in ["a", "x", "word2word", "has space", "with'apostrophe",
                    String(repeating: "z", count: 25), ""] {
            s.learnFromRevert(bad)
            s.observeKeptWord(bad); s.observeKeptWord(bad)
            XCTAssertFalse(s.contains(bad), "\(bad) must not be learnable")
        }
    }

    func testBlocklistIsNeverLearned() {
        var s = store(blocked: ["slurword"])
        s.learnFromRevert("slurword")
        s.observeKeptWord("slurword"); s.observeKeptWord("slurword")
        XCTAssertFalse(s.contains("slurword"))
    }

    func testBlocklistAppliesRetroactivelyOnDecode() throws {
        var s = store()
        s.learnFromRevert("newlyblocked")
        s.learnFromRevert("finsta")
        let data = try s.encoded()
        let reloaded = LearnedWordsStore.decode(data, blockedWords: ["newlyblocked"])
        XCTAssertFalse(reloaded.contains("newlyblocked"),
                       "a word blocked after being learned must not survive the update")
        XCTAssertTrue(reloaded.contains("finsta"))
    }

    // MARK: Demotion and wipe

    func testAcceptingACorrectionAwayDemotes() {
        var s = store()
        s.learnFromRevert("tehh")
        XCTAssertTrue(s.demote("tehh"))
        XCTAssertFalse(s.contains("tehh"))
        XCTAssertFalse(s.demote("tehh"), "already gone")
    }

    func testWipeTokenClearsEverythingExactlyOnce() {
        var s = store()
        s.learnFromRevert("rizz")
        s.observeKeptWord("boutta")
        XCTAssertTrue(s.honourWipeToken(3))
        XCTAssertFalse(s.contains("rizz"))
        XCTAssertTrue(s.candidates.isEmpty)
        // Same token again: already honoured, nothing to do.
        XCTAssertFalse(s.honourWipeToken(3))
        // Token zero is "no request yet" and never wipes.
        s.learnFromRevert("rizz")
        XCTAssertFalse(s.honourWipeToken(0))
        XCTAssertTrue(s.contains("rizz"))
    }

    // MARK: Bounds

    func testCapacityEvictsTheLeastRecentlyUsed() {
        var s = store()
        for i in 0...(LearnedWordsStore.capacity) {
            s.learnFromRevert("word\(letters(i))")
        }
        XCTAssertEqual(s.words.count, LearnedWordsStore.capacity)
        XCTAssertFalse(s.contains("word\(letters(0))"), "the oldest word is evicted")
    }

    func testUseRefreshesRecency() {
        var s = store()
        s.learnFromRevert("keepme")
        for i in 1..<LearnedWordsStore.capacity {
            s.learnFromRevert("word\(letters(i))")
        }
        s.observeKeptWord("keepme")           // touch: recency refreshed
        s.learnFromRevert("overflow")          // evicts the true oldest instead
        XCTAssertTrue(s.contains("keepme"))
    }

    /// Digit-free suffix so the tokens pass the letters-only gate.
    private func letters(_ n: Int) -> String {
        String(String(n).map { Character(UnicodeScalar(97 + $0.wholeNumberValue!)!) })
    }

    // MARK: Round trip

    func testEncodeDecodeRoundTrip() throws {
        var s = store()
        s.learnFromRevert("rizz")
        s.observeKeptWord("boutta")
        let back = LearnedWordsStore.decode(try s.encoded(), blockedWords: [])
        XCTAssertEqual(back.words.keys.sorted(), s.words.keys.sorted())
        XCTAssertEqual(back.candidates, s.candidates)
        XCTAssertEqual(back.honouredWipeToken, s.honouredWipeToken)
    }

    func testUnknownVersionFailsClosedToEmpty() throws {
        let alien = Data(#"{"version":99,"words":{"x":1},"candidates":{},"tick":1,"honouredWipeToken":0}"#.utf8)
        let s = LearnedWordsStore.decode(alien, blockedWords: [])
        XCTAssertTrue(s.words.isEmpty)
    }

    // MARK: Blocklist parsing + bundled-copy parity

    func testParseBlocklistSkipsCommentsAndBlanks() {
        let parsed = LearnedWordsStore.parseBlocklist("# comment\n\nBadWord\n other \n")
        XCTAssertEqual(parsed, ["badword", "other"])
    }

    /// The bundled copy must stay byte-identical to the canonical list in
    /// scripts/data — a drifted copy silently weakens the learning screen.
    func testBundledBlocklistMatchesCanonical() throws {
        let keyboardDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let repoRoot = keyboardDir
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let bundled = try String(contentsOf: keyboardDir.appendingPathComponent("lexicon-blocklist.txt"), encoding: .utf8)
        let canonical = try String(contentsOf: repoRoot.appendingPathComponent("scripts/data/lexicon-blocklist.txt"), encoding: .utf8)
        XCTAssertEqual(bundled, canonical,
                       "run: cp scripts/data/lexicon-blocklist.txt app-host/keyboards/ios/lexicon-blocklist.txt")
    }
}

/// Learned words integrate as additional KNOWN words: protected from
/// correction, never used as correction targets.
final class LearnedWordsCorrectionTests: XCTestCase {

    private func makeLexicon() -> Lexicon {
        Lexicon(entries: ["the", "trans", "trying", "train"].enumerated().map {
            (word: $1, rank: Int32($0))
        })
    }

    private func makeModel() -> BigramLanguageModel {
        BigramLanguageModel(unigramLogProbabilities: ["trans": -3.0, "the": -1.0],
                            bigramLogProbabilities: [:])
    }

    func testLearnedWordIsProtectedFromCorrection() {
        let unknownDecision = TapAwareCorrector.decide(
            literal: "tryna", taps: nil, keyboard: nil, previousWord: nil,
            lexicon: makeLexicon(), languageModel: makeModel())
        // Without learning, the OOV token is fair game (whatever the decision,
        // the commit may replace it)...
        let learnedDecision = TapAwareCorrector.decide(
            literal: "tryna", taps: nil, keyboard: nil, previousWord: nil,
            lexicon: makeLexicon(), languageModel: makeModel(),
            additionalKnownWords: ["tryna"])
        // ...but once learned it is under the absolute rule: never replaced.
        XCTAssertEqual(learnedDecision, .leaveLiteral)
        _ = unknownDecision   // documentational contrast; no assertion needed
    }

    func testLearnedWordBlocksBarCommit() {
        XCTAssertNil(TapAwareCorrector.barCommitTarget(
            literal: "tryna", decision: .suggest("trying"), literalIsKnownWord: true))
    }
}

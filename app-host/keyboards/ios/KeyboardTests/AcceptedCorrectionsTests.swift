import XCTest
@testable import AuraKeyboard

/// The accepted-corrections store (AcceptedCorrections.swift) — the durable
/// record that an autocorrection was RIGHT. Mirrors the LearnedWordsTests
/// admission/wipe discipline: this file stores typed text, so every guard is
/// load-bearing.
final class AcceptedCorrectionsTests: XCTestCase {

    private func store(blocked: Set<String> = []) -> AcceptedCorrectionsStore {
        var s = AcceptedCorrectionsStore()
        s.blockedWords = blocked
        return s
    }

    // MARK: Admission

    func testOneAcceptanceIsNotBelieved() {
        var s = store()
        s.recordAcceptance("teh", "the")
        XCTAssertFalse(s.isAccepted(forLiteral: "teh"),
                       "one kept correction is as likely an accidental slip-past as a real preference")
        XCTAssertNil(s.correctedForm(forLiteral: "teh"))
    }

    func testTwoAcceptancesBelieveThePair() {
        var s = store()
        s.recordAcceptance("teh", "the")
        s.recordAcceptance("teh", "the")
        XCTAssertTrue(s.isAccepted(forLiteral: "teh"))
        XCTAssertEqual(s.correctedForm(forLiteral: "the"), nil)
        XCTAssertEqual(s.correctedForm(forLiteral: "teh"), "the")
    }

    func testAcceptancesAreCaseInsensitive() {
        var s = store()
        s.recordAcceptance("Teh", "the")
        s.recordAcceptance("TEH", "THE")
        XCTAssertTrue(s.isAccepted(forLiteral: "teh"))
        XCTAssertEqual(s.correctedForm(forLiteral: "TEH"), "the")
    }

    func testAcceptedPairsExposesBelievedPairs() {
        var s = store()
        s.recordAcceptance("teh", "the")
        s.recordAcceptance("teh", "the")
        s.recordAcceptance("adn", "and")
        s.recordAcceptance("adn", "and")
        let pairs = s.acceptedPairs
        XCTAssertEqual(pairs.count, 2)
        let teh = pairs.first(where: { $0.literal == "teh" })
        XCTAssertEqual(teh?.corrected, "the")
        let adn = pairs.first(where: { $0.literal == "adn" })
        XCTAssertEqual(adn?.corrected, "and")
    }

    // MARK: Rejection overrides acceptance

    func testRejectionRemovesBelievedPair() {
        var s = store()
        s.recordAcceptance("teh", "the")
        s.recordAcceptance("teh", "the")
        XCTAssertTrue(s.recordRejection("teh"))
        XCTAssertFalse(s.isAccepted(forLiteral: "teh"))
        XCTAssertNil(s.correctedForm(forLiteral: "teh"))
        XCTAssertFalse(s.recordRejection("teh"), "already gone")
    }

    func testRejectionRemovesCandidateToo() {
        var s = store()
        s.recordAcceptance("teh", "the")   // only a candidate so far
        XCTAssertTrue(s.recordRejection("teh"))
        // A fresh acceptance must start over from one, not inherit the old count.
        s.recordAcceptance("teh", "the")
        XCTAssertFalse(s.isAccepted(forLiteral: "teh"))
    }

    // MARK: Eligibility

    func testRefusesNonWordsAndExtremes() {
        var s = store()
        XCTAssertFalse(s.recordAcceptance("teh", "teh"), "literal == corrected is not a correction")
        XCTAssertFalse(s.recordAcceptance("supercalifragilisticexpialidocious", "the"), "too long")
        XCTAssertFalse(s.recordAcceptance("teh", "the!"), "punctuation is never stored")
        XCTAssertFalse(s.recordAcceptance("teh", "the phrase"), "pairs of words are never stored")
        XCTAssertFalse(s.recordAcceptance("", "the"), "empty is never stored")
    }

    func testBlocklistScreensBothWords() {
        var s = store(blocked: ["cursèword"])
        XCTAssertFalse(s.recordAcceptance("cursèword", "curseword"))
        XCTAssertFalse(s.recordAcceptance("teh", "cursèword"))
    }

    // MARK: Wipe

    func testWipeTokenClearsEverythingExactlyOnce() {
        var s = store()
        s.recordAcceptance("teh", "the")
        s.recordAcceptance("teh", "the")
        s.recordAcceptance("adn", "and")   // candidate only
        XCTAssertTrue(s.honourWipeToken(3))
        XCTAssertTrue(s.corrections.isEmpty)
        XCTAssertTrue(s.strengths.isEmpty)
        XCTAssertTrue(s.recency.isEmpty)
        XCTAssertFalse(s.honourWipeToken(3), "already honoured")
        s.recordAcceptance("deh", "the")
        s.recordAcceptance("deh", "the")
        XCTAssertFalse(s.honourWipeToken(0), "token zero is 'no request yet' and never wipes")
        XCTAssertTrue(s.isAccepted(forLiteral: "deh"))
    }

    // MARK: Bounds

    func testCapacityEvictsTheLeastRecentlyUsed() {
        var s = store()
        for i in 0...(AcceptedCorrectionsStore.capacity) {
            s.recordAcceptance("lit\(letterSuffix(i))", "cor\(letterSuffix(i))")
            s.recordAcceptance("lit\(letterSuffix(i))", "cor\(letterSuffix(i))")
        }
        // The literal keys differ, the corrected forms differ, and every pair
        // is believed. The (capacity+1)th literal should be the oldest kept.
        XCTAssertEqual(s.corrections.count, AcceptedCorrectionsStore.capacity)
        XCTAssertFalse(s.isAccepted(forLiteral: "lit\(letterSuffix(0))"), "oldest pair is evicted")
    }

    func testUseRefreshesRecency() {
        var s = store()
        s.recordAcceptance("keepme", "kept")
        s.recordAcceptance("keepme", "kept")
        for i in 1..<AcceptedCorrectionsStore.capacity {
            s.recordAcceptance("lit\(letterSuffix(i))", "cor\(letterSuffix(i))")
            s.recordAcceptance("lit\(letterSuffix(i))", "cor\(letterSuffix(i))")
        }
        s.recordAcceptance("keepme", "kept")     // touch: recency refreshed
        let overflow = "ofl\(letterSuffix(1))"
        s.recordAcceptance(overflow, "ovr\(letterSuffix(1))")
        s.recordAcceptance(overflow, "ovr\(letterSuffix(1))")
        XCTAssertTrue(s.isAccepted(forLiteral: "keepme"), "a touched pair is not the one evicted")
        XCTAssertTrue(s.isAccepted(forLiteral: overflow))
    }

    /// Plain-letter suffixes so every token passes the letters-only gate.
    private func letterSuffix(_ n: Int) -> String {
        String(String(n).map {
            Character(UnicodeScalar(97 + $0.wholeNumberValue!)!)
        })
    }

    // MARK: Round trip

    func testEncodeDecodeRoundTrip() throws {
        var s = store()
        s.recordAcceptance("teh", "the")
        s.recordAcceptance("teh", "the")
        s.recordAcceptance("adn", "and")     // candidate survives too
        let back = AcceptedCorrectionsStore.decode(try s.encoded(), blockedWords: [])
        XCTAssertEqual(back.corrections, s.corrections)
        XCTAssertEqual(back.strengths, s.strengths)
        XCTAssertEqual(back.honouredWipeToken, s.honouredWipeToken)
    }

    func testDecodeReAppliesBlocklistAndShapeGates() throws {
        var s = store()
        s.recordAcceptance("teh", "the")
        s.recordAcceptance("teh", "the")
        let data = try s.encoded()
        let reloaded = AcceptedCorrectionsStore.decode(data, blockedWords: ["teh"])
        XCTAssertFalse(reloaded.isAccepted(forLiteral: "teh"),
                       "a now-blocked literal must not survive the update")
    }

    func testUnknownVersionFailsClosedToEmpty() {
        let alien = Data(#"{"version":99,"corrections":{"teh":"the"},"strengths":{},"recency":{},"tick":1,"honouredWipeToken":0}"#.utf8)
        let s = AcceptedCorrectionsStore.decode(alien, blockedWords: [])
        XCTAssertTrue(s.corrections.isEmpty)
    }
}

/// Accepted corrections integrate into the suggestion engine's session state:
/// a literal the user has kept a correction for is corrected to that SAME
/// accepted form, and a rejection overrides an earlier acceptance.
final class AcceptedCorrectionEngineTests: XCTestCase {

    /// A lexicon where "teh" would NOT be a confident correction on its own,
    /// so the accepted-form preference is what makes it correct.
    private func makeLexicon() -> Lexicon {
        Lexicon(entries: ["teh", "tehran", "the", "tea"].enumerated().map {
            (word: $1, rank: Int32($0))
        })
    }

    private func makeEngine() -> LexiconSuggestionEngine {
        LexiconSuggestionEngine(lexicon: makeLexicon())
    }

    func testAcceptedLiteralResolvesToTheAcceptedForm() {
        var engine = makeEngine()
        // Without any memory, "teh" is a real word here and may be left alone.
        _ = engine.autocorrection(for: "teh")
        engine.rememberAcceptedCorrection(literal: "teh", corrected: "the")
        let suggestion = engine.autocorrection(for: "teh")
        XCTAssertTrue(suggestion != nil)
        XCTAssertEqual(suggestion?.text, "the")
        XCTAssertTrue(engine.hasAcceptedCorrection(forLiteral: "teh"))
        XCTAssertEqual(engine.acceptedCorrection(forLiteral: "teh"), "the")
    }

    func testForgetAcceptedCorrectionRestoresNormalBehaviour() {
        var engine = makeEngine()
        engine.rememberAcceptedCorrection(literal: "teh", corrected: "the")
        engine.forgetAcceptedCorrection(forLiteral: "teh")
        XCTAssertFalse(engine.hasAcceptedCorrection(forLiteral: "teh"))
        // Nothing crashy, and the literal is treated as a normal word again.
        _ = engine.autocorrection(for: "teh")
    }

    func testRejectionWinsOverAnAcceptance() {
        var engine = makeEngine()
        // Durable-ish: an acceptance is seeded, then this session the user
        // REJECTS the word. The rejection must win and the accepted form must
        // not be forced back onto them.
        engine.rememberAcceptedCorrection(literal: "teh", corrected: "the")
        engine.rememberUserChoice("teh")
        XCTAssertNil(engine.autocorrection(for: "teh"),
                     "a rejected literal is never force-corrected to a stale accepted form")
    }

    func testRememberAcceptedCorrectionRejectsNonWords() {
        var engine = makeEngine()
        engine.rememberAcceptedCorrection(literal: "teh!", corrected: "the")  // non-letter literal
        engine.rememberAcceptedCorrection(literal: "teh", corrected: "teh")   // literal == corrected
        XCTAssertFalse(engine.hasAcceptedCorrection(forLiteral: "teh"),
                       "ineligible pairs are not remembered (durable store and session must agree)")
    }

    func testClearFieldSessionStateDropsAcceptances() {
        var engine = makeEngine()
        engine.rememberAcceptedCorrection(literal: "teh", corrected: "the")
        engine.clearFieldSessionState()
        XCTAssertFalse(engine.hasAcceptedCorrection(forLiteral: "teh"))
    }
}

//
//  KeyboardConfigTests.swift
//  KeyboardTests
//
//  The keyboard's half of the three host→keyboard contracts, and the calibration fix.
//
//  Every test here is pure Foundation: no App Group, no filesystem, no simulator. The
//  config reader is split into `load` (does I/O) and `decode` (does not) precisely so
//  that the interesting half is testable on Linux CI.
//

import XCTest
@testable import AuraKeyboard
import AuraSignalKit

final class KeyboardConfigDecodingTests: XCTestCase {

    /// Encoded the way the host app encodes it: `AuraCoders.documentEncoder`
    /// (ISO-8601 dates, sorted keys, pretty-printed).
    private func hostEncoded(_ config: KeyboardConfig) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        return try encoder.encode(config)
    }

    private func sampleConfig(
        threshold: Double = 0.55,
        minimumLength: Int = 80,
        interval: TimeInterval = 5,
        prompt: String = "Wait. Do you want them to read this?",
        cues: [String] = []
    ) -> KeyboardConfig {
        KeyboardConfig(
            isContentAnalysisEnabled: true,
            lowestThreshold: threshold,
            minimumMessageLength: minimumLength,
            sampleInterval: interval,
            nudgePrompt: UserAuthoredText(literal: prompt),
            keywordCues: cues.map { UserAuthoredText(literal: $0) }
        )
    }

    // MARK: Round trip

    func testDecodesWhatTheHostWrites() throws {
        let written = sampleConfig(cues: ["you always", "whatever"])
        let loaded = KeyboardConfigStore.decode(try hostEncoded(written))

        XCTAssertTrue(loaded.isFromHost)
        XCTAssertEqual(loaded.config, written)
        XCTAssertEqual(loaded.config.nudgePrompt.value, "Wait. Do you want them to read this?")
        XCTAssertEqual(loaded.config.keywordCues.count, 2)
    }

    func testConfigFilenameMatchesTheHostsStoreFile() {
        XCTAssertEqual(AuraWire.configFilename, "aura-keyboard-config.json")
    }

    // MARK: Falling back

    func testGarbageFallsBackRatherThanCrashing() {
        let loaded = KeyboardConfigStore.decode(Data("not json".utf8))
        XCTAssertFalse(loaded.isFromHost)
        XCTAssertEqual(loaded.config.nudgePrompt, KeyboardConfig.defaultPrompt)
    }

    /// A config written by a future host build carries numbers whose *meaning* may have
    /// changed. Applying them as if nothing had is worse than ignoring them.
    func testUnknownVersionFallsBack() throws {
        var future = sampleConfig()
        future.version = 99
        let loaded = KeyboardConfigStore.decode(try hostEncoded(future))
        XCTAssertFalse(loaded.isFromHost)
    }

    /// The default must reproduce the behaviour the keyboard had before config existed:
    /// analyse. Failing closed would mean a keyboard that silently does nothing for a
    /// user who granted Full Access and finished onboarding, with no error anywhere.
    func testFallbackStillAnalyses() {
        XCTAssertTrue(LoadedKeyboardConfig.fallback.config.isContentAnalysisEnabled)
        XCTAssertFalse(LoadedKeyboardConfig.fallback.isFromHost)
        XCTAssertEqual(LoadedKeyboardConfig.fallback.config.minimumMessageLength,
                       NudgePolicy.minimumScoreableLength)
    }

    /// `lowestThreshold: 0` in the fallback must not be read as "nudge on everything".
    /// `isFromHost` is what keeps the two apart; this asserts the pairing.
    func testFallbackThresholdIsNotTreatedAsAUserChoice() {
        let policy = NudgePolicy(
            classifierThreshold: 0.8,
            hostThreshold: LoadedKeyboardConfig.fallback.isFromHost
                ? LoadedKeyboardConfig.fallback.config.lowestThreshold : nil,
            appliesLengthModulation: true
        )
        XCTAssertEqual(policy.baseThreshold, 0.8, accuracy: 1e-12)
    }

    // MARK: Sanitising

    /// Codable synthesis bypasses `init(...)`, so a hand-edited or corrupted file can
    /// carry values the initialiser would have clamped.
    func testNonFiniteNumbersAreClamped() {
        let raw = """
        {"version":1,"isContentAnalysisEnabled":true,"lowestThreshold":5,\
        "minimumMessageLength":-4,"sampleInterval":0.01,\
        "nudgePrompt":"hi","keywordCues":[]}
        """
        let loaded = KeyboardConfigStore.decode(Data(raw.utf8))
        XCTAssertTrue(loaded.isFromHost)
        XCTAssertEqual(loaded.config.lowestThreshold, 1.0)
        XCTAssertEqual(loaded.config.minimumMessageLength, 0)
        XCTAssertEqual(loaded.config.sampleInterval, 0.5)
    }

    /// `UserAuthoredText`'s decoder rejects empty values, so a blank prompt takes the
    /// whole config down to the default rather than showing the user an empty card.
    func testEmptyPromptFallsBack() {
        let raw = """
        {"version":1,"isContentAnalysisEnabled":true,"lowestThreshold":0.5,\
        "minimumMessageLength":10,"sampleInterval":3,"nudgePrompt":"   ","keywordCues":[]}
        """
        XCTAssertFalse(KeyboardConfigStore.decode(Data(raw.utf8)).isFromHost)
    }
}

// MARK: - Keyword cues

final class KeywordCueSetTests: XCTestCase {

    private func cues(_ values: [String]) -> KeywordCueSet {
        KeywordCueSet(values.map { UserAuthoredText(literal: $0) })
    }

    func testEmptySetNeverMatches() {
        XCTAssertTrue(cues([]).isEmpty)
        XCTAssertFalse(cues([]).matches("anything at all"))
    }

    func testMatchesCaseInsensitively() {
        XCTAssertTrue(cues(["whatever"]).matches("Fine, WHATEVER, do what you want"))
    }

    func testMatchesAcrossDiacritics() {
        XCTAssertTrue(cues(["naive"]).matches("that is so naïve of you"))
    }

    func testMatchesMultiWordCuesAcrossWhitespaceRuns() {
        XCTAssertTrue(cues(["you always"]).matches("you   always\ndo this"))
    }

    /// The reason boundary checking exists: without it "ass" fires on "classic" and the
    /// user's cue list becomes a permanent threshold discount.
    func testDoesNotMatchInsideALongerWord() {
        XCTAssertFalse(cues(["hate"]).matches("we went to a whatever thing"))
        XCTAssertFalse(cues(["ass"]).matches("a classic assessment"))
    }

    func testMatchesAtStringBoundaries() {
        XCTAssertTrue(cues(["hate"]).matches("hate"))
        XCTAssertTrue(cues(["hate"]).matches("i hate"))
        XCTAssertTrue(cues(["hate"]).matches("hate you"))
    }

    /// A punctuation-only cue has no word edges, so the boundary rule must not apply to
    /// it — otherwise it could never match.
    func testPunctuationCueMatchesMidWord() {
        XCTAssertTrue(cues(["!!!"]).matches("stop!!!"))
    }

    func testTooShortCuesAreDropped() {
        XCTAssertTrue(cues(["no", "ok"]).isEmpty)
        XCTAssertEqual(cues(["no", "hate"]).count, 1)
    }

    func testDuplicatesAreCollapsed() {
        XCTAssertEqual(cues(["hate", "HATE", " hate "]).count, 1)
    }

    func testCueCountIsCapped() {
        let many = (0..<200).map { "cue\($0)" }
        XCTAssertEqual(cues(many).count, KeywordCueSet.maximumCues)
    }
}

// MARK: - The nudge decision

final class NudgePolicyTests: XCTestCase {

    private func policy(classifier: Double = 0.8,
                        host: Double? = nil,
                        length: Bool = true) -> NudgePolicy {
        NudgePolicy(classifierThreshold: classifier,
                    hostThreshold: host,
                    appliesLengthModulation: length)
    }

    // MARK: Task C1 — the operating point comes from the model, not a magic number

    func testUsesTheClassifiersDeclaredThresholdWhenTheHostIsSilent() {
        // The shipped model declares `scoring.threshold = 0.8`. The controller used to
        // hardcode 0.70, which fired on samples the model does not consider elevated.
        XCTAssertEqual(policy(classifier: 0.8).baseThreshold, 0.8, accuracy: 1e-12)
    }

    func testUsesTheUsersThresholdWhenTheHostHasSpokenAtAll() {
        // §A-1: "the user defines what 'escalating' means for *them*".
        XCTAssertEqual(policy(classifier: 0.8, host: 0.7).baseThreshold, 0.7, accuracy: 1e-12)
    }

    func testThresholdIsFlooredSoTheKeyboardCannotBecomeANag() {
        XCTAssertEqual(policy(classifier: 0.1, host: 0.05).baseThreshold,
                       NudgePolicy.thresholdFloor, accuracy: 1e-12)
    }

    func testNonFiniteHostThresholdFallsBackToTheClassifier() {
        XCTAssertEqual(policy(classifier: 0.8, host: .nan).baseThreshold, 0.8, accuracy: 1e-12)
    }

    // MARK: Task C2 — modulators move the threshold, not the score

    /// The behavioural equivalence that makes the fix safe: a long message still nudges
    /// at the same input score it used to, because 0.05 came off the threshold instead of
    /// going onto the score.
    func testLengthLowersTheThresholdRatherThanRaisingTheScore() {
        let p = policy(classifier: 0.8)
        XCTAssertEqual(p.effectiveThreshold(messageLength: 250, matchedKeywordCue: false),
                       0.75, accuracy: 1e-12)
        XCTAssertEqual(p.effectiveThreshold(messageLength: 100, matchedKeywordCue: false),
                       0.80, accuracy: 1e-12)

        // 0.76 used to become 0.81 and clear a 0.80 bar. It now clears a 0.75 bar. Same
        // outcome, and the 0.76 is what reaches the host — still a calibrated probability.
        XCTAssertTrue(p.isElevated(score: 0.76, messageLength: 250, matchedKeywordCue: false))
        XCTAssertFalse(p.isElevated(score: 0.76, messageLength: 100, matchedKeywordCue: false))
    }

    /// `StubClassifier.score` already folds in its own length term, so applying this one
    /// on top double-counts message length — on the path that is live while KNOWN-1 is open.
    func testLengthModulationIsSkippedForTheFallbackDetector() {
        let p = policy(classifier: 0.8, length: false)
        XCTAssertEqual(p.effectiveThreshold(messageLength: 5_000, matchedKeywordCue: false),
                       0.8, accuracy: 1e-12)
    }

    // MARK: Task B3 — cues modulate, they do not decide

    func testKeywordCueLowersTheThreshold() {
        let p = policy(classifier: 0.8)
        XCTAssertEqual(p.effectiveThreshold(messageLength: 10, matchedKeywordCue: true),
                       0.70, accuracy: 1e-12)
    }

    func testModulatorsCompound() {
        let p = policy(classifier: 0.8)
        XCTAssertEqual(p.effectiveThreshold(messageLength: 250, matchedKeywordCue: true),
                       0.65, accuracy: 1e-12)
    }

    /// A cue is evidence, not a verdict. §A tunes for precision over recall: one word
    /// from the user's list must not be able to fire an intervention on a calm message.
    func testACueAloneDoesNotFireOnALowScore() {
        XCTAssertFalse(policy(classifier: 0.8).isElevated(score: 0.2,
                                                          messageLength: 300,
                                                          matchedKeywordCue: true))
    }

    func testThresholdNeverGoesNegative() {
        let p = policy(classifier: 0.0, host: 0.0)
        XCTAssertGreaterThanOrEqual(
            p.effectiveThreshold(messageLength: 10_000, matchedKeywordCue: true), 0.0)
    }

    func testNonFiniteScoreIsNeverElevated() {
        XCTAssertFalse(policy().isElevated(score: .nan, messageLength: 300,
                                           matchedKeywordCue: true))
    }
}

//
//  AutocorrectFounderErrorsDiagnosticTests.swift
//  AuraKeyboardTests
//
//  One-off diagnostic for the founder's 2026-08-25 error list: run each
//  reported word through the REAL pipeline (82k lexicon + n-gram LM, taps
//  synthesized at exact key centers, same as the eval harness) and print what
//  space would actually commit today, plus the top ranked candidates, so the
//  fix plan is built on measured behaviour rather than reasoning.
//
//  Gated behind AURA_EVAL=1 like the harness. Run with:
//    AURA_EVAL=1 swift test --filter FounderErrorsDiagnostic
//

import XCTest
@testable import AuraKeyboard

final class AutocorrectFounderErrorsDiagnosticTests: XCTestCase {

    /// privacy-guard: allow PG002 diagnostic prints only synthetic hardcoded corpus, never user text
    private func emit(_ s: String) {
        // privacy-guard: allow PG002 diagnostic prints only synthetic hardcoded corpus, never user text
        print(s)
    }

    private func dataDir() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func loadRealCorrector() throws -> (lexicon: Lexicon, lm: ContextLanguageModel) {
        let dir = dataDir()
        let lexText = try String(contentsOf: dir.appendingPathComponent("lexicon-en.txt"), encoding: .utf8)
        let uniText = try String(contentsOf: dir.appendingPathComponent("unigram-en.txt"), encoding: .utf8)
        let biText  = try String(contentsOf: dir.appendingPathComponent("bigram-en.txt"), encoding: .utf8)
        return (LexiconLoader.parse(lexText), LanguageModelLoader.parse(unigram: uniText, bigram: biText))
    }

    private func qwerty() -> (SpatialWordScorer.Keyboard, [Character: LayoutRect]) {
        let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        let keyW = 26.0, keyH = 42.0, rowGap = 8.0
        var frames: [Character: LayoutRect] = [:]
        for (r, row) in rows.enumerated() {
            let letters = Array(row)
            let rowWidth = Double(letters.count) * keyW
            let startX = (10.0 * keyW - rowWidth) / 2
            let y = Double(r) * (keyH + rowGap)
            for (i, ch) in letters.enumerated() {
                frames[ch] = LayoutRect(x: startX + Double(i) * keyW, y: y, width: keyW, height: keyH)
            }
        }
        return (SpatialWordScorer.Keyboard(keyFrames: frames), frames)
    }

    private func centerTaps(for word: String, frames: [Character: LayoutRect]) -> [TouchDecoder.Point]? {
        var taps: [TouchDecoder.Point] = []
        for ch in word.lowercased() {
            guard let f = frames[ch] else { return nil }
            taps.append((x: f.x + f.width / 2, y: f.y + f.height / 2))
        }
        return taps
    }

    /// The founder's reported errors, each with a few plausible left contexts
    /// (nil = sentence start).
    private let cases: [(typed: String, contexts: [String?])] = [
        ("gmail",  [nil, "my", "check"]),
        ("tryna",  [nil, "im", "was"]),
        ("id",     [nil, "see", "but", "even"]),   // founder: should have become "if"
        ("yo",     [nil, "hey"]),
        ("dyk",    [nil]),
        ("finna",  [nil, "im"]),
        ("ai",     [nil, "the", "an"]),
        ("rly",    [nil, "its"]),
        ("hella",  [nil, "thats", "was"]),
        ("mustve", [nil, "i", "you"]),
    ]

    func testFounderErrorWords() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AURA_EVAL"] == "1",
                          "diagnostic; run with AURA_EVAL=1")
        let (lexicon, lm) = try loadRealCorrector()
        let (keyboard, frames) = qwerty()

        for (typed, contexts) in cases {
            let rank = lexicon.rank(of: typed).map(String.init) ?? "OOV"
            emit("\n### \(typed)  (lexicon rank: \(rank))")
            for prev in contexts {
                let taps = centerTaps(for: typed, frames: frames)
                let (decision, ranked) = TapAwareCorrector.rankedDecide(
                    literal: typed, taps: taps, keyboard: taps == nil ? nil : keyboard,
                    previousWord: prev, lexicon: lexicon, languageModel: lm)
                let commit = TapAwareCorrector.barCommitTarget(
                    literal: typed, decision: decision,
                    literalIsKnownWord: lexicon.rank(of: typed.lowercased()) != nil)
                let top = ranked.prefix(5).map { String(format: "%@ %.1f", $0.word, $0.cost) }
                    .joined(separator: " | ")
                emit("  prev=\(prev ?? "-")  decision=\(decision)  SPACE-COMMITS=\(commit ?? "(literal kept)")")
                emit("    top: \(top)")
            }
        }
    }

    /// The "n where the space was meant" chains, across half lengths, to map
    /// exactly where SplitWordCorrector's guards stop the split today.
    private let nChains: [(typed: String, intended: String, prev: String?)] = [
        ("thisnworking",  "this working",  nil),
        ("keyboardnon",   "keyboard on",   "the"),
        ("imnhere",       "i'm here",      nil),
        ("sonwhat",       "so what",       nil),
        ("itnworks",      "it works",      nil),
        ("oknsee",        "ok see",        nil),
        ("wasnhoping",    "was hoping",    "i"),
        ("yeahnthanks",   "yeah thanks",   nil),
        ("gotnyou",       "got you",       "i"),
        ("seenyou",       "see you",       "gonna"),
        ("comenover",     "come over",     nil),
        ("hellonhow",     "hello how",     nil),
        // Multi-word chains (founder device report 2026-08-25: "Inamntesinf"
        // meant "I am testing"). Three words, one-letter parts, and one
        // two-edit repair — WordSegmenter territory.
        ("inamntesinf",   "i am testing",  nil),
        ("inamntesting",  "i am testing",  nil),
        ("iamnhere",      "i am here",     nil),
        ("hownarenyou",   "how are you",   nil),
        ("whatntimenisnit", "what time is it", nil),
    ]

    func testNChainSplits() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AURA_EVAL"] == "1",
                          "diagnostic; run with AURA_EVAL=1")
        let (lexicon, lm) = try loadRealCorrector()
        let (keyboard, frames) = qwerty()

        emit("\n### n-chain splits")
        for (typed, intended, prev) in nChains {
            let taps = centerTaps(for: typed, frames: frames)
            let decision = TapAwareCorrector.decide(
                literal: typed, taps: taps, keyboard: taps == nil ? nil : keyboard,
                previousWord: prev, lexicon: lexicon, languageModel: lm)
            let commit = TapAwareCorrector.barCommitTarget(
                literal: typed, decision: decision,
                literalIsKnownWord: lexicon.rank(of: typed.lowercased()) != nil)
            let got = commit ?? "(kept)"
            let verdict = got.lowercased() == intended ? "OK " : "MISS"
            emit("  \(verdict)  \(typed) -> \(got)   (want: \(intended))")
        }
    }
}

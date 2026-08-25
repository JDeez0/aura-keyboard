//
//  AutocorrectEvalHarnessTests.swift
//  AuraKeyboardTests
//
//  End-to-end autocorrect evaluation against the REAL shipped data (82k lexicon
//  + n-gram LM), reproducing on-device behaviour: it synthesizes taps at the
//  EXACT key centers of what the user typed (a "knowledge error" — the user hit
//  precisely the keys they intended, they just don't know the spelling), then
//  runs the whole TapAwareCorrector and classifies the outcome. This is the tool
//  for tuning the noisy channel safely (docs/research/autocorrect-sota-2026.md
//  §4): it reports BOTH correction rate (did typos get fixed?) AND valid-word
//  breakage (did correctly-typed words get flipped?), so a change can be judged
//  against the hard "don't break valid words" constraint instead of by eyeballing
//  a handful of words on a phone.
//
//  Heavy (loads ~2 MB of data); gated behind AURA_EVAL=1 so it doesn't tax the
//  normal commit gate. Run with:  AURA_EVAL=1 swift test --filter AutocorrectEval
//

import XCTest
@testable import AuraKeyboard

final class AutocorrectEvalHarnessTests: XCTestCase {

    /// Harness output. Everything printed here is synthetic, hardcoded test
    /// corpus (the misspelling/valid-word lists in this file) plus aggregate
    /// counts — it never touches user text, so the console-output rule is moot.
    private func emit(_ s: String) {
        // privacy-guard: allow PG002 test harness prints only synthetic hardcoded corpus, never user text
        print(s)
    }

    // MARK: Real data, loaded from the source tree (not a bundle)

    /// Directory holding lexicon-en.txt / unigram-en.txt / bigram-en.txt — the
    /// keyboard source dir, two levels up from this test file.
    private func dataDir() -> URL {
        URL(fileURLWithPath: #filePath)          // …/ios/KeyboardTests/AutocorrectEvalHarnessTests.swift
            .deletingLastPathComponent()          // …/ios/KeyboardTests
            .deletingLastPathComponent()          // …/ios
    }

    private func loadRealCorrector() throws -> (lexicon: Lexicon, lm: ContextLanguageModel) {
        let dir = dataDir()
        let lexText = try String(contentsOf: dir.appendingPathComponent("lexicon-en.txt"), encoding: .utf8)
        let uniText = try String(contentsOf: dir.appendingPathComponent("unigram-en.txt"), encoding: .utf8)
        let biText  = try String(contentsOf: dir.appendingPathComponent("bigram-en.txt"), encoding: .utf8)
        let lexicon = LexiconLoader.parse(lexText)
        let lm = LanguageModelLoader.parse(unigram: uniText, bigram: biText)
        return (lexicon, lm)
    }

    // MARK: Synthetic taps at exact key centers (reproduces device typing)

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

    /// Taps at the exact center of each letter's key — what a user who knows which
    /// keys to press but not the spelling produces.
    private func centerTaps(for word: String, frames: [Character: LayoutRect]) -> [TouchDecoder.Point]? {
        var taps: [TouchDecoder.Point] = []
        for ch in word.lowercased() {
            guard let f = frames[ch] else { return nil }   // non-letter → can't synthesize
            taps.append((x: f.x + f.width / 2, y: f.y + f.height / 2))
        }
        return taps
    }

    // MARK: Corpora

    /// (typed, intended) knowledge-error pairs — the founder's failing words plus
    /// the canonical hard misspellings (transposition, doubled letters, vowel
    /// swaps, phonetic). These are spelling errors, NOT fat-finger errors.
    private let misspellings: [(typed: String, intended: String)] = [
        ("awsome", "awesome"),
        ("wirb", "with"), ("wnet", "went"), ("existance", "existence"),
        ("accomodate", "accommodate"), ("recieve", "receive"), ("seperate", "separate"),
        ("definately", "definitely"), ("occured", "occurred"), ("tommorow", "tomorrow"),
        ("goverment", "government"), ("neccessary", "necessary"), ("embarass", "embarrass"),
        ("occassion", "occasion"), ("untill", "until"), ("wich", "which"),
        ("thier", "their"), ("freind", "friend"), ("beleive", "believe"),
        ("wierd", "weird"), ("acheive", "achieve"), ("calender", "calendar"),
        ("collegue", "colleague"), ("enviroment", "environment"), ("finaly", "finally"),
        ("gaurd", "guard"), ("harrass", "harass"), ("independant", "independent"),
        ("liason", "liaison"), ("maintainance", "maintenance"), ("priviledge", "privilege"),
    ]

    /// Correctly-typed real words that MUST survive unchanged (the founder's core
    /// rule). Mix of common and less-common. Breakage here is the hard constraint.
    private let mustNotChange = [
        "the", "his", "are", "you", "how", "was", "with", "this", "have", "friend",
        "went", "receive", "believe", "their", "weird", "government", "until", "which",
        "about", "there", "would", "people", "because", "through", "really", "little",
        "cat", "dog", "run", "top", "read", "well", "form", "part", "fact", "case",
        // Founder-reported real-word flips (2026-08-12): rarer valid words one
        // neighbour-key edit from very common ones. The absolute rule: a real
        // word is never auto-corrected.
        "witty", "fable", "mire", "wit", "thy", "ode", "lore",
        // Founder's 2026-08-25 error report: texting register + brands. These
        // were OOV and got mangled (gmail->goal, tryna->trans, yo->to,
        // dyk->day, finna->final, ai->air, rly->ray, hella->hell). Now lexicon
        // vocabulary via extend_lexicon_texting.py — this is the permanent
        // gate that they stay protected.
        "gmail", "tryna", "yo", "dyk", "finna", "ai", "rly", "hella",
        "yall", "ig", "sm", "welp", "rizz", "venmo", "chatgpt", "sus",
        "ofc", "wdym", "srsly", "tmrw", "abt", "ppl",
    ]

    /// (typed, wanted) dropped-apostrophe contractions. Restoration only works
    /// for contractions the lexicon contains, so this also gates the
    /// contraction block in extend_lexicon_texting.py ("mustve"->"muscle" was
    /// the founder's 2026-08-25 report).
    private let contractionRestorations: [(typed: String, wanted: String)] = [
        ("mustve", "must've"), ("wouldve", "would've"), ("shouldve", "should've"),
        ("couldve", "could've"), ("mightve", "might've"), ("thatd", "that'd"),
        ("thatll", "that'll"), ("itd", "it'd"), ("itll", "it'll"),
        ("howd", "how'd"), ("whered", "where'd"), ("whens", "when's"),
        ("oclock", "o'clock"), ("maam", "ma'am"), ("theyd", "they'd"),
        ("youre", "you're"), ("im", "I'm"),   // pre-existing behaviour, kept honest
    ]

    func testContractionRestorations() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AURA_EVAL"] == "1",
                          "heavy eval harness; run with AURA_EVAL=1")
        let (lexicon, lm) = try loadRealCorrector()
        let (keyboard, frames) = qwerty()
        for (typed, wanted) in contractionRestorations {
            let taps = centerTaps(for: typed, frames: frames)
            let decision = TapAwareCorrector.decide(
                literal: typed, taps: taps, keyboard: taps == nil ? nil : keyboard,
                previousWord: nil, lexicon: lexicon, languageModel: lm)
            XCTAssertEqual(decision, .autocorrect(wanted),
                           "\(typed) should restore to \(wanted), got \(decision)")
        }
        // "yall" is deliberately a WORD (texting register), so it must NOT
        // restore to "y'all" — the stripped-form-is-a-word exclusion.
        let yall = TapAwareCorrector.decide(
            literal: "yall", taps: centerTaps(for: "yall", frames: frames),
            keyboard: keyboard, previousWord: nil, lexicon: lexicon, languageModel: lm)
        XCTAssertEqual(yall, .leaveLiteral, "yall is vocabulary, not a dropped apostrophe")
    }

    // MARK: Evaluation

    private struct Report: CustomStringConvertible {
        var correctedRight = 0, correctedWrong = 0, notCorrected = 0
        var broken: [String] = []
        var total = 0, validTotal = 0
        var wrongExamples: [String] = []
        var missedExamples: [String] = []
        var description: String {
            let cr = Double(correctedRight) / Double(max(1, total)) * 100
            let cw = Double(correctedWrong) / Double(max(1, total)) * 100
            let nc = Double(notCorrected) / Double(max(1, total)) * 100
            let br = Double(broken.count) / Double(max(1, validTotal)) * 100
            return """
            === Autocorrect eval ===
            Misspellings (\(total)):  fixed \(correctedRight) (\(String(format: "%.0f", cr))%)  \
            wrong \(correctedWrong) (\(String(format: "%.0f", cw))%)  \
            missed \(notCorrected) (\(String(format: "%.0f", nc))%)
              missed e.g.: \(missedExamples.prefix(8).joined(separator: ", "))
              wrong  e.g.: \(wrongExamples.prefix(8).joined(separator: ", "))
            Valid words (\(validTotal)):  BROKEN \(broken.count) (\(String(format: "%.0f", br))%) -> \(broken.prefix(12).joined(separator: ", "))
            """
        }
    }

    private func evaluate(parameters: WordCorrectionDecider.Parameters,
                          penalties: SpatialWordScorer.Penalties = .default) throws -> Report {
        let (lexicon, lm) = try loadRealCorrector()
        let (keyboard, frames) = qwerty()
        var report = Report()

        // Scored on `barCommitTarget`, not the raw decision — since the
        // wider-net policy shipped, what SPACE ACTUALLY COMMITS is the decision
        // plus the suggest-band-within-cap rule, and breakage must be measured
        // against that (a valid word landing in the suggest band would be real
        // on-device breakage a decision-only score can't see).
        report.total = misspellings.count
        for (typed, intended) in misspellings {
            let taps = centerTaps(for: typed, frames: frames)
            let decision = TapAwareCorrector.decide(
                literal: typed, taps: taps, keyboard: taps == nil ? nil : keyboard,
                previousWord: nil, lexicon: lexicon, languageModel: lm,
                parameters: parameters, penalties: penalties)
            switch TapAwareCorrector.barCommitTarget(
                literal: typed, decision: decision,
                literalIsKnownWord: lexicon.rank(of: typed.lowercased()) != nil) {
            case .some(let w) where w.lowercased() == intended:
                report.correctedRight += 1
            case .some(let w):
                report.correctedWrong += 1
                report.wrongExamples.append("\(typed)->\(w) (want \(intended))")
            case .none:
                report.notCorrected += 1
                report.missedExamples.append("\(typed) (want \(intended))")
            }
        }

        report.validTotal = mustNotChange.count
        for word in mustNotChange {
            let taps = centerTaps(for: word, frames: frames)
            let decision = TapAwareCorrector.decide(
                literal: word, taps: taps, keyboard: taps == nil ? nil : keyboard,
                previousWord: nil, lexicon: lexicon, languageModel: lm,
                parameters: parameters, penalties: penalties)
            if let w = TapAwareCorrector.barCommitTarget(
                    literal: word, decision: decision,
                    literalIsKnownWord: lexicon.rank(of: word.lowercased()) != nil),
               w.lowercased() != word {
                report.broken.append("\(word)->\(w)")
            }
        }
        return report
    }

    /// Sweep the word-initial mismatch penalty: it must fix the "awsome"→"some"
    /// class (a short common word stealing a typo whose typed prefix pointed
    /// elsewhere) without costing fixes elsewhere or breaking valid words.
    func testSweepInitialCharMismatchPenalty() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AURA_EVAL"] == "1",
                          "heavy eval harness; run with AURA_EVAL=1")
        let original = TapAwareCorrector.initialCharMismatchPenalty
        defer { TapAwareCorrector.initialCharMismatchPenalty = original }
        for penalty in [0.0, 6.0, 9.0, 12.0, 15.0, 20.0] {
            TapAwareCorrector.initialCharMismatchPenalty = penalty
            let report = try evaluate(parameters: .default)
            emit("initialPenalty=\(penalty)  fixed=\(report.correctedRight)/\(report.total) wrong=\(report.correctedWrong) missed=\(report.notCorrected) BROKEN=\(report.broken.count) \(report.wrongExamples.prefix(4).joined(separator: ", "))")
        }
    }

    /// HARD GATE for the wider-net space-commit policy at shipped parameters:
    /// suggest-band commits must not break a single validly-typed word.
    func testWiderNetCommitPolicy_zeroValidWordBreakage() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AURA_EVAL"] == "1",
                          "heavy eval harness; run with AURA_EVAL=1")
        let report = try evaluate(parameters: .default)
        emit("\n[wider-net commit policy, shipped params]\n\(report)\n")
        XCTAssertEqual(report.broken.count, 0,
                       "suggest-band commit broke valid words: \(report.broken)")
    }

    // MARK: Tests

    func testBaselineAutocorrectQuality() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AURA_EVAL"] == "1",
                          "heavy eval harness; run with AURA_EVAL=1")
        let report = try evaluate(parameters: .default)
        emit("\n[params: default lmWeight=1.0 margin=4.0 guardW=\(TapAwareCorrector.realWordGuardWeight)]\n\(report)\n")
        // No hard assertion yet — this is the tuning baseline. Breakage MUST stay low though.
        XCTAssertLessThanOrEqual(report.broken.count, report.validTotal / 10,
                                 "valid-word breakage too high: \(report.broken)")
    }

    /// The same hard misspellings, each with a natural preceding word so the
    /// bigram context is exercised (as it is on-device). Tests whether context
    /// resolves the "wrong" corrections a context-free decode makes.
    private let misspellingsInContext: [(prev: String, typed: String, intended: String)] = [
        ("so", "awsome", "awesome"),
        ("go", "wirb", "with"), ("i", "wnet", "went"), ("its", "existance", "existence"),
        ("can", "accomodate", "accommodate"), ("please", "recieve", "receive"),
        ("keep", "seperate", "separate"), ("its", "definately", "definitely"),
        ("it", "occured", "occurred"), ("see", "tommorow", "tomorrow"),
        ("the", "goverment", "government"), ("its", "neccessary", "necessary"),
        ("dont", "embarass", "embarrass"), ("special", "occassion", "occasion"),
        ("wait", "untill", "until"), ("of", "wich", "which"),
        ("meet", "thier", "their"), ("my", "freind", "friend"), ("i", "beleive", "believe"),
        ("so", "wierd", "weird"), ("to", "acheive", "achieve"), ("the", "calender", "calendar"),
        ("my", "collegue", "colleague"), ("the", "enviroment", "environment"),
        ("we", "finaly", "finally"), ("the", "gaurd", "guard"), ("dont", "harrass", "harass"),
        ("be", "independant", "independent"), ("the", "liason", "liaison"),
        ("car", "maintainance", "maintenance"), ("a", "priviledge", "privilege"),
    ]

    func testWithContextVsWithout() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AURA_EVAL"] == "1",
                          "heavy eval harness; run with AURA_EVAL=1")
        let (lexicon, lm) = try loadRealCorrector()
        let (keyboard, frames) = qwerty()
        for lmW in [2.0, 2.5, 3.0] {
            let params = WordCorrectionDecider.Parameters(lmWeight: lmW, autocorrectMargin: 4.0, suggestMargin: 1.0)
            var right = 0, wrong = 0, missed = 0
            var wrongEx: [String] = []
            for (prev, typed, intended) in misspellingsInContext {
                let taps = centerTaps(for: typed, frames: frames)
                let decision = TapAwareCorrector.decide(
                    literal: typed, taps: taps, keyboard: taps == nil ? nil : keyboard,
                    previousWord: prev, lexicon: lexicon, languageModel: lm, parameters: params)
                switch decision {
                case .autocorrect(let w) where w.lowercased() == intended: right += 1
                case .autocorrect(let w): wrong += 1; wrongEx.append("\(prev) \(typed)->\(w)")
                default: missed += 1
                }
            }
            let n = misspellingsInContext.count
            emit(String(format: "WITH-CONTEXT lm=%.1f  fixed=%d/%d(%.0f%%) wrong=%d missed=%d  %@",
                         lmW, right, n, Double(right)/Double(n)*100, wrong, missed,
                         wrongEx.prefix(8).joined(separator: ", ")))
        }
    }

    func testSweepLMWeightAndGuard_findZeroBreakagePoint() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AURA_EVAL"] == "1",
                          "heavy eval harness; run with AURA_EVAL=1")
        let (lexicon, lm) = try loadRealCorrector()
        let (keyboard, frames) = qwerty()
        let saved = TapAwareCorrector.realWordGuardWeight
        defer { TapAwareCorrector.realWordGuardWeight = saved }

        for gamma in [2.0, 4.0, 6.0, 8.0] {
            for lmW in [2.0, 2.5, 3.0] {
                TapAwareCorrector.realWordGuardWeight = gamma
                let params = WordCorrectionDecider.Parameters(lmWeight: lmW, autocorrectMargin: 4.0, suggestMargin: 1.0)
                // Fixed% measured WITH context (device reality).
                var right = 0, wrong = 0
                for (prev, typed, intended) in misspellingsInContext {
                    let taps = centerTaps(for: typed, frames: frames)
                    switch TapAwareCorrector.decide(literal: typed, taps: taps, keyboard: keyboard,
                                                    previousWord: prev, lexicon: lexicon, languageModel: lm, parameters: params) {
                    case .autocorrect(let w) where w.lowercased() == intended: right += 1
                    case .autocorrect: wrong += 1
                    default: break
                    }
                }
                // Breakage measured on valid words (context-free is the harder test).
                var broken: [String] = []
                for word in mustNotChange {
                    let taps = centerTaps(for: word, frames: frames)
                    if case .autocorrect(let w) = TapAwareCorrector.decide(
                        literal: word, taps: taps, keyboard: keyboard, previousWord: nil,
                        lexicon: lexicon, languageModel: lm, parameters: params), w.lowercased() != word {
                        broken.append("\(word)->\(w)")
                    }
                }
                let n = misspellingsInContext.count
                emit(String(format: "gamma=%.0f lm=%.1f  fixed=%d/%d(%.0f%%) wrong=%d  BROKEN=%d %@",
                             gamma, lmW, right, n, Double(right)/Double(n)*100, wrong,
                             broken.count, broken.prefix(6).joined(separator: ",")))
            }
        }
    }

    func testSweepLMWeightAndSpatialCap() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AURA_EVAL"] == "1",
                          "heavy eval harness; run with AURA_EVAL=1")
        // Sweep the spatial cap × LM weight. Goal: high fixed%, low wrong%, ~0
        // broken%. The cap lets the intended (near-in-edits) word compete; the LM
        // weight brings dictionary/frequency knowledge to bear on knowledge errors.
        for cap in [Double.infinity, 16.0, 12.0, 10.0, 8.0] {
            for lm in [1.5, 2.0, 2.5, 3.0] {
                let report = try evaluate(
                    parameters: .init(lmWeight: lm, autocorrectMargin: 4.0, suggestMargin: 1.0),
                    penalties: .init(substitutionCap: cap))
                let capStr = cap == .infinity ? "inf" : String(format: "%.0f", cap)
                let fixed = Double(report.correctedRight) / Double(max(1, report.total)) * 100
                let wrong = Double(report.correctedWrong) / Double(max(1, report.total)) * 100
                let missed = Double(report.notCorrected) / Double(max(1, report.total)) * 100
                let broken = report.broken.count
                emit(String(format: "cap=%@ lm=%.1f  fixed=%.0f%% wrong=%.0f%% missed=%.0f%% broken=%d %@",
                             capStr, lm, fixed, wrong, missed, broken, report.broken.prefix(6).joined(separator: ",")))
            }
        }
    }
}

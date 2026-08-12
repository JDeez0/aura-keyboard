//
//  TapAwareCorrector.swift
//  AuraKeyboard
//
//  Ties the autocorrect pieces into one decision: generate candidate words from
//  the lexicon, score each by where the finger actually landed (SpatialWord
//  Scorer) when taps are available, and hand them plus the context to the fused
//  two-regime decider (WordCorrectionDecider). This is the whole
//  "what should this typed word become" call the live keyboard makes on space/
//  punctuation — no length floor, context-driven, valid words protected.
//
//  PURE SWIFT — no UIKit. Testable on Linux. The controller supplies the tap
//  buffer + key geometry (from the layout) when it has them; when it doesn't
//  (prediction-bar pick, paste, a word typed before tap capture existed) the
//  spatial term degrades to an edit-distance proxy so the decision still runs.
//

import Foundation

public enum TapAwareCorrector {

    /// Cost per edit used as the spatial proxy when real taps aren't available.
    /// Roughly the scale of one key's spatial mismatch, so the decider's margins
    /// stay meaningful in both modes.
    static let proxyCostPerEdit: Double = 6.0

    /// Decide what the just-finished word should become.
    ///
    /// - Parameters:
    ///   - literal: the word the user typed.
    ///   - taps: raw tap points for the word, in the keyboard's coordinate space,
    ///     or nil if unavailable.
    ///   - keyboard: per-character key geometry for spatial scoring, or nil.
    ///   - previousWord: the word before it (left context for the LM), or nil.
    ///   - lexicon: candidate source + "is this a real word" (regime A/B).
    ///   - languageModel: the context signal.
    public static func decide(literal: String,
                              taps: [TouchDecoder.Point]?,
                              keyboard: SpatialWordScorer.Keyboard?,
                              previousWord: String?,
                              lexicon: Lexicon,
                              languageModel: ContextLanguageModel,
                              parameters: WordCorrectionDecider.Parameters = .default,
                              maxCandidates: Int = 6) -> CorrectionDecision {
        let lowered = literal.lowercased()
        guard !lowered.isEmpty, lowered.allSatisfy({ $0.isLetter }) else {
            return .leaveLiteral   // URLs, @handles, digits, punctuation — not ours to touch
        }

        // Candidate generation: the literal plus its lexicon neighbours. No
        // length floor — short words get candidates like any other. Distance 2 is
        // allowed for anything longer than 2 letters: badly-garbled short words
        // ("tvjs" → "this") are two substitutions from their target, and blocking
        // them at distance 1 is why they were never even generated. The two-regime
        // guard (WordCorrectionDecider) is what keeps this safe — a *valid* typed
        // word is still protected no matter how many neighbours exist; only OOV
        // typos are corrected freely. 1-2 letter tokens stay at distance 1 (a
        // 2-edit reach from a 2-letter word is noise, not a typo).
        let maxDistance = lowered.count <= 2 ? 1 : 2
        let neighbours = lexicon.neighbours(of: lowered, maxDistance: maxDistance, limit: maxCandidates)

        var seen: Set<String> = [lowered]
        var candidates: [WordCorrectionDecider.Candidate] = [
            .init(word: literal, spatialCost: spatialCost(of: literal, literal: literal,
                                                          taps: taps, keyboard: keyboard))
        ]
        for n in neighbours where !seen.contains(n.word) {
            seen.insert(n.word)
            candidates.append(.init(word: n.word,
                                    spatialCost: spatialCost(of: n.word, literal: literal,
                                                             taps: taps, keyboard: keyboard)))
        }

        guard candidates.count > 1 else { return .leaveLiteral }

        return WordCorrectionDecider.decide(
            literal: literal,
            literalIsRealWord: lexicon.contains(lowered),
            candidates: candidates,
            previousWord: previousWord,
            languageModel: languageModel,
            parameters: parameters)
    }

    /// Spatial cost of a candidate: the real Bayesian-touch score when taps and
    /// geometry are present, otherwise an edit-distance proxy against the literal
    /// (the literal scores 0 — it is what was typed).
    private static func spatialCost(of candidate: String,
                                    literal: String,
                                    taps: [TouchDecoder.Point]?,
                                    keyboard: SpatialWordScorer.Keyboard?) -> Double {
        if let taps, let keyboard, !taps.isEmpty {
            return SpatialWordScorer.spatialCost(of: candidate, taps: taps, keyboard: keyboard)
        }
        let distance = EditDistance.damerauLevenshtein(Array(literal.lowercased()),
                                                       Array(candidate.lowercased()),
                                                       cutoff: literal.count + candidate.count)
        return Double(distance) * proxyCostPerEdit
    }
}

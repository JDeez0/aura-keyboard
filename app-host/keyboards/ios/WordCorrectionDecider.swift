//
//  WordCorrectionDecider.swift
//  AuraKeyboard
//
//  The autocorrect decision, for words of ANY length, with NO length floor —
//  the fused noisy-channel policy Gboard actually ships (Ouyang et al. 2017),
//  specified in docs/research/autocorrect-context-policy.md.
//
//    cost(w) = spatial(w) + λ·(−log P(w|context)) + literalGuard(w)
//    Δ = cost(literal) − min_w cost(w)
//      Δ > θ_correct  → autocorrect ;  θ_suggest < Δ ≤ θ_correct → suggest ;  else leave
//
//  `literalGuard` is a single ADDITIVE cost applied to every candidate that is not
//  the literal — the cost of correcting AWAY from what the user typed. This is
//  exactly Gboard's design (Ouyang et al. 2017 §4.1: "an additional cost for
//  correcting away from an already valid word"), NOT a two-regime switch. The
//  caller (`TapAwareCorrector`) sizes it by how COMMON the literal is:
//    • OOV literal ("hiw", "wirb"): guard = 0 → context corrects freely at every
//      length ("hiw are" → "how are").
//    • rare valid word ("mire"): guard is SMALL → a much more common spatial
//      neighbour ("more") can win. Big keyboards do this; a binary "never flip a
//      real word" guard was the bug that blocked it.
//    • common valid word ("his", "the"): guard is LARGE → never flipped on
//      probability alone ("his are" stays "his are"). Context disambiguates typos;
//      it does not enforce grammar.
//  Monotonic in frequency, one term does both jobs — see
//  docs/research/autocorrect-sota-2026.md.
//
//  PURE SWIFT — no UIKit. Testable on Linux. Callers supply the candidate words
//  with their spatial costs (from SpatialWordScorer) — INCLUDING the literal —
//  the context language model, and whether the literal is a dictionary word.
//

import Foundation

/// What to do with the word the user just finished typing.
public enum CorrectionDecision: Equatable, Sendable {
    /// Keep exactly what was typed.
    case leaveLiteral
    /// Offer this as a revertable suggestion, but do not replace the literal.
    case suggest(String)
    /// Replace the literal with this word (still revertable on backspace).
    case autocorrect(String)
}

public enum WordCorrectionDecider {

    /// Tunable weights. Day-one defaults chosen to match the policy's intent;
    /// the per-length-bucket eval harness sets the real values (F0.5, with a
    /// hard "valid-word false-correction rate must not rise" constraint).
    public struct Parameters: Equatable, Sendable {
        /// λ — how much the language model counts against the spatial evidence.
        public var lmWeight: Double
        /// θ_correct — margin the best candidate must beat the literal by to be
        /// auto-applied.
        public var autocorrectMargin: Double
        /// θ_suggest — smaller margin above which the candidate is surfaced as a
        /// suggestion without replacing the literal.
        public var suggestMargin: Double

        // lmWeight 3.0 + realWordGuardWeight 6.0 + zero-calibrated spatial +
        // initialCharMismatchPenalty 12, chosen on the eval harness
        // (AutocorrectEvalHarnessTests): best in-context fixed rate with the
        // fewest wrong corrections. Raising λ became risk-free once the
        // absolute never-flip-valid-words rule (TapAwareCorrector clamp) made
        // valid-word breakage structurally impossible.
        // See docs/research/autocorrect-sota-2026.md §4.
        public init(lmWeight: Double = 3.0,
                    autocorrectMargin: Double = 4.0,
                    suggestMargin: Double = 1.0) {
            self.lmWeight = lmWeight
            self.autocorrectMargin = autocorrectMargin
            self.suggestMargin = suggestMargin
        }

        public static let `default` = Parameters()
    }

    /// One candidate word and the spatial cost of the taps producing it
    /// (`SpatialWordScorer.spatialCost`). The literal the user typed must be one
    /// of these — it is the thing every correction is measured against.
    public struct Candidate: Equatable, Sendable {
        public let word: String
        public let spatialCost: Double
        public init(word: String, spatialCost: Double) {
            self.word = word
            self.spatialCost = spatialCost
        }
    }

    /// A candidate with its fused total cost, for callers that need the whole
    /// ordering (the suggestion bar shows the runners-up, not just the winner).
    public struct RankedCandidate: Equatable, Sendable {
        public let word: String
        public let cost: Double
        public init(word: String, cost: Double) {
            self.word = word
            self.cost = cost
        }
    }

    /// Decide what to do with `literal`, given the spatially-scored candidates,
    /// the left context, and the additive `literalGuard` — the cost of correcting
    /// away from the literal, which the caller has already sized by how common the
    /// literal is (0 for OOV, small for rare words, large for common words).
    public static func decide(literal: String,
                              literalGuard: Double,
                              candidates: [Candidate],
                              previousWord: String?,
                              languageModel: ContextLanguageModel,
                              parameters: Parameters = .default) -> CorrectionDecision {
        rank(literal: literal, literalGuard: literalGuard, candidates: candidates,
             previousWord: previousWord, languageModel: languageModel,
             parameters: parameters).decision
    }

    /// `decide` plus the full cheapest-first ordering it was derived from. The
    /// decision and the bar MUST come from the same computation — the bar is a
    /// preview of what space will do, and two separately-tuned rankings would
    /// let them disagree.
    public static func rank(literal: String,
                            literalGuard: Double,
                            candidates: [Candidate],
                            previousWord: String?,
                            languageModel: ContextLanguageModel,
                            parameters: Parameters = .default)
        -> (decision: CorrectionDecision, ranked: [RankedCandidate]) {
        guard !candidates.isEmpty else { return (.leaveLiteral, []) }

        func cost(of candidate: Candidate) -> Double {
            let lm = -languageModel.logProbability(of: candidate.word, given: previousWord)
            let guardCost = (candidate.word == literal) ? 0 : literalGuard
            return candidate.spatialCost + parameters.lmWeight * lm + guardCost
        }

        let literalCost = candidates.first { $0.word == literal }.map(cost)
            // If the literal wasn't supplied as a candidate, score it with no
            // spatial cost (it exactly matches the taps by definition) — the
            // caller should include it, but be safe.
            ?? (parameters.lmWeight * -languageModel.logProbability(of: literal, given: previousWord))

        let ranked = candidates
            .map { RankedCandidate(word: $0.word, cost: cost(of: $0)) }
            .sorted { $0.cost < $1.cost }
        let best = ranked[0]

        if best.word == literal { return (.leaveLiteral, ranked) }

        let delta = literalCost - best.cost
        if delta > parameters.autocorrectMargin { return (.autocorrect(best.word), ranked) }
        if delta > parameters.suggestMargin { return (.suggest(best.word), ranked) }
        return (.leaveLiteral, ranked)
    }
}

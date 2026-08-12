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
//  The literal guard is the whole reason this is safe AND removes the length
//  floor. It branches on whether the user typed a real word:
//    • Regime A — literal is NOT a word (a typo like "hiw"): guard ≈ 0, so
//      context corrects freely at every length ("hiw are" → "how are").
//    • Regime B — literal IS a real word ("his"): guard is large, so context
//      can never flip a validly-typed word on probability alone ("his are"
//      stays "his are"). Context disambiguates typos; it does not enforce
//      grammar. Real-word→real-word swaps belong only to a separate, tightly
//      gated homophone module, never here.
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
        /// γ_real — the cost of correcting away from a *valid typed word*
        /// (Regime B). Large by design: no LM gap between two real words should
        /// flip a word the user spelled correctly.
        public var realWordGuard: Double
        /// χ — the cost of correcting away from a *non-word typo* (Regime A).
        /// Near zero: there is no valid intent to protect.
        public var oovGuard: Double
        /// θ_correct — margin the best candidate must beat the literal by to be
        /// auto-applied.
        public var autocorrectMargin: Double
        /// θ_suggest — smaller margin above which the candidate is surfaced as a
        /// suggestion without replacing the literal.
        public var suggestMargin: Double

        public init(lmWeight: Double = 1.0,
                    realWordGuard: Double = 30.0,
                    oovGuard: Double = 0.0,
                    autocorrectMargin: Double = 4.0,
                    suggestMargin: Double = 1.0) {
            self.lmWeight = lmWeight
            self.realWordGuard = realWordGuard
            self.oovGuard = oovGuard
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

    /// Decide what to do with `literal`, given the spatially-scored candidates,
    /// the left context, and whether the literal is itself a dictionary word.
    public static func decide(literal: String,
                              literalIsRealWord: Bool,
                              candidates: [Candidate],
                              previousWord: String?,
                              languageModel: ContextLanguageModel,
                              parameters: Parameters = .default) -> CorrectionDecision {
        guard !candidates.isEmpty else { return .leaveLiteral }

        // The guard for correcting AWAY from the literal depends on whether the
        // literal is a real word — not on the candidate. Regime B (real word)
        // gets the large guard; Regime A (typo) gets ~none.
        let guardForCorrecting = literalIsRealWord ? parameters.realWordGuard : parameters.oovGuard

        func cost(of candidate: Candidate) -> Double {
            let lm = -languageModel.logProbability(of: candidate.word, given: previousWord)
            let guardCost = (candidate.word == literal) ? 0 : guardForCorrecting
            return candidate.spatialCost + parameters.lmWeight * lm + guardCost
        }

        let literalCost = candidates.first { $0.word == literal }.map(cost)
            // If the literal wasn't supplied as a candidate, score it with no
            // spatial cost (it exactly matches the taps by definition) — the
            // caller should include it, but be safe.
            ?? (parameters.lmWeight * -languageModel.logProbability(of: literal, given: previousWord))

        var best = candidates[0]
        var bestCost = cost(of: best)
        for candidate in candidates.dropFirst() {
            let c = cost(of: candidate)
            if c < bestCost { bestCost = c; best = candidate }
        }

        if best.word == literal { return .leaveLiteral }

        let delta = literalCost - bestCost
        if delta > parameters.autocorrectMargin { return .autocorrect(best.word) }
        if delta > parameters.suggestMargin { return .suggest(best.word) }
        return .leaveLiteral
    }
}

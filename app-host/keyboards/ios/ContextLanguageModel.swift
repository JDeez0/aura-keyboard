//
//  ContextLanguageModel.swift
//  AuraKeyboard
//
//  The context signal for autocorrect: how likely a word is given the word
//  before it. This is what lets Aura correct words of ANY length safely —
//  "hiw are" → "how are" because P("how" | context) beats P("his"), so the
//  crude "don't correct words under 4 letters" floor can be replaced by a
//  real, context-driven decision (docs/research/autocorrect-master-plan.md and
//  the context/all-length research).
//
//  PURE SWIFT — no UIKit. Testable on Linux. This file is the model + lookup
//  structure; the fused correction *decision* (spatial cost + this LM +
//  literal-guard + margin) and the real n-gram data (a pruned, quantized
//  Google-Ngram-class table — licensing cleared for permissive sources, see
//  docs/research/lexicon-licensing.md) layer on top. The interface is stable so
//  the data source and the neural rescorer can slot in without reshaping callers.
//
//  Scores are natural-log probabilities: higher (closer to 0) = more likely.
//

import Foundation

/// Scores a word in context. An autocorrect decision combines this with the
/// spatial cost of the taps and a guard against overriding a valid typed word.
public protocol ContextLanguageModel {
    /// `log P(word | previousWord)`. `previousWord` is nil at the start of input
    /// (or when the preceding token isn't a word). Falls back to a unigram prior,
    /// then to a fixed floor for out-of-vocabulary words, so it is always finite.
    func logProbability(of word: String, given previousWord: String?) -> Double
}

/// A word bigram model with unigram backoff — the pragmatic, compact on-device
/// context model. `log P(w | prev)` from a bigram table when present, otherwise
/// the unigram `log P(w)` minus a backoff penalty, otherwise an OOV floor.
public struct BigramLanguageModel: ContextLanguageModel {

    /// Bigram key kept as a single joined string so the table is one dictionary
    /// (a nested `[String: [String: Double]]` costs more and buys nothing here).
    /// The unit separator can't appear in a word, so joining is unambiguous.
    @usableFromInline static let separator: Character = "\u{1f}"

    private let unigram: [String: Double]      // log P(w)
    private let bigram: [String: Double]        // log P(w | prev), key = "prev␟w"
    private let backoffPenalty: Double          // subtracted when backing off bigram→unigram
    private let oovLogProbability: Double        // floor for words in neither table

    public init(unigramLogProbabilities: [String: Double],
                bigramLogProbabilities: [String: Double],
                backoffPenalty: Double = 2.0,
                oovLogProbability: Double = -20.0) {
        self.unigram = unigramLogProbabilities
        self.bigram = bigramLogProbabilities
        self.backoffPenalty = backoffPenalty
        self.oovLogProbability = oovLogProbability
    }

    /// Build a bigram key from a previous word and a word.
    @inlinable public static func key(_ previous: String, _ word: String) -> String {
        previous + String(separator) + word
    }

    public func logProbability(of word: String, given previousWord: String?) -> Double {
        let w = word.lowercased()
        if let previous = previousWord?.lowercased() {
            if let p = bigram[Self.key(previous, w)] { return p }
        }
        if let u = unigram[w] { return u - backoffPenalty }
        return oovLogProbability
    }
}

/// A no-op model: every word is equally (un)likely. Lets the decision layer run
/// on spatial evidence alone before the real n-gram data is wired in, and is the
/// safe default when no model is loaded.
public struct UniformLanguageModel: ContextLanguageModel {
    public init() {}
    public func logProbability(of word: String, given previousWord: String?) -> Double { 0 }
}

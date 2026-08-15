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
/// Distinguishes a probability backed by real observed context from one the
/// model had to invent by backing off.
///
/// `logProbability` always returns a number, so a caller cannot tell the
/// difference between "the corpus saw this pair a thousand times" and "I have
/// never seen this word after that one, here is its standalone frequency minus
/// a constant". For ranking spelling candidates that is fine. For overruling a
/// word the user correctly typed it is not: acting on a backed-off estimate is
/// acting on no evidence at all, which is exactly how a confusion-pair feature
/// turns into a machine for rewriting words people meant.
public protocol ContextEvidenceProviding {
    /// The probability of `word` after `previousWord`, or nil when the model
    /// has no actual contextual evidence and would be guessing.
    func contextualLogProbability(of word: String, given previousWord: String?) -> Double?
}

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

    /// Contraction → the word its expansion starts with ("we're" → "we").
    /// Empty when the caller supplies no contractions. See `contractionHead`.
    private let contractionHeads: [String: String]

    public init(unigramLogProbabilities: [String: Double],
                bigramLogProbabilities: [String: Double],
                backoffPenalty: Double = 2.0,
                oovLogProbability: Double = -20.0) {
        self.unigram = unigramLogProbabilities
        self.bigram = bigramLogProbabilities
        self.backoffPenalty = backoffPenalty
        self.oovLogProbability = oovLogProbability

        var heads: [String: String] = [:]
        for word in unigramLogProbabilities.keys where word.contains("'") {
            if let head = Self.contractionHead(of: word) { heads[word] = head }
        }
        self.contractionHeads = heads
    }

    /// The word a contraction's expansion begins with, which is what governs
    /// how it attaches to the word on its left: "we're" behaves like "we",
    /// "didn't" like "did".
    ///
    /// Needed because the bigram table contains NO contractions at all — the
    /// SymSpell bigram corpus they came from has none — while their
    /// apostrophe-less twins have hundreds of entries each. So every
    /// contraction fell back to `unigram − backoff` while "were", "your" and
    /// "its" got real context probabilities, and context therefore preferred
    /// the wrong word every single time (measured 2026-08-14: "that you're"
    /// lost to "your" by 6.9 nats, "know it's" to "its" by 5.8). Any
    /// context-driven choice between a contraction and its twin was reading a
    /// table rigged against the contraction.
    static func contractionHead(of contraction: String) -> String? {
        let word = contraction.lowercased()
        // Negations contract the auxiliary, not the pronoun: didn't → did.
        if word.hasSuffix("n't") {
            let stem = String(word.dropLast(3))
            // Three stems are not themselves words.
            switch stem {
            case "wo": return "will"
            case "ca": return "can"
            case "sha": return "shall"
            default: return stem.isEmpty ? nil : stem
            }
        }
        guard let apostrophe = word.firstIndex(of: "'") else { return nil }
        let head = String(word[word.startIndex..<apostrophe])
        return head.isEmpty ? nil : head
    }

    /// Build a bigram key from a previous word and a word.
    @inlinable public static func key(_ previous: String, _ word: String) -> String {
        previous + String(separator) + word
    }

    public func logProbability(of word: String, given previousWord: String?) -> Double {
        let w = word.lowercased()
        if let previous = previousWord?.lowercased() {
            if let p = bigram[Self.key(previous, w)] { return p }
            // No entry, and none can exist for a contraction. Score it by how
            // its expansion's first word attaches instead — "we're" after
            // "think" is as likely as "we" after "think". Verified on the
            // shipped tables 2026-08-14: this decides 8/8 of the reported
            // confusions correctly against 5/8 before, INCLUDING the negatives
            // it must not touch ("we were", "of your", "of its").
            if let head = contractionHeads[w], let p = bigram[Self.key(previous, head)] {
                return p
            }
        }
        if let u = unigram[w] { return u - backoffPenalty }
        return oovLogProbability
    }
}

extension BigramLanguageModel: ContextEvidenceProviding {

    /// Real evidence only: a direct bigram, or — for a contraction, which this
    /// table can never contain directly — the bigram for the word its expansion
    /// starts with. Anything that would fall through to unigram backoff returns
    /// nil, so callers that need certainty abstain instead of guessing.
    public func contextualLogProbability(of word: String, given previousWord: String?) -> Double? {
        guard let previous = previousWord?.lowercased() else { return nil }
        let w = word.lowercased()
        if let p = bigram[Self.key(previous, w)] { return p }
        if let head = contractionHeads[w], let p = bigram[Self.key(previous, head)] { return p }
        return nil
    }
}

/// A no-op model: every word is equally (un)likely. Lets the decision layer run
/// on spatial evidence alone before the real n-gram data is wired in, and is the
/// safe default when no model is loaded.
/// Wraps a language model so words it has never seen are scored from their
/// LEXICON rank instead of a flat out-of-vocabulary floor.
///
/// The shipped unigram table holds 10k words; the lexicon holds 82,874. Every
/// word in the 72k gap scored `oovLogProbability` (-20) — the same as a random
/// keysmash — which made them effectively uncorrectable-to no matter how well
/// they matched the typing. "awsome" became "assume" rather than "awesome"
/// purely because "assume" is in the small table and "awesome" is not (founder
/// report, 2026-08-14).
///
/// The estimate is Zipf's law, which is what a frequency-ranked word list
/// encodes: log P(rank) ~= -log(rank + 1) - c. It is deliberately never better
/// than a real observation — a word actually in the model always uses its
/// measured value.
public struct LexiconBackedLanguageModel: ContextLanguageModel {

    private let base: ContextLanguageModel
    private let lexicon: Lexicon
    private let floor: Double
    private let offset: Double

    /// - Parameters:
    ///   - offset: calibration constant `c`. 3.0 puts the most frequent word at
    ///     about -3, matching the scale of the measured unigram values.
    ///   - floor: what a word that is in neither table gets. Unchanged from the
    ///     base model's own floor, so genuine gibberish is still hopeless.
    public init(base: ContextLanguageModel, lexicon: Lexicon,
                offset: Double = 5.0, floor: Double = -20.0) {
        self.base = base
        self.lexicon = lexicon
        self.floor = floor
        self.offset = offset
    }

    public func logProbability(of word: String, given previousWord: String?) -> Double {
        let measured = base.logProbability(of: word, given: previousWord)
        // Only rescue words the base model has genuinely never seen.
        guard measured <= floor else { return measured }
        guard let rank = lexicon.rank(of: word.lowercased()) else { return measured }
        return max(measured, -(log(Double(Int(rank) + 1)) + offset))
    }
}

extension LexiconBackedLanguageModel: ContextEvidenceProviding {
    /// Rank is a frequency prior, not contextual evidence, so it never counts
    /// as context — the confusion-set guard must not be fooled by it.
    public func contextualLogProbability(of word: String, given previousWord: String?) -> Double? {
        (base as? ContextEvidenceProviding)?
            .contextualLogProbability(of: word, given: previousWord)
    }
}

public struct UniformLanguageModel: ContextLanguageModel {
    public init() {}
    public func logProbability(of word: String, given previousWord: String?) -> Double { 0 }
}

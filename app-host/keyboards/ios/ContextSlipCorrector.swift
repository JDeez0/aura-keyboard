//
//  ContextSlipCorrector.swift
//  AuraKeyboard
//
//  "I van" -> "I can".
//
//  The absolute rule says a correctly-spelled word is never auto-corrected, and
//  it exists for good reasons ("witty" -> "with", "Fable" -> "table"). But a
//  finger that lands one key over produces a REAL WORD often enough that the
//  rule has a hole in it: c and v are neighbours, so "can" becomes "van" with a
//  single millimetre of drift, and no amount of spelling analysis can see the
//  mistake because nothing is misspelled (founder report, 2026-08-14).
//
//  What makes this tractable — and what the confusion-pair problem lacks — is
//  that there are TWO independent signals, and they have to agree:
//
//    1. GEOMETRY. The alternative differs by exactly one letter, and that
//       letter is an adjacent key. That is a physical slip, not a different
//       word someone chose. "can"/"van" qualifies; "can"/"man" does not, since
//       c and m are across the keyboard.
//    2. CONTEXT, one-sided and strong. The corpus has never seen the typed word
//       in this position, and sees the alternative here constantly.
//
//  Both thresholds below were measured against the shipped bigram table rather
//  than chosen. Across nine cases where the typed word was CORRECT, eight were
//  already safe on signal 2 alone; the one that was not — "a van", where
//  P(can | a) exists but is weak at -5.15 — is what sets the strength floor.
//  Every true positive measured is at -2.63 or better, so -4.0 separates them
//  with room on both sides:
//
//      i can    -1.53   fires        a van -> a can   -5.15   blocked
//      we can    0.00   fires
//      i could  -2.63   fires
//
//  This is deliberately the narrowest possible hole in the absolute rule. It
//  cannot reach a word of a different length, a letter across the keyboard, a
//  context the corpus has an opinion about, or a proper noun.
//

import Foundation

public enum ContextSlipCorrector {

    /// How far apart two keys may be and still count as a slip, in key widths.
    /// Immediate neighbours sit at 1.0–1.25; anything past this is a different
    /// letter someone meant to type.
    public static var maximumKeyDistance: Double = 1.5

    /// How strong the alternative's context evidence must be. Derived from the
    /// measurement above, not chosen: the only false positive in the danger set
    /// sits at -5.15 and the weakest true positive at -2.63.
    public static var minimumContextLogProbability: Double = -4.0

    /// How much more frequent the alternative must be overall, in nats. Stops a
    /// common word being replaced by a rare one that happens to have a bigram.
    public static var minimumFrequencyAdvantage: Double = 1.0

    /// How common the TYPED word must be for its absence from the bigram table
    /// to mean anything.
    ///
    /// The whole feature rests on "the corpus has never seen this pair", and
    /// that is only evidence when the corpus had a fair chance to see it. A
    /// 60,000-entry bigram table has no coverage of rank-17,000 words, so their
    /// absence is sparsity, not information. Without this guard the feature
    /// turned "a fable" into "a table" — reintroducing, in lower case, the
    /// exact failure the absolute rule was written to prevent (f and t are
    /// 1.25 key widths apart, and "table" is rank 549 against "fable" at
    /// 17,159). "van", the case this feature exists for, is rank 1,543.
    public static var maximumLiteralRank: Int32 = 5_000

    /// The word the user almost certainly meant, or nil to leave theirs alone.
    ///
    /// - Parameters:
    ///   - literal: the word typed — a REAL word, or this must not be called.
    ///   - previousWord: required. With no left context there is no evidence
    ///     and therefore no correction.
    ///   - lexicon: candidate source.
    ///   - model: must supply real contextual evidence, not a backed-off
    ///     estimate; a model that cannot tell the difference disables this
    ///     entirely, which is the correct failure mode.
    public static func correction(for literal: String,
                                  previousWord: String?,
                                  lexicon: Lexicon,
                                  model: ContextLanguageModel) -> String? {
        guard let previous = previousWord?.lowercased() else { return nil }
        guard let evidence = model as? ContextEvidenceProviding else { return nil }

        let lowered = literal.lowercased()
        // THREE LETTERS, not two. One substitution in a two-letter word changes
        // HALF of it, which is not "a finger landed a millimetre off" — it is a
        // different word. The measurement that set this: "id" after "i" became
        // "is" (founder report, 2026-08-15). Every guard passed honestly — d and
        // s are neighbours, "i id" is absent from the bigram table, "i is" is
        // not, "is" is far commoner — and the result was still a real word
        // silently replaced by another real word, which is the one thing this
        // product does not do. The two-letter vocabulary is almost entirely
        // function words a single substitution walks between ("on"/"in",
        // "as"/"at", "of"/"or", "he"/"be"), so there is no safe version of this
        // at that length.
        //
        // Same reasoning as the lone-letter rule in TapAwareCorrector, one step
        // less extreme: at length 1 edit distance carries no information at all;
        // at length 2 it carries half a word's worth, which is still too little
        // to overrule what someone actually typed. "van" -> "can", the case this
        // corrector exists for, is three.
        guard lowered.count >= 3, lowered.allSatisfy({ $0.isLetter }) else { return nil }

        // A capital mid-sentence is a name. Same guard as everywhere else.
        if literal.first?.isUppercase == true { return nil }

        // The typed word must be common enough that the corpus would have
        // covered it. See `maximumLiteralRank` — this is what stops "a fable".
        guard let literalRank = lexicon.rank(of: lowered),
              literalRank <= maximumLiteralRank else { return nil }

        // ONE-SIDED: the corpus must have no opinion about what was typed. If
        // it has seen this pair at all, the user is not making a mistake.
        guard evidence.contextualLogProbability(of: lowered, given: previous) == nil else {
            return nil
        }

        let literalFrequency = model.logProbability(of: lowered, given: nil)
        var best: (word: String, score: Double)?

        // Only same-length, single-substitution neighbours can be slips.
        for neighbour in lexicon.neighbours(of: lowered, maxDistance: 1, limit: 24)
        where neighbour.word.count == lowered.count && neighbour.word != lowered {
            let typed = Array(lowered), candidate = Array(neighbour.word)
            let differing = zip(typed, candidate).filter { $0 != $1 }
            guard differing.count == 1 else { continue }

            // GEOMETRY: the finger has to have been next door.
            guard let distance = QWERTYAdjacency.keyDistance(from: differing[0].0,
                                                             to: differing[0].1),
                  distance <= maximumKeyDistance else { continue }

            // CONTEXT: strong, and genuinely observed.
            guard let score = evidence.contextualLogProbability(of: neighbour.word,
                                                                given: previous),
                  score >= minimumContextLogProbability else { continue }

            // And the alternative must be the commoner word to begin with.
            let frequency = model.logProbability(of: neighbour.word, given: nil)
            guard frequency - literalFrequency >= minimumFrequencyAdvantage else { continue }

            if best == nil || score > best!.score { best = (neighbour.word, score) }
        }
        return best?.word
    }
}

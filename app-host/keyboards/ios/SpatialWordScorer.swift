//
//  SpatialWordScorer.swift
//  AuraKeyboard
//
//  Scores how well a sequence of raw taps is explained by a candidate word,
//  using *where the finger actually landed* — the noisy-channel spatial term
//  P(taps | word) — instead of only the letters the taps resolved to.
//
//  PURE SWIFT — no UIKit. Testable on Linux. This is the core of autocorrect
//  step 1 (docs/research/autocorrect-master-plan.md): the biggest single
//  quality lever, because a word corrector that ignores tap coordinates throws
//  away most of the evidence. VelociTap measured ~4x fewer errors for a
//  spatial+LM decoder (4.7% CER) vs snapping each tap to the nearest key
//  (20.2% CER) — that gap is what this recovers.
//
//  WHAT THIS DOES: given the buffered tap points for one word and the geometry
//  of the keys that type each character, it returns a cost (lower = more
//  likely) for a candidate word. The cost sums the Bayesian Touch Distance
//  (`TouchDecoder`, already validated) of each tap against the key of its
//  aligned letter, and pays fixed penalties for taps with no letter (an extra/
//  errant tap) or letters with no tap (an omitted key). Alignment is a small
//  Needleman-Wunsch DP so a single dropped or doubled keypress doesn't wreck
//  the score.
//
//  WHAT THIS DOESN'T DO (yet, by design — later roadmap steps): it is not the
//  language model (P(word | context)) — that is combined on top by the caller;
//  it is not the candidate *generator* (the lexicon proposes candidates, this
//  ranks them); and the insertion/deletion penalties here are day-one defaults
//  meant to be tuned against the offline eval harness (step 0), not final.
//

import Foundation

public enum SpatialWordScorer {

    /// The geometry the scorer needs: for each character a key can produce, the
    /// touch frame (slot) of that key in the current layout. Built at the UIKit
    /// boundary from the solved layout; kept as plain `LayoutRect` so this stays
    /// pure and testable.
    public struct Keyboard: Equatable, Sendable {
        public let keyFrames: [Character: LayoutRect]

        public init(keyFrames: [Character: LayoutRect]) {
            self.keyFrames = keyFrames
        }

        /// Look up a letter's key, case-insensitively (the keyboard is defined
        /// in lowercase; a candidate word may be capitalized).
        func frame(for character: Character) -> LayoutRect? {
            if let exact = keyFrames[character] { return exact }
            let lowered = Character(character.lowercased())
            return keyFrames[lowered]
        }
    }

    /// Tunable penalties for the parts of the alignment that aren't a tap↔letter
    /// match. In the same log-likelihood units as `TouchDecoder`'s distance, so
    /// they trade off directly against spatial evidence. Day-one defaults — the
    /// eval harness (roadmap step 0) is what sets these for real.
    public struct Penalties: Equatable, Sendable {
        /// A tap that aligns to no letter in the candidate — the user hit an
        /// extra key (fat-finger double, stray tap).
        public var insertion: Double
        /// A letter in the candidate that aligns to no tap — the user omitted a
        /// keypress (skipped a letter).
        public var deletion: Double
        /// Cost charged when an aligned letter has no key on this keyboard
        /// (e.g. an apostrophe in "don't" on a page without one). Large, so such
        /// a candidate is only chosen when nothing better fits — but finite, so
        /// it's not impossible.
        public var missingKey: Double
        /// Ceiling on a single tap↔letter match cost (Gboard's
        /// `min((Δx²+Δy²)/(2σ²), substitution_cost)`, Sivek & Riley 2022 eq. 2).
        /// A SPELLING error ("recieve") produces taps that land far from the
        /// correct word's keys; without a cap those few far taps dominate the
        /// score and a more-common but worse-fitting word wins ("their"→"the").
        /// Capping each mismatch keeps the decision a balance of edit-count,
        /// spatial fit AND language model instead of letting one far tap veto the
        /// right word. `.infinity` = uncapped (pre-cap behaviour). Tuned via the
        /// eval harness.
        public var substitutionCap: Double

        public init(insertion: Double = 8.0, deletion: Double = 8.0, missingKey: Double = 12.0,
                    substitutionCap: Double = .infinity) {
            self.insertion = insertion
            self.deletion = deletion
            self.missingKey = missingKey
            self.substitutionCap = substitutionCap
        }

        public static let `default` = Penalties()
    }

    /// The spatial cost of explaining `taps` as the word `candidate`. Lower is
    /// more likely. Combine with a language-model term and a literal-guard on
    /// top (the caller does that) to get the full autocorrect decision.
    ///
    /// - Parameters:
    ///   - candidate: a candidate word (any case).
    ///   - taps: the raw tap points, in the same coordinate space as the key
    ///     frames, in typing order.
    ///   - keyboard: per-character key geometry for the current layout.
    public static func spatialCost(of candidate: String,
                                   taps: [TouchDecoder.Point],
                                   keyboard: Keyboard,
                                   constants: TouchDecoder.Constants = .paperDefault,
                                   penalties: Penalties = .default) -> Double {
        let letters = Array(candidate)
        let n = taps.count
        let m = letters.count

        // Degenerate cases: no taps or no letters — pure insertions/deletions.
        if n == 0 { return Double(m) * penalties.deletion }
        if m == 0 { return Double(n) * penalties.insertion }

        // Precompute each letter's key frame (or nil → missingKey on match),
        // and each frame's BASELINE cost — what `TouchDecoder.distance` returns
        // for a tap dead-center on that key. The raw distance carries a
        // per-tap normalization constant, so without subtracting it every
        // matched tap taxes the candidate just for existing: a longer word
        // with six perfect matches scored WORSE than a shorter word that
        // ignored two of the user's taps ("awsome"→"some" beat "awesome";
        // same mechanism behind thier→the, occured→occur, liason→lion). With
        // the baseline removed, a perfect tap costs 0 and the cost measures
        // deviation — length stops being a penalty.
        let frames: [LayoutRect?] = letters.map { keyboard.frame(for: $0) }
        let baselines: [Double] = frames.map { frame in
            guard let frame else { return 0 }
            return TouchDecoder.distance(from: (x: frame.x + frame.width / 2,
                                                y: frame.y + frame.height / 2),
                                         to: frame, constants: constants)
        }

        // Needleman-Wunsch alignment of taps (rows) to letters (columns).
        // dp[i][j] = min cost to align the first i taps with the first j letters.
        // One row at a time to keep it O(m) memory.
        var previous = [Double](repeating: 0, count: m + 1)
        for j in 1...m { previous[j] = previous[j - 1] + penalties.deletion }

        var current = [Double](repeating: 0, count: m + 1)
        for i in 1...n {
            current[0] = Double(i) * penalties.insertion
            let tap = taps[i - 1]
            for j in 1...m {
                let matchCost: Double
                if let frame = frames[j - 1] {
                    // Cap the per-tap mismatch so a few far taps (a spelling error's
                    // transposition) can't veto an otherwise-better word, and
                    // subtract the key's baseline so a dead-center tap costs 0
                    // (see `baselines`).
                    let raw = TouchDecoder.distance(from: tap, to: frame, constants: constants)
                    matchCost = Swift.max(0, Swift.min(raw, penalties.substitutionCap) - baselines[j - 1])
                } else {
                    matchCost = penalties.missingKey
                }
                let match = previous[j - 1] + matchCost          // tap i ↔ letter j
                let insert = previous[j] + penalties.insertion    // tap i, no letter
                let delete = current[j - 1] + penalties.deletion  // letter j, no tap
                current[j] = Swift.min(match, Swift.min(insert, delete))
            }
            swap(&previous, &current)
        }
        return previous[m]
    }

    /// Rank `candidates` by spatial cost for the given taps, lowest cost first.
    /// A convenience over `spatialCost`; the caller still layers the language
    /// model and policy on top.
    public static func rank(_ candidates: [String],
                            taps: [TouchDecoder.Point],
                            keyboard: Keyboard,
                            constants: TouchDecoder.Constants = .paperDefault,
                            penalties: Penalties = .default) -> [(word: String, cost: Double)] {
        candidates
            .map { ($0, spatialCost(of: $0, taps: taps, keyboard: keyboard,
                                    constants: constants, penalties: penalties)) }
            .sorted { $0.1 < $1.1 }
            .map { (word: $0.0, cost: $0.1) }
    }
}

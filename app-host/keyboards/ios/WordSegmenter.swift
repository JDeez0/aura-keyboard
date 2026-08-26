//
//  WordSegmenter.swift
//  AuraKeyboard
//
//  Recovers MORE THAN TWO words typed as one.
//
//  Founder device report, 2026-08-25: "Inamntesinf" — meant "I am testing" —
//  was left standing. SplitWordCorrector structurally cannot reach it: it
//  considers exactly one cut, never allows a one-letter part ("i" is the most
//  common word in English and was unrepresentable), and its fuzzy budget is
//  one edit while "tesinf" -> "testing" needs two.
//
//  This is the general version: dynamic programming over the token, where a
//  parse is a sequence of words joined by either a MISSING space or a DROPPED
//  space-row letter (c/v/b/n/m — the keys bordering the space bar), scored by
//  word frequency plus penalties per extra word, per dropped letter, and per
//  fuzzy edit. It runs strictly AFTER SplitWordCorrector returned nothing, so
//  the measured two-word behaviour (and its 12/12 corpus) is untouched, and
//  only ever on out-of-vocabulary tokens the single-word corrector declined.
//
//  Precision guards, in the same spirit as the splitter's:
//   * one-letter parts are ONLY "i" and "a" — the two one-letter words;
//   * two-letter parts need the very-common rank (<= 300), longer parts the
//     ordinary part cap (<= 10k), both inherited from SplitWordCorrector;
//   * separators in a 3+-word parse must be space-row letters (or carry tap
//     evidence) — a dropped "q" is not a space slip;
//   * at most ONE fuzzy part per token, needing >= 4 typed letters, allowed
//     two edits only at >= 6 (that is "tesinf"), resolved word >= 4 letters;
//   * at most 4 words, token length 8...24.
//
//  PURE SWIFT — no UIKit, Linux-tested.
//

import Foundation

public enum WordSegmenter {

    // MARK: Tunables (statics so the eval harness can sweep them)

    public static let minimumTokenLength = 8
    public static let maximumTokenLength = 24
    public static let maximumWords = 4

    /// Cost of a word is log2(rank+2); these penalties are in the same units.
    /// An extra word must "pay for itself" by using commoner words than the
    /// alternatives; a dropped letter is cheap when the tap physically argued
    /// for space, moderate for a bare space-row letter.
    static var perExtraWordPenalty = 6.0
    static var dropPenaltyEvidence = 1.0
    static var dropPenaltySpaceRow = 4.0
    static var fuzzyEditPenalty = 9.0

    /// Separators in one token should all be the SAME mistake. A thumb whose
    /// space lands on n lands on n at every gap; "missed the space entirely
    /// here, hit n there" is two different physical errors in one word, which
    /// is possible but rarer. Without this, "inamntesinf" parsed as
    /// "in am testing" — the free missing-space join between "in" and "am"
    /// let the parse dodge one paid n-drop, beating the honest reading whose
    /// separators are uniformly the dropped n.
    static var mixedSeparatorPenalty = 6.0

    /// The two one-letter words. Nothing else at length 1 is ever a word.
    static let oneLetterWords: Set<String> = ["i", "a"]

    public struct Segmentation: Equatable, Sendable {
        public let words: [String]
        /// True when any part was repaired rather than read verbatim.
        public let usedFuzzy: Bool
        public var text: String { words.joined(separator: " ") }
    }

    /// How much a word-pair's language-model surprise costs, per nat. This is
    /// what separates "i am testing" from "in am testing": the word costs and
    /// drop penalties slightly favour the second, but "in am" is a pair the
    /// corpus has never seen while "i am" is one of the commonest bigrams in
    /// English. Frequency knows words; only the LM knows ORDER.
    static var lmPairWeight = 0.7
    /// Surprise cap, so one out-of-table word cannot veto a whole parse.
    static var lmSurpriseCap = 16.0

    /// The best multi-word reading of `literal`, or nil when no parse clears
    /// the guards. `literal` must be out of vocabulary (callers enforce it,
    /// same contract as SplitWordCorrector). `model` supplies word-order
    /// evidence (nil = frequency only); `previousWord` is the committed word
    /// before this token, as left context for the parse's first word.
    public static func segment(literal: String,
                               lexicon: Lexicon,
                               model: ContextLanguageModel? = nil,
                               previousWord: String? = nil,
                               likelySpaceSlipIndices: Set<Int> = []) -> Segmentation? {
        let chars = Array(literal.lowercased())
        let n = chars.count
        guard n >= minimumTokenLength, n <= maximumTokenLength else { return nil }

        struct State {
            var cost: Double
            var words: [String]
            var usedFuzzy: Bool
            /// The kind of the first separator seen — nil until one exists,
            /// "" for a missing space, the letter itself for a dropped key.
            var separatorKind: String?
        }

        /// The word a part reads as, with its cost — exact, apostrophe-
        /// restored, or (once per token) fuzzily repaired. Memoised: the DP
        /// asks about each substring from several states, and the fuzzy
        /// neighbour scan is the expensive lookup.
        var readingsCache: [String: [(word: String, cost: Double, fuzzy: Bool)]] = [:]
        func readings(of part: String) -> [(word: String, cost: Double, fuzzy: Bool)] {
            if let cached = readingsCache[part] { return cached }
            var out: [(String, Double, Bool)] = []
            defer { readingsCache[part] = out }
            if part.count == 1 {
                if oneLetterWords.contains(part), let rank = lexicon.rank(of: part) {
                    out.append((part, log2(Double(rank) + 2), false))
                }
                return out
            }
            if let known = SplitWordCorrector.knownForm(part, lexicon: lexicon),
               known.rank <= SplitWordCorrector.maximumPartRank,
               SplitWordCorrector.isAcceptablePart(part, rank: known.rank) {
                out.append((known.text, log2(Double(known.rank) + 2), false))
            }
            // Fuzzy: the "tesinf" -> "testing" case. Only for parts long
            // enough that the repair is evidence rather than a guess.
            if out.isEmpty, part.count >= SplitWordCorrector.minimumFuzzyPartLength {
                let budget = part.count >= 6 ? 2 : 1
                let neighbours = lexicon.neighbours(of: part, maxDistance: budget, limit: 4)
                if let best = neighbours.filter({
                    $0.rank <= SplitWordCorrector.maximumPartRank
                        && $0.word.count >= SplitWordCorrector.minimumFuzzyPartLength
                }).min(by: { ($0.distance, $0.rank) < ($1.distance, $1.rank) }) {
                    out.append((best.word,
                                log2(Double(best.rank) + 2) + fuzzyEditPenalty * Double(best.distance),
                                true))
                }
            }
            return out
        }

        /// Language-model surprise of `word` after `previous`, in nats,
        /// capped. Zero when no model was supplied.
        func surprise(of word: String, after previous: String?) -> Double {
            guard let model else { return 0 }
            return lmPairWeight * min(lmSurpriseCap, -model.logProbability(of: word, given: previous))
        }

        // Exhaustive search rather than positional DP: the LM term makes the
        // cost of each word depend on the IDENTITY of the word before it, so
        // "cheapest parse of this prefix" is not a well-defined subproblem.
        // The guards keep the tree tiny (<=4 words, few readings per start
        // position, one fuzzy budget); the node cap is a backstop, not a
        // budget that real tokens approach.
        var best: State?
        var explored = 0
        let exploredLimit = 4000

        func search(from i: Int, state: State, lastWord: String?) {
            explored += 1
            guard explored <= exploredLimit else { return }
            if i == n {
                if state.words.count >= 2,
                   best.map({ $0.cost > state.cost }) ?? true {
                    best = state
                }
                return
            }
            guard state.words.count < maximumWords else { return }
            // Prune: even a free completion cannot beat the incumbent.
            if let incumbent = best, state.cost >= incumbent.cost { return }

            /// The consistency prior: the first separator sets the pattern,
            /// every different one pays.
            func separatorCost(_ kind: String) -> (cost: Double, kept: String) {
                guard let first = state.separatorKind else { return (0, kind) }
                return (kind == first ? 0 : mixedSeparatorPenalty, first)
            }

            for j in (i + 1)...n {
                let part = String(chars[i..<j])
                for reading in readings(of: part) {
                    if reading.fuzzy && state.usedFuzzy { continue }
                    let cost = state.cost + reading.cost
                        + (state.words.isEmpty ? 0 : perExtraWordPenalty)
                        + surprise(of: reading.word, after: lastWord ?? previousWord?.lowercased())
                    var next = State(cost: cost,
                                     words: state.words + [reading.word],
                                     usedFuzzy: state.usedFuzzy || reading.fuzzy,
                                     separatorKind: state.separatorKind)
                    // (a) the word ends the token — no separator to judge:
                    if j == n {
                        search(from: j, state: next, lastWord: reading.word)
                        continue
                    }
                    // (b) the next word starts immediately (missing space):
                    let missing = separatorCost("")
                    var joined = next
                    joined.cost += missing.cost
                    joined.separatorKind = missing.kept
                    search(from: j, state: joined, lastWord: reading.word)
                    // (c) the next letter was a space that landed on a
                    //     space-row key — skip it. Only between words.
                    let stray = chars[j]
                    let evidenced = likelySpaceSlipIndices.contains(j)
                    guard evidenced || SplitWordCorrector.spaceRowNeighbours.contains(stray)
                    else { continue }
                    let sep = separatorCost(String(stray))
                    next.cost += (evidenced ? dropPenaltyEvidence : dropPenaltySpaceRow) + sep.cost
                    next.separatorKind = sep.kept
                    search(from: j + 1, state: next, lastWord: reading.word)
                }
            }
        }

        search(from: 0,
               state: State(cost: 0, words: [], usedFuzzy: false, separatorKind: nil),
               lastWord: nil)

        guard let found = best else { return nil }
        return Segmentation(words: found.words, usedFuzzy: found.usedFuzzy)
    }
}

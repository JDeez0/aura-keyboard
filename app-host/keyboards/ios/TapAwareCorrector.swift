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

    /// γ — weight on the frequency-scaled guard against correcting a VALID typed
    /// word. The guard is `γ · log(N / (rank+1))`: LARGE for common words (≈15 for
    /// a top-100 word in an 82k lexicon → strongly protected, "his are" stays),
    /// SMALL for rare words (≈1.6 for rank ~38k → a much more common neighbour can
    /// win, "mire" → "more"), and exactly 0 for OOV literals (corrected freely,
    /// "wirb" → "with"). This is Gboard's additive "cost for correcting away from a
    /// valid word" (Ouyang 2017 §4.1), replacing the old binary two-regime guard
    /// that blocked every rare-word correction. Tunable; the eval harness sets the
    /// real value under a hard valid-word-breakage constraint. See
    /// docs/research/autocorrect-sota-2026.md.
    static var realWordGuardWeight: Double = 6.0

    /// The additive guard for correcting away from `literal`, sized by how common
    /// it is. 0 when the literal is out-of-vocabulary (nothing valid to protect).
    static func literalGuard(for literal: String, lexicon: Lexicon) -> Double {
        guard lexicon.count > 0, let rank = lexicon.rank(of: literal.lowercased()) else {
            return 0
        }
        return realWordGuardWeight * log(Double(lexicon.count) / Double(Int(rank) + 1))
    }

    /// How far (Damerau-Levenshtein) a suggest-band candidate may be from the
    /// literal and still be committed by space. The bar casts a wider net than
    /// silent autocorrect — that is its purpose — but a candidate this garbled
    /// is a guess, not a correction, and a guess must wait for a tap.
    public static let maxBarCommitEditDistance = 2

    /// What pressing space should actually replace the literal with, or nil to
    /// leave it. This is the founder's wider-net policy: `.autocorrect` commits
    /// unconditionally (the high-confidence band); `.suggest` — a candidate the
    /// bar displayed but that silent autocorrect alone wouldn't apply — ALSO
    /// commits, because the user watched it sit highlighted in the bar and typed
    /// space anyway, but only within `maxBarCommitEditDistance` of what they
    /// typed, and ONLY when the literal is not itself a real word — the wider
    /// net exists to rescue garbled non-words, never to second-guess a word the
    /// user validly typed ("witty" must survive). The controller shows a revert
    /// chip in the bar whenever this fires.
    public static func barCommitTarget(literal: String,
                                       decision: CorrectionDecision,
                                       literalIsKnownWord: Bool = false) -> String? {
        switch decision {
        case .leaveLiteral:
            return nil
        case .autocorrect(let word):
            return word
        case .suggest(let word):
            guard !literalIsKnownWord else { return nil }
            let cap = maxBarCommitEditDistance
            let distance = EditDistance.damerauLevenshtein(Array(literal.lowercased()),
                                                           Array(word.lowercased()),
                                                           cutoff: cap)
            return distance <= cap ? word : nil
        }
    }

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
                              penalties: SpatialWordScorer.Penalties = .default,
                              maxCandidates: Int = 24,
                              additionalKnownWords: Set<String> = []) -> CorrectionDecision {
        rankedDecide(literal: literal, taps: taps, keyboard: keyboard,
                     previousWord: previousWord, lexicon: lexicon,
                     languageModel: languageModel, parameters: parameters,
                     penalties: penalties, maxCandidates: maxCandidates,
                     additionalKnownWords: additionalKnownWords).decision
    }

    /// `decide` plus the full cheapest-first candidate ordering — the suggestion
    /// bar's CORRECTION mode is rendered from this, so what the bar highlights
    /// and what space commits are one computation, never two opinions.
    public static func rankedDecide(literal: String,
                                    taps: [TouchDecoder.Point]?,
                                    keyboard: SpatialWordScorer.Keyboard?,
                                    previousWord: String?,
                                    lexicon: Lexicon,
                                    languageModel: ContextLanguageModel,
                                    parameters: WordCorrectionDecider.Parameters = .default,
                                    penalties: SpatialWordScorer.Penalties = .default,
                                    maxCandidates: Int = 24,
                                    additionalKnownWords: Set<String> = [])
        -> (decision: CorrectionDecision, ranked: [WordCorrectionDecider.RankedCandidate]) {
        // Capitalisation FIRST, before the letters-only guard below. An
        // apostrophe is not a letter, so that guard returned `.leaveLiteral`
        // for "i'm" / "i've" / "i'll" / "i'd" and this rule — nineteen lines
        // further down — was never reached for any of them. Only bare "i" ever
        // worked, and the test only covered bare "i", so it passed (founder
        // report, 2026-08-14). Running it here is safe precisely because a case
        // change cannot turn one word into another; see AlwaysCapitalized.
        if let fixed = AlwaysCapitalized.form(of: literal) {
            return (.autocorrect(fixed), [.init(word: fixed, cost: 0)])
        }

        let lowered = literal.lowercased()
        guard !lowered.isEmpty, lowered.allSatisfy({ $0.isLetter }) else {
            return (.leaveLiteral, [])   // URLs, @handles, digits, punctuation — not ours to touch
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

        // A LONE LETTER IS NEVER A TYPO FOR ANOTHER LETTER. There is no such
        // thing as a misspelling of a single character: every one-letter token
        // is deliberate — an initial, a grade, a variable, "W" for a win, a
        // list bullet — and the nearest one-letter "word" is almost always "a",
        // which is what "W" kept becoming (founder report, 2026-08-14). Edit
        // distance is worthless at length 1: every letter is exactly one edit
        // from every other, so the only thing left deciding is frequency, and
        // frequency always says "a".
        //
        // This sits BELOW the capitalisation rule on purpose, so "i" still
        // becomes "I" — that changes case, not identity.
        if lowered.count == 1 { return (.leaveLiteral, []) }

        // Learned personal vocabulary counts as known: the absolute rule (a
        // real word is never auto-corrected) extends to the user's own words.
        // Learned words are PROTECTION-ONLY — they never become correction
        // targets, candidates, or split halves.
        let literalIsKnownWord = lexicon.rank(of: lowered) != nil
            || additionalKnownWords.contains(lowered)

        // A dropped apostrophe is not a typo — every letter is right and in
        // order — but edit distance cannot see that: "youre" is one edit from
        // both "you're" and "your", and "your" is the more frequent of the two,
        // so ranking picks it every single time (founder report, 2026-08-14).
        // Restoring the contraction outright is not a guess between candidates;
        // it is reading the letters the user actually typed. Only fires when
        // the typed spelling is NOT itself a word, so its/it's, were/we're and
        // cant/can't stay exactly as typed under the absolute rule below.
        if !literalIsKnownWord, lexicon.apostropheRestoration(of: lowered) != nil {
            // "the hows and whys" — a determiner in front turns the spelling
            // back into an ordinary plural noun. Leave it ENTIRELY alone: these
            // spellings were removed from the lexicon so restoration could
            // reach them, which also made them out-of-vocabulary, so falling
            // through here would hand them to ordinary correction instead
            // ("the hows" became "home" before this guard existed).
            if ConfusionSetCorrector.isPluralisedNoun(literal: lowered, previousWord: previousWord) {
                return (.leaveLiteral, [])
            }
            let restored = lexicon.apostropheRestoration(of: lowered)!
            let cased = LexiconSuggestionEngine.matchCase(of: literal, to: restored)
            // Restoring the apostrophe can PRODUCE a form that must be
            // capitalised: "im" becomes "i'm", which is still wrong. Case is
            // carried over from what was typed, and what was typed was lower
            // case, so the capital has to be re-applied to the result rather
            // than to the input.
            let final = AlwaysCapitalized.form(of: cased) ?? cased
            return (.autocorrect(final), [.init(word: final, cost: 0)])
        }

        // A real word may be replaced by a confusable twin ONLY through the
        // curated table — never by frequency, never by the language model. This
        // is the single, deliberate exception to the absolute rule below, and
        // it is the architecture AOSP ships: a dictionary word is immune unless
        // an explicit allowlist entry names it.
        if literalIsKnownWord,
           let corrected = ConfusionSetCorrector.correction(for: literal,
                                                            previousWord: previousWord) {
            return (.autocorrect(corrected), [.init(word: corrected, cost: 0)])
        }

        // The other hole in the absolute rule: a finger one key over produces a
        // real word ("I van" for "I can"). Requires geometry and context to
        // agree — see ContextSlipCorrector for the measured thresholds.
        if literalIsKnownWord,
           let corrected = ContextSlipCorrector.correction(for: literal,
                                                           previousWord: previousWord,
                                                           lexicon: lexicon,
                                                           model: languageModel) {
            return (.autocorrect(corrected), [.init(word: corrected, cost: 0)])
        }

        let spaceSlips = likelySpaceSlipIndices(literal: lowered, taps: taps, keyboard: keyboard)

        // TWO WORDS JOINED BY A SPACE-ROW LETTER, decided BEFORE the ranker.
        // The general splitter runs last-resort (a misspelling is usually the
        // likelier reading of one long token), but that ordering turned
        // "sonwhat" into "somewhat" when the user meant "so what". When the
        // stray letter borders the space bar and both halves are the user's
        // own letters spelling very common words — or when the stray letter's
        // tap physically landed at the bottom edge of its key — the split IS
        // the likelier reading, and it must win. Guards live in
        // SplitWordCorrector.confidentSpaceSlip.
        if !literalIsKnownWord,
           let confident = SplitWordCorrector.confidentSpaceSlip(
               literal: lowered, lexicon: lexicon, likelySpaceSlipIndices: spaceSlips) {
            var text = confident.text.split(separator: " ")
                .map { SplitWordCorrector.capitalisedPronoun(String($0)) }
                .joined(separator: " ")
            if literal.first?.isUppercase == true, text.first?.isUppercase != true {
                text = text.prefix(1).uppercased() + text.dropFirst()
            }
            return (.autocorrect(text), [.init(word: text, cost: 0)])
        }

        let maxDistance = lowered.count <= 2 ? 1 : 2
        var neighbours = lexicon.neighbours(of: lowered, maxDistance: maxDistance, limit: maxCandidates)
        if literalIsKnownWord {
            // A validly-typed word may only be flipped by a FAT-FINGER
            // correction: same length, one edit — the "mire"→"more" class,
            // where the finger demonstrably brushed a neighbouring key. The
            // LM-driven knowledge-error machinery (recieve→receive) exists for
            // NON-words; letting its frequency pull run against valid words is
            // how "witty" became "with" (founder report, 2026-08-12). Nobody
            // knowledge-errors INTO a valid word.
            neighbours = neighbours.filter { $0.distance == 1 && $0.word.count == lowered.count }
        }

        var seen: Set<String> = [lowered]
        var candidates: [WordCorrectionDecider.Candidate] = [
            .init(word: literal, spatialCost: spatialCost(of: literal, literal: literal,
                                                          taps: taps, keyboard: keyboard, penalties: penalties))
        ]
        for n in neighbours where !seen.contains(n.word) {
            seen.insert(n.word)
            candidates.append(.init(word: n.word,
                                    spatialCost: spatialCost(of: n.word, literal: literal,
                                                             taps: taps, keyboard: keyboard, penalties: penalties)))
        }

        guard candidates.count > 1 else {
            // Nothing in the lexicon is even close. A long token with no
            // neighbours at all is the strongest possible signal that it is two
            // words run together ("thisnworking"), so this is where splitting
            // belongs — it must be reachable here, not only after ranking.
            if !literalIsKnownWord,
               let split = SplitWordCorrector.splitPreservingCase(
                   literal: literal, lexicon: lexicon, model: languageModel,
                   previousWord: previousWord, likelySpaceSlipIndices: spaceSlips) {
                return (.autocorrect(split), [.init(word: split, cost: 0)])
            }
            return (.leaveLiteral, [])
        }

        let (decision, ranked) = WordCorrectionDecider.rank(
            literal: literal,
            literalGuard: literalGuard(for: lowered, lexicon: lexicon),
            candidates: candidates,
            previousWord: previousWord,
            languageModel: languageModel,
            parameters: parameters)

        // LAST RESORT: two words typed as one — the space missed, or a letter
        // landed on it. Reached only when no single word was worth correcting
        // to, because splitting is far more destructive than an ordinary fix:
        // running it FIRST turned "recieve" into "rec eve" and "occured" into
        // "oct red" (both halves are real words, both over the length floor).
        // A misspelling is always the likelier reading of one long token.
        if case .leaveLiteral = decision, !literalIsKnownWord,
           let split = SplitWordCorrector.splitPreservingCase(
               literal: literal, lexicon: lexicon, model: languageModel,
               previousWord: previousWord, likelySpaceSlipIndices: spaceSlips) {
            return (.autocorrect(split), [.init(word: split, cost: 0)])
        }

        // THE VALID-WORD RULE, AND WHY IT SURVIVED BEING CHALLENGED.
        //
        // 2026-08-15, founder: this should not be treated as absolute, because
        // "kike" typed for "like" was left standing purely on the grounds that
        // the word technically exists. That was right, and the objection was
        // taken seriously enough to try removing this entirely.
        //
        // It does not work, and the measurement is worth keeping so nobody
        // spends the afternoon on it again. Without this rule, on the shipped
        // lexicon, with the frequency-scaled `literalGuard` left to decide:
        //
        //     ok      after "the"  ->  on      margin  4.17     BREAKS
        //     usa     after "the"  ->  use     margin  5.01     BREAKS
        //     fable   after "a"    ->  table   margin 13.54     BREAKS
        //     ans                  ->  and     margin 13.80     wanted
        //     mire                 ->  more    margin 14.50     wanted
        //     hae                  ->  had     margin 15.17     wanted
        //
        // "fable" sits at 13.54, INSIDE the band of the corrections the change
        // was for. No margin threshold separates them — 14 would save "fable"
        // by a quarter of a point and lose "ans", which is not a design, it is a
        // coincidence. And the founder's requirement is explicit: "i still want
        // most uncommon words to still be good like i want to be able to type
        // fable".
        //
        // The reported bug was fixed at its actual cause instead: `kike` was
        // removed from the lexicon, along with 22 other slurs, because a word
        // in the lexicon is both protected from correction AND reachable as a
        // correction target, and for those words both directions do harm. See
        // scripts/data/lexicon-blocklist.txt. That fix is narrow, complete, and
        // costs no valid word anywhere.
        if literalIsKnownWord, case let .autocorrect(word) = decision {
            return (.suggest(word), ranked)
        }

        // A CAPITAL MID-SENTENCE IS A NAME, even when the word is unknown.
        //
        // The rule above only ever protected words in the lexicon, so "Deen",
        // "Priya" or "Ngozi" — the names of the people someone actually texts —
        // were corrected as freely as any typo. That is the real lesson of
        // "Fable" → "table", which the blanket rule addressed only by accident:
        // what made "Fable" wrong to touch was the capital, not the dictionary.
        // ConfusionSetCorrector and ContextSlipCorrector have both had this
        // guard for months; this path never did.
        if literal.first?.isUppercase == true, previousWord != nil {
            if case let .autocorrect(word) = decision { return (.suggest(word), ranked) }
        }

        // CARRY THE CASE ACROSS. Lexicon entries are lower case, so correcting a
        // capitalised word returned a lower-case one: "Teh cat" became "the cat"
        // and the sentence lost its capital. The apostrophe-restoration path a
        // hundred lines above has always used `matchCase` for exactly this; the
        // main path never did.
        if case let .autocorrect(word) = decision {
            let cased = LexiconSuggestionEngine.matchCase(of: literal, to: word)
            if cased != word {
                return (.autocorrect(cased), ranked)
            }
        }

        return (decision, ranked)
    }

    /// How deep into a key's bottom band a tap must land to count as a slip
    /// toward the space bar, as a fraction of key height. 0.72 means the
    /// bottom 28% — deep enough that ordinary center taps (and the harness's
    /// synthetic ones) never qualify.
    static var spaceSlipBandFraction: Double = 0.72

    /// Character positions whose tap physically argues "that was the space":
    /// the letter borders the space bar AND the finger landed in the bottom
    /// band of its key. Only meaningful when there is one tap per character.
    static func likelySpaceSlipIndices(literal: String,
                                       taps: [TouchDecoder.Point]?,
                                       keyboard: SpatialWordScorer.Keyboard?) -> Set<Int> {
        guard let taps, let keyboard else { return [] }
        let letters = Array(literal.lowercased())
        guard taps.count == letters.count else { return [] }
        var slips: Set<Int> = []
        for (index, letter) in letters.enumerated()
        where SplitWordCorrector.spaceRowNeighbours.contains(letter) {
            guard let frame = keyboard.frame(for: letter) else { continue }
            if taps[index].y > frame.y + frame.height * spaceSlipBandFraction {
                slips.insert(index)
            }
        }
        return slips
    }

    /// Extra cost for a candidate whose FIRST letter differs from what was
    /// typed. Word-initial characters are typed deliberately and almost never
    /// in error (spelling-correction literature; production noisy-channel
    /// models weight initial edits far above interior ones) — without this,
    /// "awsome" lost its typed "aw" to the far-more-frequent "some" instead of
    /// gaining an "e" for "awesome" (founder report 2026-08-12). Tunable on the
    /// eval harness.
    static var initialCharMismatchPenalty: Double = 12.0

    /// Extra cost per letter of LENGTH difference between the candidate and
    /// what was typed.
    ///
    /// How many keys you pressed is strong evidence about how long the word is:
    /// fingers substitute far more often than they drop or double letters, so a
    /// same-length candidate should beat a shorter one that ignores a keystroke
    /// (founder report, 2026-08-14: five taps meaning "would" were corrected to
    /// the four-letter "wild"). Without this the aligner is free to prefer
    /// dropping a letter (deletion, 8.0) over matching an inaccurate tap, whose
    /// cost is uncapped by default — so one sloppy tap could shorten the word.
    ///
    /// Deliberately a soft prior, not a veto: real corrections do change length
    /// ("awsome" → "awesome"), and this only asks them to be better by more than
    /// it costs. It also helps there — "awsome" → "some" now pays twice what
    /// "awesome" pays.
    static var lengthMismatchPenalty: Double = 10.0

    /// Bounds on the key-distance multiplier applied to a single substitution
    /// on the no-taps proxy path. A neighbouring key (distance ~1) lands on the
    /// floor and costs half an edit; the far side of the keyboard (distance ~6)
    /// hits the ceiling and costs three. The tap path measures real finger
    /// distance and does not use these. Tuning knobs for the eval harness, not
    /// derived constants.
    static var minKeyDistanceFactor: Double = 0.5
    static var maxKeyDistanceFactor: Double = 3.0

    /// Spatial cost of a candidate: the real Bayesian-touch score when taps and
    /// geometry are present, otherwise an edit-distance proxy against the literal
    /// (the literal scores 0 — it is what was typed). Both paths add the
    /// word-initial mismatch penalty.
    private static func spatialCost(of candidate: String,
                                    literal: String,
                                    taps: [TouchDecoder.Point]?,
                                    keyboard: SpatialWordScorer.Keyboard?,
                                    penalties: SpatialWordScorer.Penalties = .default) -> Double {
        var initialPenalty = 0.0
        if let c = candidate.lowercased().first, let l = literal.lowercased().first, c != l {
            // Word-initial letters are typed deliberately and rarely wrong, so
            // changing one is expensive — that is what stopped "awsome" losing
            // its "aw" to the far commoner "some". But a finger still slips on
            // the first key like any other, and charging a neighbouring-key
            // slip the same as a wholesale different letter is what kept "fo"
            // from becoming "to" (founder report 2026-08-14; f and t are
            // adjacent). Scale by the same key distance the substitution uses.
            //
            // Only when the lengths match, though. If they differ, the leading
            // letters differing does not mean the finger slipped on that key —
            // it usually means a letter was inserted or dropped at the front,
            // which is a far stronger signal and keeps the full charge. Without
            // that condition "por" lost its typed "p" and became "or", since p
            // and o happen to be neighbours.
            if candidate.count == literal.count,
               let keys = QWERTYAdjacency.keyDistance(from: l, to: c) {
                let scaled = min(max(keys / 2.0, minKeyDistanceFactor), maxKeyDistanceFactor)
                initialPenalty = initialCharMismatchPenalty * scaled
            } else {
                initialPenalty = initialCharMismatchPenalty
            }
        }
        // Length prior. Measured against the LETTERS the candidate spells, so a
        // restored apostrophe is not charged for punctuation the user could not
        // have tapped on the letter layer.
        let candidateLetters = candidate.lowercased().filter { $0.isLetter }.count
        let typedLetters = literal.lowercased().filter { $0.isLetter }.count
        initialPenalty += Double(abs(candidateLetters - typedLetters)) * lengthMismatchPenalty

        if let taps, let keyboard, !taps.isEmpty {
            return SpatialWordScorer.spatialCost(of: candidate, taps: taps, keyboard: keyboard,
                                                 penalties: penalties) + initialPenalty
        }
        let typed = Array(literal.lowercased())
        let target = Array(candidate.lowercased())
        let distance = EditDistance.damerauLevenshtein(typed, target,
                                                       cutoff: typed.count + target.count)
        var cost = Double(distance) * proxyCostPerEdit

        // Key distance, on the path that has no taps to measure. Hitting "r"
        // when you meant "t" is a slip of a few millimetres; hitting "e" when
        // you meant "o" is six keys across the keyboard and not a slip at all
        // (founder report 2026-08-14: "por" became "per", because "per" is
        // three nats more frequent than "pot" and binary adjacency only bought
        // "pot" a flat discount that frequency then swamped).
        //
        // So the substitution is priced by HOW FAR the finger would have had to
        // miss, not by whether the keys happen to touch: a neighbour costs half
        // an edit, two keys away costs a full edit, and anything beyond that
        // scales up to a hard ceiling. Single substitutions only — multi-edit
        // candidates keep the flat cost, since the cheap-to-reason-about case
        // is the one that actually decides these races.
        if distance == 1, typed.count == target.count {
            let differing = zip(typed, target).filter { $0 != $1 }
            if differing.count == 1,
               let keys = QWERTYAdjacency.keyDistance(from: differing[0].0, to: differing[0].1) {
                let scaled = min(max(keys / 2.0, minKeyDistanceFactor), maxKeyDistanceFactor)
                cost = proxyCostPerEdit * scaled
            }
        }
        return cost + initialPenalty
    }
}

//
//  SplitWordCorrector.swift
//  AuraKeyboard
//
//  Recovers two words that were typed as one.
//
//  The space bar is the biggest target on the keyboard, but it is also the one
//  whose neighbours are letters on three sides, so the two failure modes are
//  common and neither is reachable by edit distance against a single word:
//
//    * the space never registered            "thisworking"  -> "this working"
//    * a letter was typed instead of a space "thisnworking" -> "this working"
//
//  Both look like one long out-of-vocabulary token, so the single-word
//  corrector has nothing to offer — its whole candidate set is words, and no
//  word is close to "thisnworking". (Founder report, 2026-08-14.)
//
//  The risk here is over-splitting: English is full of short words hiding
//  inside longer ones, and "awsome" -> "aw some" would be worse than doing
//  nothing. Every guard below exists to make a split rare and confident:
//  both halves must be real words of at least `minimumPartLength`, the whole
//  token must be long enough that an accidental split is implausible, and the
//  caller only reaches this path when the literal is out of vocabulary and no
//  ordinary single-word correction was found.
//

import Foundation

public enum SplitWordCorrector {

    /// Each half must be at least this long. Two letters is where the false
    /// positives live ("aw some", "be gan", "in stead"), and no real
    /// space-slip produces a one- or two-letter half often enough to pay for
    /// them.
    public static let minimumPartLength = 3

    /// A part may be TWO letters when it is one of the most common words in the
    /// language.
    ///
    /// The three-letter floor exists to stop spurious splits, and it was doing
    /// that job while also blocking the single most common shape of the error:
    /// "keyboardnon" for "keyboard on" (founder report, 2026-08-15). N sits
    /// directly above the space bar, so the space landing on it is one of the
    /// most likely slips there is — and the right half is two letters, so the
    /// floor threw the correct reading away and left "keyboard non", which is
    /// two real words and therefore looked fine.
    ///
    /// Gating on RANK rather than on length keeps the original protection: "on",
    /// "to", "is" and "at" sit between rank 8 and 30, while the obscure
    /// two-letter entries the floor was written to exclude are nowhere near.
    public static let minimumPartLengthWhenVeryCommon = 2
    public static let veryCommonPartRank: Int32 = 300

    /// Whether a candidate half is long enough to be believed, given how common
    /// it is.
    static func isAcceptablePart(_ word: String, rank: Int32) -> Bool {
        if word.count >= minimumPartLength { return true }
        return word.count >= minimumPartLengthWhenVeryCommon && rank <= veryCommonPartRank
    }

    /// Below this the token is too short for a split to be more likely than an
    /// ordinary typo — "theend" is plausible, but so is a two-edit word.
    public static let minimumLiteralLength = 7

    /// The letters that border the space bar. A "dropped" character from this
    /// row is far more likely to BE the space — the thumb reaching for space
    /// lands on n/b/v/c/m constantly (founder: n-for-space "was always meant
    /// to be a space") — so the length floor relaxes a step for it, and a
    /// step further when the tap itself landed in the key's bottom band
    /// (`likelySpaceSlipIndices`), which is as close to proof as we get.
    public static let spaceRowNeighbours: Set<Character> = ["c", "v", "b", "n", "m"]
    public static let minimumLiteralLengthForSpaceRowDrop = 6
    public static let minimumLiteralLengthWithTapEvidence = 5

    /// Rank ceiling for BOTH halves of a `confidentSpaceSlip` — the split
    /// that is allowed to beat single-word correction. Far tighter than
    /// `maximumPartRank`, because pre-empting the ranker is a strong claim:
    /// "so what" (30 + 51) qualifies; "till" (4,315) never does.
    public static let confidentPartRank: Int32 = 1_500

    /// A half that had to be CORRECTED must be at least this long. Three
    /// letters plus one edit is not evidence of anything: dozens of common
    /// three-letter words sit one edit apart, which is how "awdsome" became
    /// "and some" and "aqesome" became "are some" (founder report 2026-08-14,
    /// reporting "are one"). Exact halves may still be three letters, because
    /// there the user's own characters vouch for them.
    public static let minimumFuzzyPartLength = 4

    /// Both halves must be at least this common. Splitting is a claim about
    /// what someone MEANT to type, and a rare word on either side means the
    /// claim is weak — "awesome" exact-splits into "awe some", and "awe" is
    /// rank 14,680 against "some" at 95.
    public static let maximumPartRank: Int32 = 10_000

    public struct Split: Equatable, Sendable {
        public let text: String
        /// Combined frequency rank of the two halves; lower is better.
        public let rank: Int32
        /// True when a stray character had to be dropped (a letter typed where
        /// the space was meant) rather than a space simply inserted.
        public let droppedCharacter: Bool
        /// True when the dropped character's own tap landed in the bottom band
        /// of a space-row key — physical evidence the thumb was reaching for
        /// space.
        public let tapEvidence: Bool
        /// The stray letter that was read as a space, when there was one.
        public let strayCharacter: Character?
        /// False when either half needed apostrophe restoration — the words
        /// are still vouched by the user's letters, but their spelling was
        /// completed, which the confident pre-empt path refuses.
        public let exactHalves: Bool
    }

    /// A half is believed when it is a word — or when it is a contraction
    /// typed without its apostrophe ("imnhere" -> "i'm here"): restoration is
    /// reading the user's own letters, exactly as it is on the single-word
    /// path. The length rules judge the LETTERS TYPED (the part), the rank
    /// rules judge the WORD MEANT (the restored form).
    static func knownForm(_ part: String, lexicon: Lexicon) -> (text: String, rank: Int32)? {
        if let rank = lexicon.rank(of: part) { return (part, rank) }
        if let restored = lexicon.apostropheRestoration(of: part),
           let rank = lexicon.rank(of: restored) {
            return (restored, rank)
        }
        return nil
    }

    /// The best two-word reading of `literal`, or nil if none is confident.
    ///
    /// `literal` is expected to be out of vocabulary — splitting a real word is
    /// never right, and the caller enforces that. `likelySpaceSlipIndices` are
    /// character positions whose tap landed low on a space-row key (supplied by
    /// the tap-aware caller; empty when taps are unavailable).
    public static func split(literal: String, lexicon: Lexicon,
                             likelySpaceSlipIndices: Set<Int> = []) -> Split? {
        let chars = Array(literal.lowercased())
        guard chars.count >= minimumLiteralLengthWithTapEvidence else { return nil }

        var best: Split?
        func consider(_ candidate: Split) {
            // Physical evidence outranks frequency: a reading whose dropped
            // letter was tapped at the bottom edge of a space-row key beats
            // any reading without it ("seenyou" with a low n is "see you",
            // not "seen you"). Then cheaper combined rank; on a tie the
            // reading that kept every keystroke.
            guard let current = best else { best = candidate; return }
            if candidate.tapEvidence != current.tapEvidence {
                if candidate.tapEvidence { best = candidate }
                return
            }
            if candidate.rank < current.rank
                || (candidate.rank == current.rank && !candidate.droppedCharacter && current.droppedCharacter) {
                best = candidate
            }
        }

        // `cut` is the number of characters in the left half. Both bounds
        // allow a two-character half; `isAcceptablePart` then decides whether
        // it is common enough to believe ("it works", "so what").
        let lastCut = chars.count - minimumPartLengthWhenVeryCommon
        guard lastCut >= minimumPartLengthWhenVeryCommon else { return best }
        for cut in minimumPartLengthWhenVeryCommon...lastCut {
            let leftTyped = String(chars[0..<cut])
            guard let left = knownForm(leftTyped, lexicon: lexicon),
                  left.rank <= maximumPartRank,
                  isAcceptablePart(leftTyped, rank: left.rank) else { continue }

            // (a) The space was simply missed: every character is kept. The
            // full length floor applies — with no stray letter there is no
            // space-row evidence to relax it.
            let wholeTyped = String(chars[cut...])
            if chars.count >= minimumLiteralLength,
               let whole = knownForm(wholeTyped, lexicon: lexicon),
               whole.rank <= maximumPartRank,
               isAcceptablePart(wholeTyped, rank: whole.rank) {
                consider(Split(text: left.text + " " + whole.text,
                               rank: left.rank &+ whole.rank,
                               droppedCharacter: false,
                               tapEvidence: false,
                               strayCharacter: nil,
                               exactHalves: left.text == leftTyped && whole.text == wholeTyped))
            }

            // (b) A letter landed where the space was meant: drop it. This is
            // the "keyboardnon" case — n is directly above the space bar. The
            // length floor steps down with the strength of the evidence that
            // the letter really was a space.
            let dropStart = cut + 1
            guard dropStart < chars.count else { continue }
            let strayCharacter = chars[cut]
            let evidence = likelySpaceSlipIndices.contains(cut)
            let requiredLength = evidence ? minimumLiteralLengthWithTapEvidence
                : spaceRowNeighbours.contains(strayCharacter) ? minimumLiteralLengthForSpaceRowDrop
                : minimumLiteralLength
            guard chars.count >= requiredLength else { continue }
            let droppedTyped = String(chars[dropStart...])
            if let dropped = knownForm(droppedTyped, lexicon: lexicon),
               dropped.rank <= maximumPartRank,
               isAcceptablePart(droppedTyped, rank: dropped.rank) {
                consider(Split(text: left.text + " " + dropped.text,
                               rank: left.rank &+ dropped.rank,
                               droppedCharacter: true,
                               tapEvidence: evidence,
                               strayCharacter: strayCharacter,
                               exactHalves: left.text == leftTyped && dropped.text == droppedTyped))
            }
        }
        return best
    }

    /// The narrow split that is allowed to BEAT single-word correction.
    ///
    /// The general splitter runs last-resort because "recieve" -> "rec eve"
    /// taught us a misspelling is usually the likelier reading. But that
    /// ordering is exactly why "sonwhat" became "somewhat" instead of
    /// "so what": the stray letter was an n from the space row, both halves
    /// are top-100 words, and single-word correction still won by running
    /// first. This path pre-empts it only under the strongest combination —
    /// a dropped SPACE-ROW letter, EXACT halves (no fuzzy guessing), both
    /// halves inside `confidentPartRank` — or under direct tap evidence.
    public static func confidentSpaceSlip(literal: String, lexicon: Lexicon,
                                          likelySpaceSlipIndices: Set<Int> = []) -> Split? {
        guard let found = split(literal: literal, lexicon: lexicon,
                                likelySpaceSlipIndices: likelySpaceSlipIndices),
              found.droppedCharacter else { return nil }
        if found.tapEvidence { return found }
        guard let stray = found.strayCharacter, spaceRowNeighbours.contains(stray),
              found.exactHalves,        // a restored half is a guess; it must not pre-empt
              found.rank <= confidentPartRank else { return nil }
        return found
    }

    /// A split where the halves are themselves misspelled — "thsi nworkign"
    /// hiding inside "thsinworkign". Exact splitting cannot see these because
    /// neither half is a word, yet a missed space and a typo are independent
    /// accidents that co-occur constantly at speed (founder report,
    /// 2026-08-14).
    ///
    /// This is strictly a fallback for when `split` finds nothing, because it
    /// is both slower and less certain: it runs a neighbour search per half per
    /// cut. The edit budget is deliberately tight — at most `maxEditsPerPart`
    /// on each side and `maxTotalEdits` across both — since every extra edit
    /// allowed multiplies the number of readings that "work" and a wrong split
    /// mangles two words instead of one.
    /// One edit, on one side, total. Two independent guesses about two
    /// different words is not a correction, it is a sentence someone else
    /// wrote: "awexome" fuzzy-split to "awe one" under the old budget.
    public static let maxEditsPerPart = 1
    public static let maxTotalEdits = 2

    public static func fuzzySplit(literal: String, lexicon: Lexicon) -> Split? {
        let chars = Array(literal.lowercased())
        guard chars.count >= minimumLiteralLength else { return nil }

        /// Best real word for a half: itself when known, else its nearest
        /// neighbour within the per-part edit budget.
        func resolve(_ part: String) -> (word: String, rank: Int32, edits: Int)? {
            // An exact half is vouched for by the user's own characters.
            if let rank = lexicon.rank(of: part) {
                return rank <= maximumPartRank ? (part, rank, 0) : nil
            }
            // Correcting a half is a second guess stacked on the split itself,
            // so it takes a longer half to earn it.
            guard part.count >= minimumFuzzyPartLength else { return nil }
            // The word it RESOLVES TO must clear the floor as well: "rass"
            // resolving to "ass" by deletion is how "embarass" became
            // "emma ass" — a 3-letter fuzzy target vouches for nothing.
            let neighbours = lexicon.neighbours(of: part, maxDistance: maxEditsPerPart, limit: 4)
            guard let best = neighbours.filter({
                $0.rank <= maximumPartRank && $0.word.count >= minimumFuzzyPartLength
                    // A half that had to be GUESSED AT must not land on a
                    // proper noun. "rass" resolving to "Ross" is how
                    // "embarass" became "emma ross", and "ance" resolving to
                    // "Anne" is how "maintainance" became "maintain anne"
                    // (gh#254). The user did not type a name; they typed a
                    // misspelling, and twice over (split + guess) a name is
                    // the least likely reading. Exact halves are still allowed
                    // to be names — those are the user's own characters.
                    && !AlwaysCapitalized.isProperNoun($0.word)
            }).min(by: {
                ($0.distance, $0.rank) < ($1.distance, $1.rank)
            }) else { return nil }
            return (best.word, best.rank, best.distance)
        }

        var best: (split: Split, edits: Int)?
        func consider(_ candidate: Split, edits: Int) {
            guard let current = best else { best = (candidate, edits); return }
            // Fewest edits first — a reading that respects more of what was
            // typed beats a more frequent one that rewrites it.
            if edits < current.edits
                || (edits == current.edits && candidate.rank < current.split.rank) {
                best = (candidate, edits)
            }
        }

        // BOTH halves need the fuzzy floor (4), even an exact one. A 3-letter
        // exact half stacked on a corrected half is how "harrass" became
        // "hard ass" and "embarass" became "emma ass" (harness, 2026-08-25):
        // the short exact word vouches for almost nothing, and the fuzzy side
        // is already a guess. Leaving those tokens uncorrected is strictly
        // better — the bar still offers the single-word reading.
        guard chars.count >= 2 * minimumFuzzyPartLength else { return nil }
        for cut in minimumFuzzyPartLength...(chars.count - minimumFuzzyPartLength) {
            guard let left = resolve(String(chars[0..<cut])) else { continue }
            guard left.edits <= maxTotalEdits else { continue }

            let whole = String(chars[cut...])
            if whole.count >= minimumFuzzyPartLength, let right = resolve(whole),
               left.edits + right.edits <= maxTotalEdits {
                consider(Split(text: left.word + " " + right.word,
                               rank: left.rank &+ right.rank,
                               droppedCharacter: false,
                               tapEvidence: false,
                               strayCharacter: nil,
                               exactHalves: false),
                         edits: left.edits + right.edits)
            }

            let dropStart = cut + 1
            guard chars.count - dropStart >= minimumFuzzyPartLength else { continue }
            if let right = resolve(String(chars[dropStart...])),
               left.edits + right.edits <= maxTotalEdits {
                consider(Split(text: left.word + " " + right.word,
                               rank: left.rank &+ right.rank,
                               droppedCharacter: true,
                               tapEvidence: false,
                               strayCharacter: chars[cut],
                               exactHalves: false),
                         edits: left.edits + right.edits)
            }
        }
        return best?.split
    }

    /// The best reading of `literal` as two words: exact first, fuzzy only if
    /// exact finds nothing. Capitalisation of what was typed is carried onto
    /// the first half, so "Thisnworking" becomes "This working" — and a half
    /// that is wrong in lower case gets its capital ("imnhere" restored to
    /// "i'm here" must read "I'm here").
    /// "i" and its contractions must carry their capital into a split half
    /// ("imnhere" -> "I'm here"). ONLY those: running the full
    /// AlwaysCapitalized list here turned the already-wrong fuzzy reading
    /// "emma ass" into "Emma ass" — names have no business being restored by
    /// a splitter.
    static func capitalisedPronoun(_ half: String) -> String {
        guard half == "i" || half.hasPrefix("i'") || half.hasPrefix("i\u{2019}") else {
            return half
        }
        return AlwaysCapitalized.form(of: half) ?? half
    }

    public static func splitPreservingCase(literal: String, lexicon: Lexicon,
                                           model: ContextLanguageModel? = nil,
                                           previousWord: String? = nil,
                                           likelySpaceSlipIndices: Set<Int> = []) -> String? {
        let found = split(literal: literal, lexicon: lexicon,
                          likelySpaceSlipIndices: likelySpaceSlipIndices)
            ?? fuzzySplit(literal: literal, lexicon: lexicon)
        // Three or more words, one-letter words, or a two-edit repair in one
        // part — the cases one cut cannot express ("inamntesinf" -> "i am
        // testing", founder device report 2026-08-25) — go to the general
        // segmenter, strictly after the measured two-word paths said nothing.
        let raw2 = found?.text
            ?? WordSegmenter.segment(literal: literal, lexicon: lexicon,
                                     model: model, previousWord: previousWord,
                                     likelySpaceSlipIndices: likelySpaceSlipIndices)?.text
        guard let raw = raw2 else { return nil }
        let text = raw.split(separator: " ")
            .map { capitalisedPronoun(String($0)) }
            .joined(separator: " ")
        guard let first = literal.first, first.isUppercase,
              text.first?.isUppercase != true else { return text }
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

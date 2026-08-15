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
    }

    /// The best two-word reading of `literal`, or nil if none is confident.
    ///
    /// `literal` is expected to be out of vocabulary — splitting a real word is
    /// never right, and the caller enforces that.
    public static func split(literal: String, lexicon: Lexicon) -> Split? {
        let chars = Array(literal.lowercased())
        guard chars.count >= minimumLiteralLength else { return nil }

        var best: Split?
        func consider(_ candidate: Split) {
            // Prefer the cheaper combined rank; on a tie prefer the reading
            // that did not have to discard one of the user's keystrokes.
            guard let current = best else { best = candidate; return }
            if candidate.rank < current.rank
                || (candidate.rank == current.rank && !candidate.droppedCharacter && current.droppedCharacter) {
                best = candidate
            }
        }

        // `cut` is the number of characters in the left half. The upper bound
        // allows a two-character right half; `isAcceptablePart` then decides
        // whether it is common enough to believe.
        let lastCut = chars.count - minimumPartLengthWhenVeryCommon
        guard lastCut >= minimumPartLength else { return best }
        for cut in minimumPartLength...lastCut {
            let left = String(chars[0..<cut])
            guard let leftRank = lexicon.rank(of: left), leftRank <= maximumPartRank,
                  isAcceptablePart(left, rank: leftRank) else { continue }

            // (a) The space was simply missed: every character is kept.
            let whole = String(chars[cut...])
            if let rightRank = lexicon.rank(of: whole), rightRank <= maximumPartRank,
               isAcceptablePart(whole, rank: rightRank) {
                consider(Split(text: left + " " + whole,
                               rank: leftRank &+ rightRank,
                               droppedCharacter: false))
            }

            // (b) A letter landed where the space was meant: drop it. This is
            // the "keyboardnon" case — n is directly above the space bar.
            let dropStart = cut + 1
            guard dropStart < chars.count else { continue }
            let dropped = String(chars[dropStart...])
            if let rightRank = lexicon.rank(of: dropped), rightRank <= maximumPartRank,
               isAcceptablePart(dropped, rank: rightRank) {
                consider(Split(text: left + " " + dropped,
                               rank: leftRank &+ rightRank,
                               droppedCharacter: true))
            }
        }
        return best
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
            let neighbours = lexicon.neighbours(of: part, maxDistance: maxEditsPerPart, limit: 4)
            guard let best = neighbours.filter({ $0.rank <= maximumPartRank }).min(by: {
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

        for cut in minimumPartLength...(chars.count - minimumPartLength) {
            guard let left = resolve(String(chars[0..<cut])) else { continue }
            guard left.edits <= maxTotalEdits else { continue }

            let whole = String(chars[cut...])
            if whole.count >= minimumPartLength, let right = resolve(whole),
               left.edits + right.edits <= maxTotalEdits {
                consider(Split(text: left.word + " " + right.word,
                               rank: left.rank &+ right.rank,
                               droppedCharacter: false),
                         edits: left.edits + right.edits)
            }

            let dropStart = cut + 1
            guard chars.count - dropStart >= minimumPartLength else { continue }
            if let right = resolve(String(chars[dropStart...])),
               left.edits + right.edits <= maxTotalEdits {
                consider(Split(text: left.word + " " + right.word,
                               rank: left.rank &+ right.rank,
                               droppedCharacter: true),
                         edits: left.edits + right.edits)
            }
        }
        return best?.split
    }

    /// The best reading of `literal` as two words: exact first, fuzzy only if
    /// exact finds nothing. Capitalisation of what was typed is carried onto
    /// the first half, so "Thisnworking" becomes "This working".
    public static func splitPreservingCase(literal: String, lexicon: Lexicon) -> String? {
        let found = split(literal: literal, lexicon: lexicon)
            ?? fuzzySplit(literal: literal, lexicon: lexicon)
        guard let text = found?.text else { return nil }
        guard let first = literal.first, first.isUppercase else { return text }
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

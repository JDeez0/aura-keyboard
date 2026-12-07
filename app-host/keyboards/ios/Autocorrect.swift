//
//  Autocorrect.swift
//  AuraKeyboard
//
//  Lexicon-backed suggestions + autocorrect. Works with Full Access OFF — this
//  is part of what makes the offline keyboard genuinely usable
//  (planning/00-v1-scope.md §A.0: "a bundled autocorrect lexicon").
//
//  The engine is PURE SWIFT/FOUNDATION so it is testable on Linux CI. The
//  UIKit-flavoured pieces (UILexicon, UITextChecker) live behind
//  `#if canImport(UIKit)` at the bottom and are optional extras layered on top.
//
//  ------------------------------------------------------------------------
//  MEMORY BUDGET
//  ------------------------------------------------------------------------
//  This is the single largest allocation in the keyboard, so it is bounded by
//  construction:
//
//    words        : [String]   sorted, 10 000 entries  ≈ 400 KB
//    ranks        : [Int32]    parallel array           ≈  40 KB
//    lookup index : [Character: Range<Int>]             ≈   3 KB
//    ------------------------------------------------------------------------
//    total                                              ≈ 450 KB
//
//  A sorted array + binary search is used instead of a trie precisely because
//  a trie of 10 000 words costs 5–10× more and buys nothing at this size.
//  `UITextChecker` is deliberately NOT the default backend: it lazily maps the
//  system dictionaries and has been measured adding 10–20 MB to an extension —
//  a fifth of the jetsam budget for a feature a 450 KB list already covers.
//

import Foundation

// MARK: - Suggestions

public struct Suggestion: Equatable, Sendable {

    public enum Kind: Equatable, Sendable {
        /// What the user literally typed. Always offered so autocorrect is escapable.
        case literal
        /// A completion of the current partial word.
        case completion
        /// A spelling correction.
        case correction
        /// A next-word prediction offered at a word boundary.
        case prediction
        /// The word the user originally typed, offered right after an automatic
        /// correction replaced it — tapping restores it. This chip is also the
        /// subtle visual signal that a correction just happened.
        case revertCorrection
    }

    public let text: String
    public let kind: Kind
    /// True for the entry that would be applied automatically on space.
    public let isDefault: Bool

    public init(text: String, kind: Kind, isDefault: Bool = false) {
        self.text = text
        self.kind = kind
        self.isDefault = isDefault
    }
}

public protocol SuggestionProviding: AnyObject {
    /// Bar contents for the word currently being typed.
    /// - Parameter limit: how many slots the bar has (3 on phones).
    func suggestions(forPartialWord word: String,
                     precedingText: String,
                     limit: Int) -> [Suggestion]

    /// The replacement to apply when the user presses space, or nil to leave
    /// what they typed alone. Must be conservative — a wrong autocorrect in a
    /// heated message is exactly the failure this product exists to prevent.
    func autocorrection(for word: String) -> Suggestion?
}

// MARK: - Lexicon

/// An immutable, sorted word list with frequency ranks.
///
/// Rank 0 = most frequent. Lower is better.
public struct Lexicon: Sendable {

    /// Sorted ascending, lowercased.
    public let words: [String]
    /// Parallel to `words`.
    public let ranks: [Int32]
    /// First-character → index range in `words`, so a lookup never scans the
    /// whole list.
    private let firstCharacterIndex: [Character: Range<Int>]

    /// Letters-only spelling → the contraction it came from ("youre" → "you're").
    ///
    /// Typing an apostrophe costs a layout switch, so people routinely leave it
    /// out. That is not a typo — every letter is correct and in order — but edit
    /// distance cannot tell the difference: "youre" is one edit from BOTH
    /// "you're" (insert the apostrophe) and "your" (delete the e), and "your" is
    /// four times more frequent, so frequency picks the wrong one every time
    /// (founder report, 2026-08-14).
    ///
    /// Entries whose stripped form is itself a real word — its/it's, were/we're,
    /// cant/can't, well/we'll, lets/let's — are deliberately EXCLUDED. There the
    /// typed word is valid and the absolute rule (a real word is never corrected)
    /// owns the outcome; the contraction may still be offered in the bar.
    private let apostropheRestorations: [String: String]
    /// stripped-form -> contraction, INCLUDING where the stripped form is
    /// itself a real word ("its" -> "it's", "were" -> "we're"). These are
    /// the valid-word confusables restoration cannot touch; the bar offers
    /// them as one-tap suggestions, never auto-commits. See
    /// `contractionSuggestion`.
    private let contractionSuggestions: [String: String]

    /// Bar-suggestion pairs the STRIPPED index cannot reach. Apostrophe-
    /// dropping only covers the pairs where the typed form equals the
    /// contracted form minus the apostrophe (were/we're, its/it's). But "your"
    /// is not the stripped form of "you're" — that strips to "youre" (the e
    /// of "you ARE" is dropped IN the contraction) — and "their" is not
    /// "they're" stripped either. These are the two most common confusables
    /// of all, so they are listed for the bar explicitly (tap-only, never
    /// auto).
    private static let explicitContractionSuggestions: [String: String] = [
        "your": "you're",
        "their": "they're",
        "there": "there's",
    ]

    public init(entries: [(word: String, rank: Int32)]) {
        let sorted = entries
            .map { (word: $0.word.lowercased(), rank: $0.rank) }
            .sorted { $0.word < $1.word }

        var uniqueWords: [String] = []
        var uniqueRanks: [Int32] = []
        uniqueWords.reserveCapacity(sorted.count)
        uniqueRanks.reserveCapacity(sorted.count)
        for entry in sorted where uniqueWords.last != entry.word {
            uniqueWords.append(entry.word)
            uniqueRanks.append(entry.rank)
        }

        var index: [Character: Range<Int>] = [:]
        var cursor = 0
        while cursor < uniqueWords.count {
            guard let first = uniqueWords[cursor].first else { cursor += 1; continue }
            var end = cursor + 1
            while end < uniqueWords.count, uniqueWords[end].first == first { end += 1 }
            index[first] = cursor..<end
            cursor = end
        }

        self.words = uniqueWords
        self.ranks = uniqueRanks
        self.firstCharacterIndex = index

        // Build the elision index: strip apostrophes, keep only the spellings
        // that are NOT themselves words, and only where a single contraction
        // claims that spelling (so an ambiguous stripping is never guessed at).
        let wordSet = Set(uniqueWords)
        var restorations: [String: (word: String, rank: Int32)] = [:]
        var ambiguous: Set<String> = []
        for (offset, word) in uniqueWords.enumerated() where word.contains("'") {
            let stripped = word.replacingOccurrences(of: "'", with: "")
            guard !stripped.isEmpty, !wordSet.contains(stripped) else { continue }
            let rank = uniqueRanks[offset]
            if let existing = restorations[stripped] {
                // Two contractions claim one spelling. Keep the clearly more
                // frequent one; if they are close, drop both rather than guess.
                if rank < existing.rank {
                    restorations[stripped] = (word, rank)
                } else {
                    ambiguous.insert(stripped)
                }
            } else {
                restorations[stripped] = (word, rank)
            }
        }
        for key in ambiguous { restorations.removeValue(forKey: key) }
        self.apostropheRestorations = restorations.mapValues { $0.word }

        // Bar-suggestion index: for every stripped spelling, the highest-rank
        // contraction that those exact letters spell — whether or not the
        // stripped form is itself a word. Unlike `restorations` above, this
        // KEEPS the "stripped is a valid word" case (were/we're, its/it's,
        // wed/we'd, ill/I'll) because those are exactly the valid-word
        // confusables worth a one-tap suggestion.
        var suggestions: [String: (word: String, rank: Int32)] = [:]
        var ambiguousSuggestions: Set<String> = []
        for (offset, word) in uniqueWords.enumerated() where word.contains("'") {
            let stripped = word.replacingOccurrences(of: "'", with: "").lowercased()
            guard !stripped.isEmpty, stripped.count >= 2 else { continue }
            let rank = uniqueRanks[offset]
            if let existing = suggestions[stripped] {
                if rank < existing.rank {
                    suggestions[stripped] = (word: word, rank: rank)
                } else {
                    ambiguousSuggestions.insert(stripped)
                }
            } else {
                suggestions[stripped] = (word: word, rank: rank)
            }
        }
        for key in ambiguousSuggestions { suggestions.removeValue(forKey: key) }
        // Seed the pairs the stripping index cannot express (your/you're,
        // their/they're, there/there's); the stripped forms then override so a
        // collision resolves to the genuinely-strippable one.
        for (key, value) in Self.explicitContractionSuggestions { suggestions[key] = (word: value, rank: 0) }
        self.contractionSuggestions = suggestions.mapValues { $0.word }
    }

    /// The contraction the user meant when they left the apostrophe out, or nil
    /// if this spelling is a real word, unknown, or ambiguous. See
    /// `apostropheRestorations`.
    public func apostropheRestoration(of word: String) -> String? {
        apostropheRestorations[Self.normalized(word)]
    }

    /// The CONTRACTION counterpart of a validly-typed word, for the bar's tap
    /// suggestion — the inverse of `apostropheRestoration`. Where restoration
    /// fixes an OOV spelling ("youre" -> "you're"), this answers "the user
    /// typed a VALID word ('were', 'its', 'your') whose contraction those exact
    /// letters spell ('we're', 'it's', 'you're')". Because the typed form IS a
    /// real word, it is never auto-committed (founder rule): it is offered as
    /// a one-tap suggestion so typing contractions feels natural without
    /// second-guessing a correctly-typed word.
    public func contractionSuggestion(for word: String) -> String? {
        let key = Self.normalized(word)
        guard !key.contains("'"), rank(of: key) != nil else { return nil }
        let suggestion = contractionSuggestions[key]
        guard let suggestion, suggestion.lowercased() != key else { return nil }
        return suggestion
    }

    /// Lowercased, with a typographic apostrophe folded back to a straight one.
    ///
    /// The lexicon stores "you're" with U+0027, but with smart quotes enabled
    /// the keyboard types U+2019 — so without folding, every contraction it had
    /// just correctly inserted would read back as out-of-vocabulary and become
    /// a correction target.
    static func normalized(_ word: String) -> String {
        let lowered = word.lowercased()
        guard lowered.contains("\u{2019}") else { return lowered }
        return lowered.replacingOccurrences(of: "\u{2019}", with: "'")
    }

    public var isEmpty: Bool { words.isEmpty }
    public var count: Int { words.count }

    public func contains(_ word: String) -> Bool {
        rank(of: word) != nil
    }

    public func rank(of word: String) -> Int32? {
        let needle = Self.normalized(word)
        guard let first = needle.first, let range = firstCharacterIndex[first] else { return nil }
        var low = range.lowerBound
        var high = range.upperBound
        while low < high {
            let mid = (low + high) / 2
            if words[mid] < needle { low = mid + 1 } else { high = mid }
        }
        guard low < range.upperBound, words[low] == needle else { return nil }
        return ranks[low]
    }

    /// All words starting with `prefix`, best-ranked first, capped at `limit`.
    public func completions(prefix: String, limit: Int) -> [String] {
        guard limit > 0 else { return [] }
        let needle = prefix.lowercased()
        guard let first = needle.first, let range = firstCharacterIndex[first] else { return [] }

        var low = range.lowerBound
        var high = range.upperBound
        while low < high {
            let mid = (low + high) / 2
            if words[mid] < needle { low = mid + 1 } else { high = mid }
        }

        var matches: [(String, Int32)] = []
        var cursor = low
        while cursor < range.upperBound, words[cursor].hasPrefix(needle) {
            matches.append((words[cursor], ranks[cursor]))
            cursor += 1
            // Guard against a pathological prefix ("a") scanning thousands of
            // entries on the typing path.
            if matches.count >= 256 { break }
        }
        return matches.sorted { $0.1 < $1.1 }.prefix(limit).map { $0.0 }
    }

    /// Words within `maxDistance` edits of `word`, best first.
    /// Candidates are pre-filtered by length and by first letter (or its
    /// keyboard neighbours) so this stays cheap enough for the typing path.
    public func neighbours(of word: String, maxDistance: Int, limit: Int) -> [(word: String, distance: Int, rank: Int32)] {
        guard limit > 0, !word.isEmpty else { return [] }
        let needle = Array(Self.normalized(word))
        guard let first = needle.first else { return [] }

        var buckets: [Character] = [first]
        buckets.append(contentsOf: QWERTYAdjacency.neighbours(of: first))
        if needle.count > 1 { buckets.append(needle[1]) }   // covers a transposed first pair

        var results: [(String, Int, Int32)] = []
        var seen = Set<Character>()

        for bucket in buckets where !seen.contains(bucket) {
            seen.insert(bucket)
            guard let range = firstCharacterIndex[bucket] else { continue }
            for index in range {
                let candidate = words[index]
                let delta = candidate.count - needle.count
                if delta > maxDistance || -delta > maxDistance { continue }
                let distance = EditDistance.damerauLevenshtein(Array(candidate), needle, cutoff: maxDistance)
                if distance <= maxDistance {
                    results.append((candidate, distance, ranks[index]))
                }
            }
        }

        results.sort { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
            return lhs.2 < rhs.2
        }
        return results.prefix(limit).map { (word: $0.0, distance: $0.1, rank: $0.2) }
    }
}

// MARK: - Edit distance

public enum EditDistance {

    /// Damerau-Levenshtein with an early cutoff. Returns `cutoff + 1` as soon
    /// as it can prove the true distance exceeds `cutoff`.
    ///
    /// Three rolling rows, rotated by index so nothing is allocated inside the
    /// loop. O(n·m) time, O(m) space, three allocations total per call.
    public static func damerauLevenshtein(_ lhs: [Character], _ rhs: [Character], cutoff: Int) -> Int {
        let n = lhs.count
        let m = rhs.count
        if n == 0 { return m }
        if m == 0 { return n }
        if abs(n - m) > cutoff { return cutoff + 1 }

        // rows[0] = row-2, rows[1] = row-1, rows[2] = current, rotated below.
        var rows = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: 3)
        var beforePrevious = 0
        var previous = 1
        var current = 2
        for column in 0...m { rows[previous][column] = column }

        for row in 1...n {
            rows[current][0] = row
            var rowMinimum = row
            for column in 1...m {
                let cost = lhs[row - 1] == rhs[column - 1] ? 0 : 1
                var value = min(rows[current][column - 1] + 1,     // insertion
                                rows[previous][column] + 1,        // deletion
                                rows[previous][column - 1] + cost) // substitution
                if row > 1, column > 1,
                   lhs[row - 1] == rhs[column - 2],
                   lhs[row - 2] == rhs[column - 1] {
                    value = min(value, rows[beforePrevious][column - 2] + 1)   // transposition
                }
                rows[current][column] = value
                if value < rowMinimum { rowMinimum = value }
            }
            if rowMinimum > cutoff { return cutoff + 1 }
            let recycled = beforePrevious
            beforePrevious = previous
            previous = current
            current = recycled
        }
        return rows[previous][m]
    }
}

// MARK: - Keyboard adjacency

/// Physical QWERTY neighbours, used to prefer corrections that are plausible
/// fat-finger slips over corrections that are merely close in edit distance.
public enum QWERTYAdjacency {

    private static let table: [Character: String] = [
        "q": "wa",   "w": "qeas",  "e": "wrsd",  "r": "etdf",  "t": "ryfg",
        "y": "tugh",  "u": "yihj",  "i": "uojk",  "o": "ipkl",  "p": "ol",
        "a": "qwsz",  "s": "awedxz", "d": "serfcx", "f": "drtgvc", "g": "ftyhbv",
        "h": "gyujnb", "j": "huikmn", "k": "jiolm", "l": "kop",
        "z": "asx",   "x": "zsdc",  "c": "xdfv",  "v": "cfgb",  "b": "vghn",
        "n": "bhjm",  "m": "njk",
    ]

    public static func neighbours(of character: Character) -> [Character] {
        guard let row = table[Character(String(character).lowercased())] else { return [] }
        return Array(row)
    }

    public static func areAdjacent(_ lhs: Character, _ rhs: Character) -> Bool {
        neighbours(of: lhs).contains(Character(String(rhs).lowercased()))
    }

    /// Row/column of each letter on a staggered QWERTY, in key widths. The row
    /// offsets are the real physical stagger (home row sits a quarter key
    /// right of the top row; the bottom row three quarters).
    private static let position: [Character: (x: Double, y: Double)] = {
        let rows = [("qwertyuiop", 0.0), ("asdfghjkl", 0.25), ("zxcvbnm", 0.75)]
        var map: [Character: (x: Double, y: Double)] = [:]
        for (rowIndex, row) in rows.enumerated() {
            for (columnIndex, letter) in row.0.enumerated() {
                map[letter] = (x: Double(columnIndex) + row.1, y: Double(rowIndex))
            }
        }
        return map
    }()

    /// Straight-line distance between two keys, measured in key widths:
    /// neighbours are ~1 apart, "o" and "e" are ~6.
    ///
    /// Binary adjacency is too blunt to model a slip. Substituting a
    /// neighbouring key is the commonest typing error there is; substituting a
    /// key on the far side of the keyboard is not a slip at all, and treating
    /// the two identically let a frequent word win on frequency alone
    /// ("por" -> "per", founder report 2026-08-14, where o and e are six keys
    /// apart). Returns nil when either character is not a letter key.
    public static func keyDistance(from lhs: Character, to rhs: Character) -> Double? {
        guard let a = position[Character(String(lhs).lowercased())],
              let b = position[Character(String(rhs).lowercased())] else { return nil }
        return ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
    }
}

// MARK: - Engine

public final class LexiconSuggestionEngine: SuggestionProviding {

    /// Words shorter than this are never autocorrected — the false-positive
    /// cost is far higher than the benefit ("im" → "in", "ur" → "or").
    public static let minimumLengthForAutocorrect = 4

    /// A correction must be this much better-ranked than the literal to win.
    /// Prevents swapping a real (if rare) word for a common one.
    public static let rankAdvantageRequired: Int32 = 200

    /// The word list. Public so the context-aware corrector
    /// (`TapAwareCorrector`) can generate candidates + test "is this a real
    /// word" against the same lexicon this engine loaded, without a second copy.
    public let lexicon: Lexicon
    /// Words the user typed and kept (by dismissing an autocorrect). Bounded.
    /// In-memory only, cleared on dismissal — this is user text and must never
    /// be persisted (pre-flight/03 §1).
    private var sessionWords: Set<String> = []
    private static let maxSessionWords = 64

    /// literal -> corrected form the user KEPT this session — the mirror of
    /// `sessionWords`. Seeded from the durable AcceptedCorrections store at
    /// load and extended as corrections are committed-and-kept, so a literal
    /// the user has already accepted a correction for is corrected to the
    /// SAME accepted form (never re-litigated to a different candidate on
    /// re-edit) and the pair never oscillates. In-memory only, cleared on
    /// dismissal, exactly like `sessionWords`.
    private var sessionAccepted: [String: String] = [:]
    private static let maxSessionAccepted = 64

    /// Contacts + text-replacement pairs from `UILexicon`. Also user data:
    /// in-memory only, never written anywhere.
    private var supplementary: [String: String] = [:]

    public init(lexicon: Lexicon) {
        self.lexicon = lexicon
    }

    public var lexiconSize: Int { lexicon.count }

    // MARK: SuggestionProviding

    public func suggestions(forPartialWord word: String,
                            precedingText: String,
                            limit: Int) -> [Suggestion] {
        guard limit > 0 else { return [] }
        guard !word.isEmpty else { return [] }

        let lowered = word.lowercased()
        var results: [Suggestion] = []
        var seen: Set<String> = []

        // Slot 1 is always the literal, so autocorrect is never inescapable.
        results.append(Suggestion(text: word, kind: .literal, isDefault: false))
        seen.insert(lowered)

        // Text replacements ("omw" → "On my way!") win the default slot.
        if let expansion = supplementary[lowered], !seen.contains(expansion.lowercased()) {
            results.append(Suggestion(text: expansion, kind: .correction, isDefault: true))
            seen.insert(expansion.lowercased())
        }

        let correction = autocorrection(for: word)
        if let correction, !seen.contains(correction.text.lowercased()) {
            results.append(Suggestion(text: Self.matchCase(of: word, to: correction.text),
                                      kind: .correction,
                                      isDefault: results.allSatisfy { !$0.isDefault }))
            seen.insert(correction.text.lowercased())
        }

        for completion in lexicon.completions(prefix: lowered, limit: limit) {
            guard results.count < limit else { break }
            guard !seen.contains(completion) else { continue }
            results.append(Suggestion(text: Self.matchCase(of: word, to: completion), kind: .completion))
            seen.insert(completion)
        }

        return Array(results.prefix(limit))
    }

    public func autocorrection(for word: String) -> Suggestion? {
        let lowered = word.lowercased()
        // An explicitly accepted literal→corrected pair (this session, seeded
        // from the durable store) is a user-confirmed signal: they have kept
        // this exact correction, so it overrides even the length heuristic —
        // this is not a guess about a short word, it is what this user keeps.
        // A REJECTION (`sessionWords`) always wins over an acceptance, so if
        // this session the user has said the literal is fine, we never bring
        // the accepted form back even if a stale acceptance is present.
        if let accepted = sessionAccepted[lowered], !sessionWords.contains(lowered) {
            return Suggestion(text: accepted, kind: .correction, isDefault: true)
        }
        guard lowered.count >= Self.minimumLengthForAutocorrect else { return nil }
        guard !sessionWords.contains(lowered) else { return nil }
        guard lowered.allSatisfy({ $0.isLetter }) else { return nil }

        let literalRank = lexicon.rank(of: lowered)
        let maxDistance = lowered.count >= 7 ? 2 : 1
        let candidates = lexicon.neighbours(of: lowered, maxDistance: maxDistance, limit: 3)

        guard let best = candidates.first(where: { $0.word != lowered }) else { return nil }

        if let literalRank {
            // The typed word is a real word. Only override it if the candidate
            // is one edit away AND dramatically more common.
            guard best.distance == 1, best.rank + Self.rankAdvantageRequired < literalRank else {
                return nil
            }
        }

        return Suggestion(text: best.word, kind: .correction, isDefault: true)
    }

    // MARK: Session state

    /// Whether the user already told us this word is fine (kept it against a
    /// correction this session). The context-corrector path consults this so a
    /// rejected correction is not re-applied at the next space.
    public func hasUserKept(_ word: String) -> Bool {
        sessionWords.contains(word.lowercased())
    }

    /// Record that the user rejected a correction for this word, so we stop
    /// offering it for the rest of the session.
    public func rememberUserChoice(_ word: String) {
        let lowered = word.lowercased()
        guard !lowered.isEmpty else { return }
        if sessionWords.count >= Self.maxSessionWords { sessionWords.removeFirst() }
        sessionWords.insert(lowered)
    }

    /// Whether the user already kept a correction for this literal this
    /// session — the partner of `hasUserKept`.
    public func hasAcceptedCorrection(forLiteral literal: String) -> Bool {
        sessionAccepted[literal.lowercased()] != nil
    }

    /// The corrected form the user kept for this literal this session.
    public func acceptedCorrection(forLiteral literal: String) -> String? {
        sessionAccepted[literal.lowercased()]
    }

    /// Record that the user kept a correction of `literal` → `corrected` (a
    /// committed word that survived to the next word boundary without a
    /// revert). Seeded from the durable store and extended live. Eligibility is
    /// the durable store's own `isRecordable` so the session table and the
    /// durable store can never diverge on what a recordable pair is.
    public func rememberAcceptedCorrection(literal: String, corrected: String) {
        let l = literal.lowercased()
        let c = corrected.lowercased()
        guard AcceptedCorrectionsStore.isRecordable(l, c) else { return }
        if sessionAccepted.count >= Self.maxSessionAccepted,
           sessionAccepted[l] == nil,
           let evict = sessionAccepted.keys.first {
            sessionAccepted.removeValue(forKey: evict)
        }
        sessionAccepted[l] = c
    }

    /// Drop an accepted correction — used when the user later REVERTS it, so a
    /// rejection always wins over an earlier acceptance.
    public func forgetAcceptedCorrection(forLiteral literal: String) {
        sessionAccepted.removeValue(forKey: literal.lowercased())
    }

    /// Merge OS-provided text replacements and contact names.
    public func setSupplementaryEntries(_ entries: [(userInput: String, documentText: String)]) {
        supplementary.removeAll(keepingCapacity: false)
        for entry in entries.prefix(512) {
            supplementary[entry.userInput.lowercased()] = entry.documentText
        }
    }

    /// Drop everything derived from the user's typing or contacts. Called on
    /// dismissal, when the buffer is dropped for any reason, and on memory
    /// pressure.
    public func clearSessionState() {
        sessionWords.removeAll(keepingCapacity: false)
        sessionAccepted.removeAll(keepingCapacity: false)
        supplementary.removeAll(keepingCapacity: false)
    }

    /// Drop only what the user's typing in *this* field taught the engine: the
    /// words they refused a correction for.
    ///
    /// Deliberately NOT `clearSessionState()`. The supplementary entries are
    /// the OS's own text replacements and contact names, requested once per
    /// appearance in `requestSupplementaryLexicon`; nothing re-requests them
    /// when focus merely moves to another field, so clearing them there would
    /// silently disable text replacements ("omw") for the rest of the session.
    /// They are not field state and they are not this field's user text.
    public func clearFieldSessionState() {
        sessionWords.removeAll(keepingCapacity: false)
        sessionAccepted.removeAll(keepingCapacity: false)
    }

    // MARK: Case

    /// Mirror the capitalisation of what the user typed onto the suggestion.
    static func matchCase(of typed: String, to candidate: String) -> String {
        guard let firstTyped = typed.first else { return candidate }
        if typed.count > 1, typed.allSatisfy({ !$0.isLowercase && $0.isLetter }) {
            return candidate.uppercased()
        }
        if firstTyped.isUppercase {
            return candidate.prefix(1).uppercased() + candidate.dropFirst()
        }
        return candidate
    }
}

// MARK: - Lexicon loading

public enum LexiconLoader {

    /// Parses the bundled word list.
    ///
    /// Format: one entry per line, `word` or `word<TAB>rank`. Lines starting
    /// with `#` and blank lines are ignored. When rank is absent, the line
    /// number is used, so a plain frequency-ordered word list works as-is.
    public static func parse(_ contents: String) -> Lexicon {
        var entries: [(word: String, rank: Int32)] = []
        entries.reserveCapacity(16_384)
        var implicitRank: Int32 = 0

        contents.enumerateLines { line, _ in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return }
            let parts = trimmed.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: true)
            let word = String(parts[0]).lowercased()
            guard !word.isEmpty else { return }
            let rank: Int32
            if parts.count > 1, let parsed = Int32(parts[1].trimmingCharacters(in: .whitespaces)) {
                rank = parsed
            } else {
                rank = implicitRank
            }
            implicitRank += 1
            entries.append((word: word, rank: rank))
        }

        return Lexicon(entries: entries)
    }

    /// Loads `lexicon-en.txt` from a bundle. Returns an empty lexicon on
    /// failure — a missing lexicon degrades suggestions, it must never prevent
    /// typing.
    public static func load(named name: String = "lexicon-en",
                            extension ext: String = "txt",
                            in bundle: Bundle) -> Lexicon {
        guard let url = bundle.url(forResource: name, withExtension: ext),
              let contents = try? String(contentsOf: url, encoding: .utf8) else {
            return Lexicon(entries: [])
        }
        return parse(contents)
    }
}

// MARK: - Word-boundary editing (pure, testable)

/// The arithmetic behind "replace the word the cursor is sitting in".
/// Kept separate from the proxy so it can be tested without UIKit.
public enum TextEditing {

    /// Characters that end a word for suggestion purposes.
    public static func isWordBoundary(_ character: Character) -> Bool {
        // U+2019 counts too: with smart quotes on that is the apostrophe our
        // own corrections insert, and treating it as a boundary would split
        // a contraction into two words for every decision downstream.
        !(character.isLetter || character.isNumber
          || character == "'" || character == "\u{2019}" || character == "-")
    }

    /// Punctuation that finishes the word before it, and so must commit the
    /// pending autocorrection exactly as a space does (founder report,
    /// 2026-08-14: "placing a period after a word should activate autocorrect
    /// the same way putting a space does ... or a comma or question mark").
    ///
    /// Deliberately only the marks that CLOSE a word. An apostrophe and a
    /// hyphen live inside words, and an opening bracket or quote starts one, so
    /// none of them mean the word before is finished — several are not even
    /// word boundaries above.
    public static func commitsPendingWord(_ text: String) -> Bool {
        guard text.count == 1, let character = text.first else { return false }
        return ".,!?;:".contains(character)
    }

    /// The partial word immediately before the cursor. Empty when the cursor
    /// sits after a boundary character.
    public static func currentWord(before text: String) -> String {
        var characters: [Character] = []
        for character in text.reversed() {
            if isWordBoundary(character) { break }
            characters.append(character)
            if characters.count > 64 { break }   // pathological input guard
        }
        return String(characters.reversed())
    }

    /// True when the cursor is in the middle of a word, judged by the text
    /// AFTER it (founder report, 2026-08-19: "finish typing a word, autocorrect
    /// works, continue typing, then go back to change the word I had typed and
    /// the keyboard adds characters that shouldn't be there").
    ///
    /// Every other function here reads only the text before the cursor, which
    /// makes "the current word" the fragment to the left of the cursor. That is
    /// correct while typing forwards and wrong the moment the user goes back
    /// into a settled word: a replacement then removes the fragment, inserts
    /// itself, and leaves the rest of the word stranded behind the cursor as
    /// characters nobody typed. There is no safer delete count for that case —
    /// a partial replacement is the same debris, smaller — so the only correct
    /// answer is to decline the edit and let the user's own keystroke through.
    ///
    /// Empty text is NOT mid-word: a stale or empty proxy reading must behave
    /// exactly as it did before this guard existed.
    public static func isCaretInsideWord(after text: String) -> Bool {
        guard let next = text.first else { return false }
        return !isWordBoundary(next)
    }

    /// The characters a key can record versus the characters that can reach the
    /// document. `insertCharacter` runs key text through `typographic`, which
    /// rewrites `'` to U+2019 on any host with smart quotes on (the default),
    /// so a word typed with an apostrophe is spelled with U+2019 in the
    /// document while Aura's own trace still holds U+0027. Without folding the
    /// two, every contraction and possessive would look like a different word.
    ///
    /// Only the quote forms are folded: they are the only substitution the
    /// insertion path makes, and folding more would start forgiving real
    /// differences between what was typed and what is in the document.
    public static func folded(_ character: Character) -> Character {
        switch character {
        case "\u{2019}", "\u{2018}", "\u{02BC}": return "'"
        default: return character
        }
    }

    public static func folded(_ text: String) -> String {
        String(text.map(folded))
    }

    /// A suffix test that ignores the quote substitution above. Folding is
    /// one character for one character, so counts and offsets are unchanged.
    public static func hasFoldedSuffix(_ text: String, _ suffix: String) -> Bool {
        text.count >= suffix.count && folded(String(text.suffix(suffix.count))) == folded(suffix)
    }

    /// Whether an automatic replacement of `currentWord` may run at all.
    ///
    /// The gh#257 guard reads `documentContextAfterInput` and treats an empty
    /// string as "not mid-word". Apple documents no freshness guarantee for
    /// that property, third-party keyboards report it truncated at line and
    /// paragraph boundaries and out of sync with the caret in some hosts, and
    /// the empty string is ALSO what a caret at the end of the document
    /// returns. So the after-read alone cannot decide, and when it is stale the
    /// original corruption returns: the fragment is replaced and the rest of
    /// the word is stranded.
    ///
    /// This is the second, independent signal. Aura records the characters it
    /// inserted for the word being typed (`TapTrace.typedWord`), synchronously,
    /// with no proxy read involved. A replacement may run only when those
    /// characters spell the word in front of the caret. Everything else fails
    /// CLOSED: a word Aura did not type (paste, dictation, autofill, or the
    /// letters that were already there when the caret was moved into them) is
    /// left alone, and the user's own keystroke still lands.
    ///
    /// - Parameters:
    ///   - currentWord: `currentWord(before:)` at commit time.
    ///   - typedWord: the characters Aura recorded for this word, or nil when
    ///     the trace could not be represented.
    ///   - followingText: `documentContextAfterInput`, possibly stale/empty.
    public static func commitIsTrustworthy(currentWord: String,
                                           typedWord: String?,
                                           followingText: String) -> Bool {
        // Unchanged hard veto: whatever the trace says, text continuing after
        // the caret means the caret is inside a word.
        guard !isCaretInsideWord(after: followingText) else { return false }
        // No record of typing this word: it was not typed here, so it is not
        // Aura's to rewrite. This is also the fail-safe for a caret Aura moved
        // itself without a confirmed proxy refresh — the trace is empty after
        // a space-bar drag, exactly when `before` may describe the old caret.
        guard let typedWord, !typedWord.isEmpty else { return false }
        return folded(typedWord) == folded(currentWord)
    }

    /// How many `deleteBackward()` calls and what text to insert, to swap the
    /// current word for `replacement`.
    ///
    /// `followingText` is `documentContextAfterInput`. When the cursor sits
    /// inside a word the plan is empty (`deleteCount == 0`), which callers
    /// already treat as "there was nothing to replace" and refuse the edit.
    /// See `isCaretInsideWord(after:)` for why refusing beats a shorter delete.
    public static func replacementPlan(precedingText: String,
                                       followingText: String = "",
                                       replacement: String) -> (deleteCount: Int, insert: String) {
        guard !isCaretInsideWord(after: followingText) else {
            return (deleteCount: 0, insert: replacement)
        }
        let word = currentWord(before: precedingText)
        return (deleteCount: word.count, insert: replacement)
    }

    /// True when the character just typed should commit an autocorrection.
    public static func commitsAutocorrection(_ character: Character) -> Bool {
        character == " " || character == "\n" || character == "." || character == ","
            || character == "!" || character == "?" || character == ";" || character == ":"
    }

    /// How many `deleteBackward()` calls and what text to insert, to undo an
    /// autocorrection that silently replaced `literal` with `corrected` and was
    /// then followed by the space that committed it. The `+1` accounts for
    /// that space — the caller deletes it along with the correction and puts
    /// the literal back with no trailing space, so the user can keep typing
    /// or add their own.
    public static func revertPlan(literal: String,
                                  corrected: String) -> (deleteCount: Int, insert: String) {
        (deleteCount: corrected.count + 1, insert: literal)
    }

    /// What the backspace that follows an autocorrection should do — or `nil`
    /// when it cannot be a revert at all (gh#259).
    ///
    /// The revert may only fire while the caret is still immediately after the
    /// corrected word. Every branch below is anchored on the document TAIL,
    /// because that is the only caret evidence that survives the asynchronous
    /// proxy. When none of them match, the caret has moved (a drag, or a host
    /// selection change) and a fixed-count delete would erase a different word.
    ///
    /// Returning `nil` vs. returning a plan is the whole difference between
    /// this bug and correct behaviour. The controller used to return from
    /// `revertCorrection` silently in this case — nothing was deleted, and the
    /// user's backspace was swallowed. A refusal has to be *reachable* by the
    /// caller so it can fall through to an ordinary single delete: the user
    /// pressed backspace, and one character should go. Declining the revert is
    /// right; declining the keystroke is not.
    /// - Parameters:
    ///   - prefixBeforeWord: when supplied, the text before the corrected word
    ///     that the caller observed at the moment it armed the revert. The
    ///     plan is refused unless the document still has exactly that prefix,
    ///     which is the only position-independent proof that the caret has not
    ///     moved since (KNOWN-9). A caret move changes `precedingText`, so a
    ///     revert can no longer fire at a different occurrence of the same
    ///     word. Optional, so existing callers keep the suffix-only contract.
    public static func revertPlan(precedingText: String,
                                  literal: String,
                                  corrected: String,
                                  prefixBeforeWord: String? = nil) -> (deleteCount: Int, insert: String)? {
        guard let plan: (deleteCount: Int, insert: String) = {
            // Suffix tests are quote-folded: a correction containing an
            // apostrophe reaches the document through `typographic` as U+2019,
            // while the caller holds the straight-quote form. Without folding,
            // reverting every contraction would silently fail.
            if hasFoldedSuffix(precedingText, corrected + " ") {
                // Committed by a space: delete the word and the space that
                // committed it.
                return revertPlan(literal: literal, corrected: corrected)
            }
            if precedingText.count > corrected.count,
               let trailing = precedingText.last,
               commitsPendingWord(String(trailing)),
               hasFoldedSuffix(String(precedingText.dropLast()), corrected) {
                // Committed by word-ending punctuation: delete the word and the
                // mark so the user is back to their literal with no stray mark.
                return (deleteCount: corrected.count + 1, insert: literal)
            }
            if hasFoldedSuffix(precedingText, corrected) {
                // The corrected word is the exact tail with no commit character
                // after it: delete only the word.
                return (deleteCount: corrected.count, insert: literal)
            }
            // The caret is no longer after the corrected word (or the proxy is
            // stale). This is the decline; the caller must let the plain
            // backspace through.
            return nil
        }() else { return nil }

        if let prefixBeforeWord,
           String(precedingText.dropLast(plan.deleteCount)) != prefixBeforeWord {
            // The text before the corrected word is not what it was when the
            // revert was armed: the caret moved (or the host edited), so this
            // occurrence of the word is not the one the user is undoing.
            return nil
        }
        return plan
    }

    /// True when `current` is `previous` plus or minus a contiguous edit at its
    /// end — i.e. the caret has not jumped somewhere the document's own growth
    /// and shrinkage cannot explain.
    ///
    /// Used to drop stale per-word state when the host moves the caret without
    /// telling us (gh#258). The test is deliberately coarse, because
    /// `documentContextBeforeInput` is a BOUNDED window that slides as the
    /// document grows: once the window is full, typing one character removes one
    /// character from its front, so neither string is a prefix of the other even
    /// though nothing jumped. A whole-string prefix test would therefore call
    /// every keystroke of a long message a caret move and silently disable
    /// spatial scoring for exactly the people who write most.
    ///
    /// So: a short anchor taken from the tail of each string has to occur
    /// somewhere in the other. Growth puts the previous tail inside the current
    /// window; shrinkage puts the current tail inside the previous window; a
    /// jump into different text puts neither. Very short documents are treated
    /// as contiguous, because every change to them is a small edit by
    /// construction.
    ///
    /// Errs toward `true`: calling a jump contiguous leaves the stale trace in
    /// place, which `TapTrace.describes(word:)` still refuses to use unless the
    /// typed characters match. Calling a normal keystroke discontinuous would
    /// throw away good state every time.
    public static func isContiguousChange(previous: String,
                                          current: String,
                                          fullWindow: Int = 64,
                                          anchor: Int = 12) -> Bool {
        if previous == current { return true }
        // Short enough that the proxy's context window cannot have slid: the
        // strings are the whole neighbourhood of the caret, so the relation is
        // exact.
        if max(previous.count, current.count) <= fullWindow {
            return current.hasPrefix(previous) || previous.hasPrefix(current)
        }
        // Long enough that the window HAS slid: one character typed removes one
        // from the front, so compare short tails rather than whole strings.
        let previousTail = previous.suffix(anchor)
        let currentTail = current.suffix(anchor)
        return current.contains(previousTail) || previous.contains(currentTail)
    }
}

// MARK: - UIKit extras

#if canImport(UIKit)
import UIKit

public extension LexiconSuggestionEngine {

    /// Merge the OS's supplementary lexicon (text replacements + contact
    /// names). Available with Full Access OFF — Apple lists the common-words
    /// lexicon as an always-on capability.
    ///
    /// PRIVACY: `UILexicon` contains contact names. They stay in this object's
    /// memory, are never written to the App Group, never scored, and are
    /// dropped by `clearSessionState()` on dismissal.
    func absorb(_ lexicon: UILexicon) {
        setSupplementaryEntries(lexicon.entries.map {
            (userInput: $0.userInput, documentText: $0.documentText)
        })
    }
}
#endif

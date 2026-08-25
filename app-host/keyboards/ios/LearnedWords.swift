//
//  LearnedWords.swift
//  AuraKeyboard
//
//  The keyboard learns the user's own vocabulary — the words no shipped list
//  will ever cover — so autocorrect stops fighting how they actually write.
//  (Founder decision 2026-08-25; privacy carve-out specified in
//  pre-flight/03 §"Learned vocabulary".)
//
//  WHAT IT STORES, EXACTLY: single lower-cased words, 2–24 letters, that the
//  user typed and kept. Never a sentence, never a pair of words, never
//  punctuation, never anything from an email/URL field. This is typed text —
//  the one thing Aura promises not to keep — so the carve-out is as narrow as
//  it can be made and every property below is load-bearing:
//
//   * PRIVATE TO THE KEYBOARD PROCESS. The file lives in the extension's own
//     sandbox, NOT the App Group: the architecture rule is that the HOST
//     NEVER SEES TYPED TEXT (KeyboardConfig.KeywordCueSet has the same
//     constraint in the other direction). The host's "clear learned words"
//     button therefore cannot delete the file itself — it raises a wipe
//     token in shared defaults (`AuraWire.learnedWordsWipeRequestKey`) and
//     the keyboard honours it on next activation.
//   * DEVICE-ONLY. Excluded from backup, never synced, never logged, no
//     network path exists in this process (pre-flight/03 §2).
//   * TYPO-GATED (research: AOSP/SwiftKey learn on repetition; iOS learns
//     immediately and memorises typos, which its own forensics literature
//     documents). A word is learned after being typed and kept TWICE, or
//     immediately when the user REVERTS an autocorrection of it — an
//     explicit "that word was right" signal.
//   * BLOCKLIST-SCREENED. A learned word becomes protected vocabulary, and
//     the slur blocklist applies to learned words exactly as it applies to
//     the shipped lexicon (lexicon-blocklist.txt, bundled).
//   * BOUNDED + REVERSIBLE. Capped (least-recently-used eviction); accepting
//     a bar correction away from a learned word quietly demotes it; the host
//     wipe clears everything in one step.
//
//  PURE SWIFT — the store is plain state + Codable, fully unit-tested on
//  Linux. Platform I/O (file protection, backup exclusion, container paths)
//  is confined to the `#if canImport(Darwin)` loader at the bottom, the same
//  split KeyboardConfig uses.
//

import Foundation

/// The learned-vocabulary store. Value-semantic state with explicit
/// mutations; the owner decides when to persist (`encoded()`).
public struct LearnedWordsStore: Equatable, Sendable {

    // MARK: Tunables

    /// Letters only, and bounded: shorter than 2 is never vocabulary, longer
    /// than 24 is not a word someone types twice on purpose.
    public static let minimumLength = 2
    public static let maximumLength = 24

    /// Times an unknown word must be typed-and-kept before it is believed.
    /// One occurrence is as likely a typo as a word; the research pattern
    /// (AOSP user-history, SwiftKey) is repetition-gated admission.
    public static let usesRequired = 2

    /// Hard cap; least-recently-used words are evicted past it. 1000 covers
    /// years of personal vocabulary at a few new words a week.
    public static let capacity = 1000

    /// Pending candidates are bounded too — they are also typed text.
    public static let candidateCapacity = 500

    // MARK: State

    /// word -> last-use tick. Membership here is what protects a word.
    public private(set) var words: [String: UInt64] = [:]
    /// word -> times seen, for words not yet believed.
    public private(set) var candidates: [String: Int] = [:]
    /// Monotonic logical clock; advanced by every observation. Persisted so
    /// recency survives restarts without wall-clock timestamps (a per-word
    /// date would say when each word was typed, which is more than recency
    /// needs — iOS's dynamic-text.dat drew forensic attention for less).
    public private(set) var tick: UInt64 = 0
    /// The last host wipe token honoured; see `honourWipeToken`.
    public private(set) var honouredWipeToken: UInt64 = 0

    /// Words that must never be learned. Loaded from the bundled
    /// lexicon-blocklist.txt; a store without a blocklist learns nothing
    /// (fail closed) unless explicitly built for tests.
    public var blockedWords: Set<String> = []

    public init() {}

    // MARK: Eligibility

    /// Whether this token is even a candidate for learning. The caller has
    /// already established it is out-of-vocabulary and was committed in an
    /// ordinary text field.
    public static func isLearnable(_ word: String) -> Bool {
        let lowered = word.lowercased()
        guard lowered.count >= minimumLength, lowered.count <= maximumLength else { return false }
        return lowered.allSatisfy { $0.isLetter }
    }

    // MARK: Queries

    public func contains(_ word: String) -> Bool {
        words[word.lowercased()] != nil
    }

    /// The set the corrector treats as additional known words.
    public var knownWords: Set<String> { Set(words.keys) }

    // MARK: Mutations (all return true when state changed and needs saving)

    /// The user committed an unknown word and the keyboard left it alone.
    /// Counts toward admission; promotes at `usesRequired`.
    @discardableResult
    public mutating func observeKeptWord(_ word: String) -> Bool {
        let lowered = word.lowercased()
        guard Self.isLearnable(lowered), !blockedWords.contains(lowered),
              words[lowered] == nil else { return touchIfLearned(lowered) }
        tick += 1
        let seen = (candidates[lowered] ?? 0) + 1
        if seen >= Self.usesRequired {
            candidates.removeValue(forKey: lowered)
            admit(lowered)
        } else {
            candidates[lowered] = seen
            trimCandidates()
        }
        return true
    }

    /// The user reverted an autocorrection back to their own word — the
    /// explicit signal, learned immediately.
    @discardableResult
    public mutating func learnFromRevert(_ word: String) -> Bool {
        let lowered = word.lowercased()
        guard Self.isLearnable(lowered), !blockedWords.contains(lowered),
              words[lowered] == nil else { return touchIfLearned(lowered) }
        tick += 1
        candidates.removeValue(forKey: lowered)
        admit(lowered)
        return true
    }

    /// The user accepted a correction AWAY from this word — it was probably a
    /// learned typo after all. Quiet removal (founder: wipe-all + auto-demote).
    @discardableResult
    public mutating func demote(_ word: String) -> Bool {
        let lowered = word.lowercased()
        let hadWord = words.removeValue(forKey: lowered) != nil
        let hadCandidate = candidates.removeValue(forKey: lowered) != nil
        return hadWord || hadCandidate
    }

    /// Clear everything, recording the host token so the request is honoured
    /// exactly once. Token 0 never wipes (it is the "no request yet" value).
    @discardableResult
    public mutating func honourWipeToken(_ token: UInt64) -> Bool {
        guard token > honouredWipeToken else { return false }
        honouredWipeToken = token
        guard !words.isEmpty || !candidates.isEmpty else { return true }
        words.removeAll()
        candidates.removeAll()
        return true
    }

    private mutating func admit(_ lowered: String) {
        words[lowered] = tick
        if words.count > Self.capacity,
           let oldest = words.min(by: { $0.value < $1.value }) {
            words.removeValue(forKey: oldest.key)
        }
    }

    /// Keep a learned word's recency fresh so LRU eviction is honest.
    private mutating func touchIfLearned(_ lowered: String) -> Bool {
        guard words[lowered] != nil else { return false }
        tick += 1
        words[lowered] = tick
        return true
    }

    private mutating func trimCandidates() {
        // Candidates carry no recency; dropping an arbitrary one at the cap
        // is acceptable — a genuinely recurring word will earn its way back.
        while candidates.count > Self.candidateCapacity {
            if let key = candidates.keys.first { candidates.removeValue(forKey: key) }
        }
    }

    // MARK: Blocklist

    /// Parse the bundled lexicon-blocklist.txt (a byte-identical copy of
    /// scripts/data/lexicon-blocklist.txt — a test asserts they match).
    public static func parseBlocklist(_ text: String) -> Set<String> {
        Set(text.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") })
    }

    // MARK: Persistence (bytes only — no I/O here)

    private struct Snapshot: Codable {
        var version: Int
        var words: [String: UInt64]
        var candidates: [String: Int]
        var tick: UInt64
        var honouredWipeToken: UInt64
    }
    private static let version = 1

    public func encoded() throws -> Data {
        try JSONEncoder().encode(Snapshot(version: Self.version, words: words,
                                          candidates: candidates, tick: tick,
                                          honouredWipeToken: honouredWipeToken))
    }

    /// Decode a previously-saved store. Unknown versions fail closed to an
    /// empty store — stale vocabulary is recoverable, misread vocabulary is
    /// not. The blocklist is re-applied on load so a word blocked AFTER it
    /// was learned does not survive the update.
    public static func decode(_ data: Data, blockedWords: Set<String>) -> LearnedWordsStore {
        var store = LearnedWordsStore()
        store.blockedWords = blockedWords
        guard let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
              snapshot.version == version else { return store }
        store.words = snapshot.words.filter {
            !blockedWords.contains($0.key) && isLearnable($0.key)
        }
        store.candidates = snapshot.candidates.filter {
            !blockedWords.contains($0.key) && isLearnable($0.key)
        }
        store.tick = snapshot.tick
        store.honouredWipeToken = snapshot.honouredWipeToken
        return store
    }
}

// MARK: - Platform I/O

/// Owns the file. Apple-only, same split as KeyboardConfig: on Linux the pure
/// store above is what gets tested, and this type compiles to nothing.
public enum LearnedWordsFile {

    public static let filename = "aura-learned-words.json"

    #if canImport(Darwin)
    /// The extension's OWN Library directory — deliberately NOT the App Group
    /// container. See the header: the host never sees typed text.
    public static func url() -> URL? {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first?
            .appendingPathComponent(filename, isDirectory: false)
    }

    public static func load(blockedWords: Set<String>) -> LearnedWordsStore {
        guard let url = url(), let data = try? Data(contentsOf: url) else {
            var empty = LearnedWordsStore()
            empty.blockedWords = blockedWords
            return empty
        }
        return LearnedWordsStore.decode(data, blockedWords: blockedWords)
    }

    /// Write-through save. Small file (a few KB at capacity), called only on
    /// mutation, never on the keystroke path.
    public static func save(_ store: LearnedWordsStore) {
        guard let url = url(), let data = try? store.encoded() else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutable = url
        try? mutable.setResourceValues(values)
    }

    public static func delete() {
        guard let url = url() else { return }
        try? FileManager.default.removeItem(at: url)
    }
    #endif
}

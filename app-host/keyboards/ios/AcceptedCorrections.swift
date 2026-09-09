//
//  AcceptedCorrections.swift
//  AuraKeyboard
//
//  The durable record that an autocorrection was RIGHT.
//
//  When autocorrect rewrites "teh" → "the" and the user keeps typing, the
//  system needs to know that correction was accepted — so that a later edit
//  (returning the caret, a re-commit, a retro-correction) treats the corrected
//  word as settled instead of re-firing on it as though it were a fresh typo,
//  and so that the same literal is corrected confidently the next time it
//  appears. `LearnedWords` is the mirror image: it remembers the words the
//  user REJECTED a correction for. This store remembers the corrections the
//  user KEPT.
//
//  WHAT IT STORES, EXACTLY: literal→corrected pairs, both single lower-cased
//  words — the literal the user typed and the corrected form autocorrect
//  silently changed it to, which the user then typed past (a committed, kept
//  correction). This extends the learned-vocabulary carve-out in
//  pre-flight/03 §"Learned vocabulary" with a second narrow record, and it
//  follows the SAME load-bearing discipline:
//
//   * PRIVATE TO THE KEYBOARD PROCESS. Same sandbox and App-Group rule as
//     LearnedWords: the host never sees typed text, and the host's wipe
//     button raises a token in shared defaults
//     (`AuraWire.learnedWordsWipeRequestKey`) that the keyboard honours on
//     next activation.
//   * DEVICE-ONLY. Excluded from backup, never synced, never logged, no
//     network path exists in this process.
//   * ADMISSION-GATED. A literal→corrected pair is believed after the SAME
//     correction is kept TWICE (or the user re-triggers it and keeps it). One
//     occurrence is as likely an accidental acceptance as a real preference.
//     Mirrors `LearnedWords.usesRequired`.
//   * BLOCKLIST-SCREENED. The slur blocklist applies to both stored words,
//     exactly as it applies to learned vocabulary.
//   * BOUNDED + REVERSIBLE. Capped (LRU eviction); an explicit revert of the
//     literal removes the pair so a rejection is never fought by a stale
//     acceptance; the host wipe clears everything in one step.
//
//  PURE SWIFT — the store is plain state + Codable, fully unit-tested on
//  Linux. Platform I/O (file protection, backup exclusion, container paths)
//  is confined to the `#if canImport(Darwin)` loader at the bottom, the same
//  split LearnWords uses.
//

import Foundation

/// The accepted-correction store. Value-semantic state with explicit
/// mutations; the owner decides when to persist (`encoded()`).
public struct AcceptedCorrectionsStore: Equatable, Sendable {

    // MARK: Tunables

    /// Times a literal→corrected acceptance must be kept to be believed.
    /// One is as likely an accidental slip-past as a real preference.
    public static let usesRequired = 2

    /// Hard cap; least-recently-used pairs are evicted past it. Typed-text
    /// surface is bounded the same way LearnedWords bounds its 1000 words.
    public static let capacity = 1000

    /// Pending (not-yet-believed) candidates are bounded too — they are typed
    /// text and must not accumulate without limit.
    public static let candidateCapacity = 500

    // MARK: State

    /// literal -> corrected form the user kept. Membership is what makes a
    /// literal be corrected confidently next time and a settled word be left
    /// alone on re-edit.
    public private(set) var corrections: [String: String] = [:]
    /// literal -> times accepted, for not-yet-believed candidates.
    public private(set) var strengths: [String: Int] = [:]
    /// literal -> last-use tick, for LRU eviction of both maps.
    public private(set) var recency: [String: UInt64] = [:]
    /// Monotonic logical clock; advanced by every observation. Persisted so
    /// recency survives restarts without wall-clock timestamps (same
    /// reasoning as `LearnedWords.tick`).
    public private(set) var tick: UInt64 = 0
    /// The last host wipe token honoured; see `honourWipeToken`.
    public private(set) var honouredWipeToken: UInt64 = 0

    /// Words that must never be stored. Loaded from the bundled
    /// lexicon-blocklist.txt; a store without a blocklist records nothing
    /// (fail closed) unless explicitly built for tests.
    public var blockedWords: Set<String> = []

    public init() {}

    // MARK: Eligibility

    /// Whether this literal→corrected pair may even be recorded. The caller
    /// has already established the user kept the correction of an
    /// out-of-vocabulary literal in an ordinary text field.
    public static func isRecordable(_ literal: String, _ corrected: String) -> Bool {
        let l = literal.lowercased()
        let c = corrected.lowercased()
        guard l.count >= 2, l.count <= 24, c.count >= 2, c.count <= 24, l != c else { return false }
        return l.allSatisfy({ $0.isLetter }) && c.allSatisfy({ $0.isLetter })
    }

    // MARK: Queries

    /// Whether the user is durably known to have kept a correction away from
    /// this literal.
    public func isAccepted(forLiteral literal: String) -> Bool {
        corrections[literal.lowercased()] != nil
    }

    /// The corrected form the user kept, for a literal they keep tripping on.
    public func correctedForm(forLiteral literal: String) -> String? {
        corrections[literal.lowercased()]
    }

    /// The believed pairs, for seeding the engine's in-memory acceptance
    /// table on load and after any change.
    public var acceptedPairs: [(literal: String, corrected: String)] {
        corrections.keys.map { (literal: $0, corrected: corrections[$0] ?? "") }
    }

    // MARK: Mutations (all return true when state changed and needs saving)

    /// The user kept a correction: autocorrect rewrote `literal` to
    /// `corrected` and the user committed a further word, with no revert in
    /// between. Counts toward admission; promotes at `usesRequired`.
    @discardableResult
    public mutating func recordAcceptance(_ literal: String, _ corrected: String) -> Bool {
        let l = literal.lowercased()
        let c = corrected.lowercased()
        guard Self.isRecordable(l, c), !blockedWords.contains(l),
              !blockedWords.contains(c) else { return false }
        tick += 1
        if corrections[l] == c {
            recency[l] = tick
            return true
        }
        // A different corrected form than a previously-accepted one for the
        // same literal is a fresh candidate, not a continuation.
        let seen = (strengths[l] ?? 0) + 1
        if seen >= Self.usesRequired {
            strengths.removeValue(forKey: l)
            corrections[l] = c
            recency[l] = tick
        } else {
            strengths[l] = seen
        }
        trim()
        return true
    }

    /// The user explicitly reverted this literal back to their own typing —
    /// the mirror of `recordAcceptance`. Removes the durable acceptance so it
    /// cannot keep pressuring a word the user has now said is right.
    @discardableResult
    public mutating func recordRejection(_ literal: String) -> Bool {
        let l = literal.lowercased()
        // Remove from every map unconditionally — never short-circuit, or a
        // "still here" map is left behind and the next call removes it late.
        let removedCorrection = corrections.removeValue(forKey: l) != nil
        let removedStrength = strengths.removeValue(forKey: l) != nil
        let removedRecency = recency.removeValue(forKey: l) != nil
        return removedCorrection || removedStrength || removedRecency
    }

    /// Clear everything, recording the host token so the request is honoured
    /// exactly once. Token 0 never wipes (it is the "no request yet" value).
    @discardableResult
    public mutating func honourWipeToken(_ token: UInt64) -> Bool {
        guard token > honouredWipeToken else { return false }
        honouredWipeToken = token
        guard !corrections.isEmpty || !strengths.isEmpty || !recency.isEmpty else { return true }
        corrections.removeAll()
        strengths.removeAll()
        recency.removeAll()
        return true
    }

    private mutating func trim() {
        // Not-yet-believed candidate literals are bounded too — drop the
        // least-seen first.
        while strengths.count > Self.candidateCapacity,
              let oldest = strengths.min(by: { $0.value < $1.value }) {
            let literal = oldest.key
            strengths.removeValue(forKey: literal)
            recency.removeValue(forKey: literal)
        }
        // Believed pairs: LRU eviction — the least-recently-kept goes first.
        while corrections.count > Self.capacity,
              let oldest = recency.min(by: { $0.value < $1.value }) {
            let literal = oldest.key
            corrections.removeValue(forKey: literal)
            strengths.removeValue(forKey: literal)
            recency.removeValue(forKey: literal)
        }
    }

    // MARK: Blocklist

    /// Parse the bundled lexicon-blocklist.txt (byte-identical to
    /// scripts/data/lexicon-blocklist.txt). Same contract as
    /// `LearnedWordsStore.parseBlocklist`.
    public static func parseBlocklist(_ text: String) -> Set<String> {
        Set(text.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") })
    }

    // MARK: Persistence (bytes only — no I/O here)

    private struct Snapshot: Codable {
        var version: Int
        var corrections: [String: String]
        var strengths: [String: Int]
        var recency: [String: UInt64]
        var tick: UInt64
        var honouredWipeToken: UInt64
    }
    private static let version = 1

    public func encoded() throws -> Data {
        try JSONEncoder().encode(Snapshot(version: Self.version, corrections: corrections,
                                          strengths: strengths, recency: recency,
                                          tick: tick, honouredWipeToken: honouredWipeToken))
    }

    /// Decode a previously-saved store. Unknown versions fail closed to an
    /// empty store — stale acceptances are recoverable, misread ones are not.
    /// Both stored words are blocklist- and shape-revalidated on load so a
    /// blocked or edited pair cannot survive an update.
    public static func decode(_ data: Data, blockedWords: Set<String>) -> AcceptedCorrectionsStore {
        var store = AcceptedCorrectionsStore()
        store.blockedWords = blockedWords
        guard let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
              snapshot.version == version else { return store }
        // Every stored pair is re-validated on load so a blocked or edited
        // entry cannot survive an update (fail closed to plain data loss,
        // never to a wrong belief).
        // Literal and corrected must both be clean and differ.
        store.corrections = snapshot.corrections.filter {
            !blockedWords.contains($0.key) && !blockedWords.contains($0.value)
            && $0.key.count >= 2 && $0.key.count <= 24
            && $0.key.allSatisfy({ $0.isLetter })
            && $0.value.count >= 2 && $0.value.count <= 24
            && $0.value.allSatisfy({ $0.isLetter })
            && $0.key.lowercased() != $0.value.lowercased()
        }
        store.strengths = snapshot.strengths.filter {
            !blockedWords.contains($0.key) && $0.key.count >= 2
            && $0.key.count <= 24 && $0.key.allSatisfy({ $0.isLetter })
        }
        store.recency = snapshot.recency.filter {
            (store.corrections[$0.key] != nil || store.strengths[$0.key] != nil)
            && !blockedWords.contains($0.key) && $0.key.count >= 2
            && $0.key.count <= 24 && $0.key.allSatisfy({ $0.isLetter })
        }
        store.tick = snapshot.tick
        store.honouredWipeToken = snapshot.honouredWipeToken
        return store
    }
}

// MARK: - Platform I/O

/// Owns the file. Apple-only, same split as `LearnedWordsFile`: on Linux the
/// pure store above is what gets tested, and this type compiles to nothing.
public enum AcceptedCorrectionsFile {

    public static let filename = "aura-accepted-corrections.json"

    #if canImport(Darwin)
    /// The extension's OWN Library directory — deliberately NOT the App Group
    /// container. See the header: the host never sees typed text.
    public static func url() -> URL? {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first?
            .appendingPathComponent(filename, isDirectory: false)
    }

    public static func load(blockedWords: Set<String>) -> AcceptedCorrectionsStore {
        guard let url = url(), let data = try? Data(contentsOf: url) else {
            var empty = AcceptedCorrectionsStore()
            empty.blockedWords = blockedWords
            return empty
        }
        return AcceptedCorrectionsStore.decode(data, blockedWords: blockedWords)
    }

    /// Write-through save. Small file, called only on mutation, never on the
    /// keystroke path.
    public static func save(_ store: AcceptedCorrectionsStore) {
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

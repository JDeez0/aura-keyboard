//
//  NextWordPredictor.swift
//  AuraKeyboard
//
//  Next-word prediction from the bundled bigram tables — the PREDICTION half of
//  the suggestion bar (docs/research/suggestion-bar-and-next-word-prediction.md
//  §2). At a word boundary the bar shows the most likely continuations of the
//  word just committed: `P(w | prev)` from the bigram table, backing off to the
//  global unigram head when the previous word has no (or too few) recorded
//  continuations.
//
//  The `BigramLanguageModel` stores its table keyed `prev␟w`, which answers
//  "how likely is THIS word here" in O(1) but cannot enumerate continuations
//  without a full scan. This type is that enumeration index, built once at load
//  from the same parsed tables and trimmed to the top few continuations per
//  previous word — the bar has 3 slots, so nothing deeper is ever shown.
//
//  PURE SWIFT — no UIKit. Testable on Linux.
//

import Foundation

public struct NextWordPredictor: Sendable {

    /// How many continuations to keep per previous word. The bar shows at most
    /// 3; a little slack lets de-duplication and future personalization re-rank.
    public static let continuationsKept = 8

    /// prev → continuations sorted most-likely first, trimmed to
    /// `continuationsKept`.
    private let continuations: [String: [String]]
    /// The unigram head — the backoff shown when `prev` has no continuations
    /// (or at the start of a field). Sorted most-likely first.
    private let unigramHead: [String]

    /// Build from the same log-probability tables `LanguageModelLoader` parses.
    /// - Parameters:
    ///   - unigramLogProbabilities: `word → log P(w)`.
    ///   - bigramLogProbabilities: `"prev␟w" → log P(w|prev)` keyed with
    ///     `BigramLanguageModel.key`.
    public init(unigramLogProbabilities: [String: Double],
                bigramLogProbabilities: [String: Double],
                unigramHeadSize: Int = 24) {
        var grouped: [String: [(word: String, logP: Double)]] = [:]
        grouped.reserveCapacity(16_000)
        let separator = BigramLanguageModel.separator
        for (key, logP) in bigramLogProbabilities {
            guard let cut = key.firstIndex(of: separator) else { continue }
            let prev = String(key[key.startIndex..<cut])
            let word = String(key[key.index(after: cut)...])
            grouped[prev, default: []].append((word, logP))
        }
        var trimmed: [String: [String]] = [:]
        trimmed.reserveCapacity(grouped.count)
        for (prev, list) in grouped {
            trimmed[prev] = list
                .sorted { $0.logP > $1.logP }
                .prefix(Self.continuationsKept)
                .map(\.word)
        }
        continuations = trimmed

        // Single letters other than "i"/"a" in the head read as noise ("t", "s"
        // from contraction splits); a bar slot is too prominent for them.
        unigramHead = unigramLogProbabilities
            .filter { $0.key.count > 1 || $0.key == "i" || $0.key == "a" }
            .sorted { $0.value > $1.value }
            .prefix(unigramHeadSize)
            .map(\.key)
    }

    /// The most likely next words after `previous` (nil = start of field / no
    /// usable left context), most-likely first, de-duplicated.
    public func predictions(after previous: String?, limit: Int) -> [String] {
        guard limit > 0 else { return [] }
        var result: [String] = []
        var seen: Set<String> = []
        if let prev = previous?.lowercased(), let list = continuations[prev] {
            for word in list where !seen.contains(word) {
                seen.insert(word)
                result.append(word)
                if result.count == limit { return result }
            }
        }
        // Back off to the unigram head to fill remaining slots — an empty bar
        // at a boundary reads as broken, and the head ("the", "i", "to") is
        // exactly what the big keyboards show cold.
        for word in unigramHead where !seen.contains(word) {
            seen.insert(word)
            result.append(word)
            if result.count == limit { break }
        }
        return result
    }
}

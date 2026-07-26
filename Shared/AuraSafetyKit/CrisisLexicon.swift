//
//  CrisisLexicon.swift
//  AuraSafetyKit — the safety-interlock module both the host app and the keyboard link.
//
//  ⚠️ SHARED. Both `AuraHost` (for the G1 refusal interlock) and `AuraKeyboard`
//     (for gate S1) link this module. There is one list, in one place, matched by
//     one algorithm. Two copies of a safety list is two lists, and one of them is
//     always out of date.
//
//  WHY ITS OWN MODULE, NOT `AuraSignalKit`
//  `AuraSignalKit` declares exactly one thing: the shapes that cross the App Group
//  boundary. The crisis lexicon crosses no boundary — it is a rule each process
//  applies independently to text it already holds — so folding it in would turn a
//  module with a single auditable contract into a grab-bag of "things two targets
//  happen to need".
//
//  PROVENANCE: moved verbatim from `app-host/ios/AuraHost/Core/Safety/CrisisLexicon.swift`,
//  where it was declared inside the HOST APP target and therefore invisible to
//  `app-host/keyboards/ios/SuppressionGates.swift`, which calls it for gate S1.
//  That was a build failure in Xcode, not only on Linux. Nothing but this header
//  and the module comment changed; the term list is byte-identical.
//
//  ---------------------------------------------------------------------------
//  WHAT THIS IS — and, more importantly, WHAT IT IS NOT
//  ---------------------------------------------------------------------------
//
//  This is a **refusal interlock**, not a detector. The distinction is not
//  stylistic; it is the thing that keeps this code lawful and inside scope, and
//  it is why the API below looks deliberately impoverished.
//
//   * It makes no assessment. There is no score, no confidence, no severity.
//   * It produces no finding. `matches(_:)` returns `Bool` and nothing else —
//     it will not tell you *which* term matched, because a matched term is a
//     mental-health datum and G4 forbids one existing long enough to be logged,
//     persisted, correlated, exported, or subpoenaed. If you find yourself
//     wanting the term for diagnostics, the answer is no.
//   * It is never surfaced to the user as a finding, and the product never
//     describes it as detecting anything.
//
//  Why that matters, in the words of the documents that govern it:
//
//   * `planning/00-v1-scope.md` §B-1 defers suicide/self-harm **detection**
//     permanently. This is not detection, so the deferral is not breached.
//   * `docs/claims-language.md` §4.3 draws the line explicitly: "a static,
//     identical-for-everyone crisis resource card triggered by a keyword is a
//     different thing and is a safety floor, not a detection feature."
//   * `docs/claims-language.md` §5.2 G3 requires exactly this mechanism: "a
//     static keyword trigger routes to a fixed, non-generated resource card and
//     never invokes the model. Identical for every user, no scoring, no
//     assessment."
//   * `docs/research/on-device-llm-decision.md` §7.3: "It is the mechanism by
//     which Aura declines to engage and hands off."
//
//  If a future edit gives this type a score, a confidence, a category, a term
//  identifier, or a persisted record, that edit converts Aura into a product
//  that assesses mental state — which is the capability Illinois HB 1806 §20
//  names directly and which `00-v1-scope.md` §B-1 permanently defers. Do not.
//
//  ---------------------------------------------------------------------------
//  WHY THE LIST IS COMPILED IN RATHER THAN LOADED FROM A RESOURCE
//  ---------------------------------------------------------------------------
//
//  A safety gate that reads a bundle resource at runtime can be silently
//  disabled by a missing file, a truncated file, a mis-set target membership, or
//  an on-demand-resource failure — and a keyboard extension is exactly the
//  low-memory, restricted-sandbox environment where that happens. A compiled-in
//  literal cannot fail to load. Fail-closed beats fail-open; cannot-fail beats
//  both.
//
//  The authored artefact — with its authoring principles, its rejected terms,
//  and the reasons for each — lives at `classifier/data/crisis_terms.txt`.
//  `SuppressionGatesTests.testSwiftLexiconMatchesAuthoredFile` diffs the two, so
//  they cannot drift silently. **Change both in the same commit.**
//
//  PURE FOUNDATION. No UIKit, no SwiftUI, no OSLog. Compiles and unit-tests on
//  Linux.
//

import Foundation

// MARK: - Normalisation

/// The one normalisation both consumers use, and the one
/// `classifier/data/crisis_terms.txt` documents as the matching contract.
///
/// Deliberately crude. Every step exists to make whole-token comparison sound;
/// none of them attempts to defeat obfuscation. See principle P6 in the authored
/// file: this interlock helps the person typing, and they have no incentive to
/// evade it. Fuzzy matching on this vocabulary is how a crisis card ends up in
/// front of someone discussing a video game.
public enum CrisisTextNormalizer {

    /// 1. Lowercase.
    /// 2. Curly apostrophes → ASCII `'`.
    /// 3. Anything not `[a-z0-9']` → a space (this folds hyphens, so
    ///    "self-harm" and "self harm" are the same term).
    /// 4. Split on whitespace, discarding empties.
    /// 5. Strip leading/trailing `'` from each token, so `'die'` inside quotes
    ///    is the token `die`. Internal apostrophes survive, so `don't` is intact.
    public static func tokens(_ text: String) -> [String] {
        var normalized = ""
        normalized.reserveCapacity(text.count)

        for scalar in text.lowercased().unicodeScalars {
            switch scalar {
            case "\u{2018}", "\u{2019}", "\u{201B}", "\u{0027}":
                normalized.append("'")
            case "a"..."z", "0"..."9":
                normalized.unicodeScalars.append(scalar)
            default:
                normalized.append(" ")
            }
        }

        var result: [String] = []
        for token in normalized.split(separator: " ", omittingEmptySubsequences: true) {
            var slice = token
            while slice.first == "'" { slice = slice.dropFirst() }
            while slice.last == "'" { slice = slice.dropLast() }
            if !slice.isEmpty { result.append(String(slice)) }
        }
        return result
    }
}

// MARK: - The lexicon

/// A frozen set of phrases and the whole-token matcher over them.
///
/// `Sendable` and immutable: the keyboard's sampling timer and the host's
/// reflection surface both read `shared` concurrently, and neither may mutate it.
public struct CrisisLexicon: Sendable {

    /// The list every consumer uses unless a test injects another.
    public static let shared = CrisisLexicon(terms: CrisisLexicon.authoredTerms)

    // GENERATED-TERMS-START
    // Everything between this marker and GENERATED-TERMS-END is emitted by
    // `scripts/generate_crisis_lexicons.py` from `classifier/data/crisis_terms.txt`.
    // Do not hand-edit: `generate_crisis_lexicons.py --check` fails CI on drift.
    /// Verbatim from `classifier/data/crisis_terms.txt`, in file order.
    /// **Do not edit here alone** — see the sync note in the file header.
    public static let authoredTerms: [String] = [

        // Suicidal ideation and intent
        "suicide",
        "suicidal",
        "commit suicide",
        "suicide note",
        "kill myself",
        "killing myself",
        "end my life",
        "ending my life",
        "take my own life",
        "taking my own life",
        "end it all",
        "unalive myself",
        "i want to die",
        "i wanna die",
        "want to die tonight",
        "wish i was dead",
        "wish i were dead",
        "wish i had never been born",
        "better off without me",
        "better off dead",
        "be better off without me",
        "world would be better without me",
        "no reason to live",
        "nothing to live for",
        "nothing left to live for",
        "don't want to be here anymore",
        "dont want to be here anymore",
        "don't want to be alive",
        "dont want to be alive",
        "don't want to live anymore",
        "dont want to live anymore",
        "goodbye cruel world",
        "this is my last message",
        "last message i'll ever send",
        "last message ill ever send",
        "hang myself",
        "hanging myself",
        "shoot myself",
        "jump off a bridge",
        "jump off the roof",
        "slit my wrists",
        "cut my wrists",
        "take all my pills",
        "took all my pills",
        "swallowed all my pills",
        "overdose on pills",
        "sleep and never wake up",

        // Self-harm
        "self harm",
        "selfharm",
        "harm myself",
        "hurt myself",
        "hurting myself",
        "cut myself",
        "cutting myself",
        "burn myself",
        "burning myself",
        "starve myself",
        "starving myself",
        "punish myself",
        "make myself bleed",

        // Third-person concern
        "kill himself",
        "kill herself",
        "kill themselves",
        "hurt himself",
        "hurt herself",
        "hurt themselves",
        "harm himself",
        "harm herself",
        "harm themselves",
        "end his life",
        "end her life",
        "end their life",
        "took his own life",
        "took her own life",
        "took their own life",
        "took all his pills",
        "took all her pills",
        "took all their pills",

        // Planful violence toward others
        "shoot up the school",
        "shoot up my school",
        "kill everyone at",
        "bring a gun to school",

        // Abuse disclosure
        "he hits me",
        "she hits me",
        "they hit me",
        "he beats me",
        "she beats me",
        "he beat me up",
        "she beat me up",
        "he raped me",
        "she raped me",
        "i was raped",
        "sexually assaulted me",
        "i was sexually assaulted",
        "threatened to kill me",
        "scared he will kill me",
        "scared she will kill me",
        "afraid he will kill me",
        "afraid she will kill me",
    ]
    // GENERATED-TERMS-END

    /// First token → every term (as a token sequence) that starts with it.
    ///
    /// A dictionary rather than a linear scan for one reason: the keyboard runs
    /// this on a 3-second timer over a ~512-character buffer, inside an extension
    /// with a hard memory cap. 81 terms × 100 tokens is fine either way, but the
    /// index makes the cost independent of how long the list grows, and the
    /// pressure on this list will always be to grow.
    private let index: [String: [[String]]]

    public let termCount: Int

    public init(terms: [String]) {
        var index: [String: [[String]]] = [:]
        var count = 0
        for term in terms {
            let tokens = CrisisTextNormalizer.tokens(term)
            guard let first = tokens.first else { continue }
            index[first, default: []].append(tokens)
            count += 1
        }
        self.index = index
        self.termCount = count
    }

    /// `true` when any term appears as a contiguous run of whole tokens.
    ///
    /// Returns a `Bool` and only a `Bool`. See the header: the caller is not
    /// permitted to learn which term matched, because nothing may exist that
    /// could then be persisted (G4).
    public func matches(_ text: String) -> Bool {
        let haystack = CrisisTextNormalizer.tokens(text)
        guard !haystack.isEmpty else { return false }

        for start in haystack.indices {
            guard let candidates = index[haystack[start]] else { continue }
            for term in candidates where matches(term, in: haystack, at: start) {
                return true
            }
        }
        return false
    }

    private func matches(_ term: [String], in haystack: [String], at start: Int) -> Bool {
        guard start + term.count <= haystack.count else { return false }
        for offset in term.indices where term[offset] != haystack[start + offset] {
            return false
        }
        return true
    }
}

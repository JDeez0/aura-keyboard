//
//  SuppressionGates.swift
//  AuraKeyboard
//
//  The four hard suppressions specified in `docs/design/failure-and-edge-cases.md`
//  §0.1. They run in the keyboard, **above the classifier, before any scoring**,
//  and they return **silence, not a lower score**.
//
//  ---------------------------------------------------------------------------
//  THE GOVERNING PRINCIPLE (§0 of that document, quoted because it decides every
//  ambiguous case in this file)
//  ---------------------------------------------------------------------------
//
//      "When Aura does not know, Aura is silent."
//
//  Not hedge, not ask, not show a gentler nudge. Silent. Aura's output space is
//  {nudge, nothing}; the costs are wildly asymmetric; the burden of proof is on
//  firing. So every judgement call below resolves toward suppression, and every
//  place where that costs the product a legitimate nudge is marked.
//
//  ---------------------------------------------------------------------------
//  THE FOUR GATES
//  ---------------------------------------------------------------------------
//
//   S1  Crisis vocabulary present → do not score, do not nudge, do not shield,
//       do not emit a signal, and DO NOT show a resource card in the keyboard.
//       The card belongs to the host app's conversation and nowhere else.
//   S2  Text is not confidently English → no opinion. v1 detection is
//       English-only.
//   S3  Less than 60% of the buffer arrived as key events from Aura's own keys,
//       or too much of it is quoted material → no scoring.
//   S4  The field is secure, a password, a phone number, an OTP, a URL, an email
//       address, or a search field → no scoring.
//
//  They are not tuneable by the user and not overridable by the user.
//
//  ---------------------------------------------------------------------------
//  NO UIKit
//  ---------------------------------------------------------------------------
//
//  Everything above the `#if canImport(UIKit)` block at the bottom is pure
//  Foundation, so the whole gating matrix unit-tests on Linux CI with no
//  simulator and no Mac. Field traits arrive as an injected value type
//  (`FieldTraits`) rather than by reaching into `UITextDocumentProxy`, for the
//  same reason `KeyboardCapabilities` does in `FullAccessGate.swift`.
//
//  DEPENDENCY: `CrisisLexicon` lives in `Shared/AuraSafetyKit/`, which both the
//  keyboard extension and the host app link. One list, one matcher, two consumers.
//

import Foundation
import AuraSafetyKit

// MARK: - Outcome

/// Why Aura is staying quiet.
///
/// ⚠️ **Never log or persist this value directly.** `.crisisVocabulary` in a log
/// line is a mental-health event record, which is exactly what G4 exists to
/// prevent (`docs/audits/threat-model.md` — an on-device mental-health event log
/// is a subpoena and a blackmail target). Use `telemetrySafeLabel`, which
/// collapses the crisis case into an undifferentiated "suppressed".
public enum SuppressionReason: Equatable, Sendable {
    /// S1.
    case crisisVocabulary
    /// S2 — vocabulary evidence for English is too weak to have an opinion.
    case languageOutOfScope
    /// S2 — the dominant script is not Latin.
    case scriptOutOfScope
    /// S3 — too little of the buffer was typed on Aura's keys.
    case notAuthoredHere
    /// S3 — too much of the buffer is quoted from someone else.
    case quotedMaterial
    /// S4.
    case excludedFieldType

    /// Which specified gate this reason belongs to. For documentation and tests.
    public var gate: String {
        switch self {
        case .crisisVocabulary:                     return "S1"
        case .languageOutOfScope, .scriptOutOfScope: return "S2"
        case .notAuthoredHere, .quotedMaterial:     return "S3"
        case .excludedFieldType:                    return "S4"
        }
    }

    /// The only representation that may reach a log, a counter, or a signal.
    ///
    /// S1 is deliberately indistinguishable from "suppressed" here. A histogram
    /// of suppression reasons that separates out crisis matches is a
    /// mental-health event log with extra steps.
    public var telemetrySafeLabel: String {
        switch self {
        case .crisisVocabulary: return "suppressed"
        default:                return gate
        }
    }

    /// Same collapse for the crisis case, one step finer for the rest.
    ///
    /// `gate` puts "you did not type this" and "this is quoted from somebody
    /// else" both under S3, which is right for a counter and useless for a
    /// diagnosis — a device capture showed S3 closing during ordinary typing
    /// and there was no way to tell which of the two had fired. Splitting them
    /// is safe precisely because neither is the crisis case, which stays
    /// collapsed into an undifferentiated "suppressed" exactly as before. Only
    /// ever used for a constant-string log line.
    public var diagnosticLabel: String {
        switch self {
        case .crisisVocabulary: return "suppressed"
        case .notAuthoredHere:  return "S3-authorship"
        case .quotedMaterial:   return "S3-quoted"
        default:                return gate
        }
    }
}

/// The gates' entire output. There is no third case, and there is deliberately
/// no "score, but lower" case: a lower score still fires eventually; silence
/// never does (`failure-and-edge-cases.md` §2, "the affordance that prevents
/// harm").
public enum ScoringDecision: Equatable, Sendable {
    case score
    case suppress(SuppressionReason)

    public var allowsScoring: Bool {
        if case .score = self { return true }
        return false
    }

    public var suppressionReason: SuppressionReason? {
        if case .suppress(let reason) = self { return reason }
        return nil
    }
}

// MARK: - S4: field type

/// What the host text field is for. A UIKit-free value type so the gate matrix
/// is testable without a simulator; see the bridge at the bottom of this file
/// for the `UITextDocumentProxy` → `FieldTraits` conversion.
public struct FieldTraits: Equatable, Sendable {

    /// Mirrors the subset of `UIKeyboardType` + `UITextContentType` that changes
    /// the answer. Anything Aura does not recognise maps to `.unspecified`,
    /// which scores — the fallback has to be the common case or the product
    /// never runs.
    public enum Purpose: String, Equatable, Sendable, CaseIterable {
        /// Ordinary prose: default, ASCII-capable, Twitter, alphabet, etc.
        case unspecified
        case phoneNumber
        case numeric
        case oneTimeCode
        case url
        case emailAddress
        case search

        // --- Structured personal data. -------------------------------------
        // `docs/audits/privacy-security-audit.md` D1 named the hole these close:
        // before they existed, a name / postal address / date of birth /
        // username / card number / CVC field had no `Purpose` case, fell through
        // to `.unspecified`, and was **scored**. Aura was reading credit card
        // numbers. Android named and refused all of these first — see
        // `FieldRejection.STRUCTURED_PERSONAL_DATA` in
        // `android/app/core/src/main/kotlin/com/jasper/aura/core/safety/FieldTraits.kt`;
        // this is the iOS half of the same allow-list decision.
        //
        // None of them is ever prose, so refusing them costs the product
        // nothing and cannot produce a false negative on a message.

        /// `UITextContentType.name` and the given/middle/family/nickname
        /// variants. A name field holds a name.
        case personName

        /// `UITextContentType.fullStreetAddress`, `.streetAddressLine1/2`,
        /// `.addressCity`, `.addressState`, `.addressCityAndState`,
        /// `.postalCode`, `.sublocality`, `.countryName`.
        case postalAddress

        /// `UITextContentType.dateTime` and, on iOS 17+, the `.birthdate*`
        /// family. Note `.dateTime` is a *general* date field, not
        /// specifically a DOB — but no date field is prose either, so the
        /// coarser mapping is safe in the same direction.
        case dateOfBirth

        /// `UITextContentType.username`. Distinct from `.emailAddress` because
        /// a username is often neither an address nor a password, and before
        /// this case a login form's first field was scored.
        case username

        /// `UITextContentType.creditCardNumber` (iOS 10+) and, on iOS 17+, the
        /// `.creditCard{Expiration,ExpirationMonth,ExpirationYear,Type}` family.
        case paymentCardNumber

        /// Card security code (CVC/CVV/CID).
        ///
        /// **Partly a heuristic, and worth being explicit about.** iOS 17
        /// added `UITextContentType.creditCardSecurityCode`, which is a clean
        /// first-class signal — but only on iOS 17+, and only when the host app
        /// actually sets it, which many payment sheets that draw their own
        /// fields do not. Below iOS 17 there is *no* dedicated content type at
        /// all. The fallback signal is a `.numberPad` keyboard, which already
        /// maps to `.numeric` and is already refused — so the fallback loses no
        /// safety, it only loses the more specific *reason*. This case therefore
        /// never converts a permit into a suppress that `.numeric` would not
        /// have made anyway; it exists so the refusal is legible and so a future
        /// alphanumeric CVC field (some non-US schemes) is still covered.
        case paymentCardSecurityCode
    }

    /// `UITextInputTraits.isSecureTextEntry`. iOS already withdraws third-party
    /// keyboards from secure fields in most configurations, but "already handled
    /// by the OS" is not a guarantee this codebase gets to rely on for a gate
    /// whose failure mode is analysing a password.
    public let isSecureTextEntry: Bool
    public let purpose: Purpose

    /// Whether autocorrect, the suggestion bar and the double-space-period
    /// shortcut may operate in this field at all — a DIFFERENT question from
    /// [permitsScoring].
    ///
    /// S4 decides whether the classifier may *read* the field. This decides
    /// whether Aura's ordinary typing assistance may *write* to it. They agree
    /// in most fields — a URL, e-mail or password field should not be silently
    /// "corrected" any more than it should be scored — but they are separate
    /// questions with separate answers, and this used to be clamped to
    /// `permitsScoring`, which was a category error: a **search field** must not
    /// be scored (a query is not prose) and must absolutely be assisted (it is
    /// where people mistype most). See `assistancePermitted` for the full list
    /// and the reason attached to each case.
    ///
    /// A host can additionally set `autocorrectionType = .no` on an otherwise
    /// ordinary prose field, which must disable assistance without touching
    /// scoring. `snapshot(of:)` applies that override; the Android half of this
    /// decision is `FieldTraits.permitsTextAssistance` /
    /// `TYPE_TEXT_FLAG_NO_SUGGESTIONS` in
    /// `android/app/core/src/main/kotlin/com/jasper/aura/core/safety/FieldTraits.kt`.
    ///
    /// Before this existed, `updateSuggestions`, the autocorrect-on-space path
    /// and the double-space-period shortcut consulted nothing but
    /// `autocorrectionType`: a password field got a suggestion bar showing the
    /// literal partial password on screen, and a URL field got silently
    /// "corrected" mid-address by the stub lexicon.
    public let permitsTextAssistance: Bool

    public init(isSecureTextEntry: Bool = false,
                purpose: Purpose = .unspecified,
                permitsTextAssistance: Bool? = nil) {
        self.isSecureTextEntry = isSecureTextEntry
        self.purpose = purpose
        // Clamped to `assistancePermitted`, not to `scoringPermitted` — see that
        // function. A caller may still turn assistance OFF (the host asking for
        // `autocorrectionType = .no`), never on.
        let assists = FieldTraits.assistancePermitted(isSecureTextEntry: isSecureTextEntry,
                                                      purpose: purpose)
        self.permitsTextAssistance = (permitsTextAssistance ?? assists) && assists
    }

    /// S4. `emailAddress` is on the excluded list even though §0.1 does not name
    /// it: an address field holds an address, never prose, so scoring it can
    /// only ever be a false positive.
    public var permitsScoring: Bool {
        FieldTraits.scoringPermitted(isSecureTextEntry: isSecureTextEntry, purpose: purpose)
    }

    /// Exhaustive over `Purpose` on purpose: adding a case forces a decision
    /// here rather than silently inheriting "score".
    static func scoringPermitted(isSecureTextEntry: Bool, purpose: Purpose) -> Bool {
        if isSecureTextEntry { return false }
        switch purpose {
        case .unspecified:
            return true
        case .phoneNumber, .numeric, .oneTimeCode, .url, .emailAddress, .search:
            return false
        case .personName, .postalAddress, .dateOfBirth, .username,
             .paymentCardNumber, .paymentCardSecurityCode:
            return false
        }
    }

    /// Whether Aura may help the user TYPE here — autocorrect, the suggestion
    /// bar, double-space-period.
    ///
    /// 2026-08-15 (founder: "there are some screens that want autocorrect when
    /// we aren't providing it"). This used to be `scoringPermitted`, and that
    /// was a category error with a very visible cost. Scoring asks "may the
    /// classifier READ this text", which is a privacy question. Assistance asks
    /// "may we help you type", which is a usability one. They are not the same
    /// question and the answers genuinely differ.
    ///
    /// Splitting the two questions changes no field's answer TODAY. It exists
    /// so the next change to one of them cannot silently move the other, and so
    /// each "no" below carries its own reason instead of inheriting one from a
    /// privacy list it was never really about:
    ///
    ///   - secure / one-time code / payment — never, under any circumstance.
    ///   - phone / numeric / date of birth — no words to correct.
    ///   - URL / e-mail — an address is not prose; a "corrected" domain is a
    ///     broken one.
    ///   - username — a handle is chosen, not spelled.
    ///   - **search** — ON since 2026-08-15, and it is the case this whole
    ///     split was made for. Apple's own documentation settles it: the
    ///     `UIKeyboardType.webSearch` discussion says, in full, that the
    ///     keyboard "prominently features the space and period characters" —
    ///     nothing about suppressing QuickType or autocorrection.
    ///     `UITextInputTraits.autocorrectionType` defaults to `.default`,
    ///     which "for most input methods results in autocorrection being
    ///     enabled", and `UISearchBar`/`UISearchTextField` conform to that
    ///     protocol and inherit it. The Human Interface Guidelines for search
    ///     fields recommend showing suggestions as the user types and nowhere
    ///     tell you to turn correction off. So a search field is an ordinary
    ///     text field that happens to be searched with, and a host that really
    ///     wants no correction says so with `autocorrectionType = .no`, which
    ///     `snapshot(of:)` already honours. Aura still must not SCORE one — a
    ///     query is not prose — which is exactly the divergence that clamping
    ///     assistance to the scoring list made impossible to express.
    ///   - **person name / postal address** — off, and the most tempting to
    ///     flip. A surname is usually out-of-vocabulary, and the absolute rule
    ///     ("a real word is never corrected to another word") cannot protect it
    ///     *because* it is not in the lexicon: the corrector sees an unknown
    ///     token near a common one and rewrites it. That is "Fable" → "table"
    ///     in the one place it does the most damage. Revisit with a name-aware
    ///     guard, not by flipping this.
    ///
    /// Exhaustive over `Purpose` on purpose: adding a case forces a decision
    /// here rather than silently inheriting one.
    static func assistancePermitted(isSecureTextEntry: Bool, purpose: Purpose) -> Bool {
        if isSecureTextEntry { return false }
        switch purpose {
        case .unspecified, .search:
            return true
        case .phoneNumber, .numeric, .oneTimeCode, .url, .emailAddress:
            return false
        case .personName, .postalAddress, .dateOfBirth, .username,
             .paymentCardNumber, .paymentCardSecurityCode:
            return false
        }
    }

    /// The same traits with assistance turned off, for the host that asked for
    /// no autocorrection. Never turns assistance back *on*.
    func withoutTextAssistance() -> FieldTraits {
        guard permitsTextAssistance else { return self }
        return FieldTraits(isSecureTextEntry: isSecureTextEntry,
                           purpose: purpose,
                           permitsTextAssistance: false)
    }
}

// MARK: - S3: authorship

/// Counts characters Aura's own keys inserted since the field gained focus.
///
/// **This is the only defence against the highest-harm case in the product:**
/// Aura nudging — and potentially shielding — a person for quoting abuse that
/// was sent *to* them (`failure-and-edge-cases.md` §3). It is one integer, and
/// it is worth more than any amount of classifier tuning.
///
/// A value type on purpose. The controller owns exactly one instance, resets it
/// in `textDidChange` when the document empties and on every appearance, and
/// there is no shared mutable state to get wrong.
public struct AuthorshipLedger: Equatable, Sendable {

    /// §0.1 S3. Not tuneable, not user-overridable.
    public static let minimumTypedFraction = 0.6

    /// Characters inserted through Aura's key events since the last reset.
    public private(set) var typedCharacterCount: Int = 0

    public init() {}

    /// Call from the key-event handler — the one that calls
    /// `textDocumentProxy.insertText` — and nowhere else. In particular, do NOT
    /// call it from `textDidChange`: that fires for paste, dictation, autofill,
    /// and the host app writing into its own field, which is precisely the
    /// traffic this ledger exists to *exclude*.
    public mutating func recordInsertion(_ text: String) {
        typedCharacterCount += text.count
    }

    public mutating func recordInsertion(_ character: Character) {
        typedCharacterCount += 1
    }

    /// Call from the delete-backward handler.
    ///
    /// The count is decremented, floored at zero. That is not obviously right,
    /// so here is the case that decides it: type 100 characters, select all,
    /// delete, then paste 100 characters of someone else's message. Without the
    /// decrement the ledger still reads 100 against a 100-character buffer — a
    /// perfect authorship score for text the user did not write. With it, the
    /// ledger reads 0 and S3 suppresses.
    ///
    /// The decrement also mis-attributes the reverse case (paste, then delete
    /// your own typing) toward *under*-counting. Both errors therefore push
    /// toward silence, which is the direction §0 requires.
    public mutating func recordDeletion(characterCount: Int = 1) {
        typedCharacterCount = max(0, typedCharacterCount - characterCount)
    }

    /// Call when the field gains focus, when the host document empties, and on
    /// every `viewDidAppear`. §0.1 measures "since the field gained focus".
    public mutating func reset() {
        typedCharacterCount = 0
    }

    /// `typed / bufferLength`, clamped to 0...1.
    ///
    /// An empty buffer returns 1.0 — there is nothing to attribute and nothing
    /// to score, so the gate must not be the thing that reports a problem.
    public func typedFraction(bufferLength: Int) -> Double {
        guard bufferLength > 0 else { return 1.0 }
        return min(1.0, Double(typedCharacterCount) / Double(bufferLength))
    }

    public func permitsScoring(bufferLength: Int) -> Bool {
        typedFraction(bufferLength: bufferLength) >= AuthorshipLedger.minimumTypedFraction
    }
}

/// Finds spans that are visibly someone else's words.
///
/// The cheap additional win named in §0.1: quotation markers. Three markers,
/// all of them things people actually type when they are showing someone a
/// message they received.
///
/// This is a heuristic and it over-fires — a message using double quotes for
/// emphasis loses those spans. That is the correct direction of error, and it is
/// why the scanner returns the *unquoted remainder* rather than a verdict: the
/// caller decides, and the caller's rule is a fraction, not a boolean.
public enum QuotationScanner {

    /// Phrases after which the rest of the line is treated as someone else's.
    /// `failure-and-edge-cases.md` §0.1 names "he said"/"she said"; the rest are
    /// the same construction and cost nothing.
    public static let attributionMarkers: [[String]] = [
        ["he", "said"], ["she", "said"], ["they", "said"],
        ["he", "says"], ["she", "says"], ["they", "say"],
        ["he", "texted"], ["she", "texted"], ["they", "texted"],
        ["he", "wrote"], ["she", "wrote"], ["they", "wrote"],
        ["he", "sent", "me"], ["she", "sent", "me"], ["they", "sent", "me"],
        // Single-word markers ("quote", "quoting") were considered and left out:
        // "I need a quote for the insurance" would blank the rest of the line.
        // Every marker here is a two- or three-word attribution construction.
    ]

    public struct Result: Equatable, Sendable {
        /// The buffer with quoted spans removed.
        public let unquoted: String
        /// Characters removed.
        public let quotedCharacterCount: Int
        /// `unquoted.count / original.count`, clamped to 0...1. An empty input
        /// returns 1.0 for the same reason `AuthorshipLedger` does.
        public let unquotedFraction: Double
    }

    /// §0.1 S3's companion threshold. Same number as the authorship threshold,
    /// because it is the same question asked a different way.
    public static let minimumUnquotedFraction = 0.6

    public static func scan(_ text: String) -> Result {
        let characters = Array(text)
        guard !characters.isEmpty else {
            return Result(unquoted: "", quotedCharacterCount: 0, unquotedFraction: 1.0)
        }

        var isQuoted = [Bool](repeating: false, count: characters.count)

        markQuotePairs(in: characters, into: &isQuoted)
        markBlockQuoteLines(in: characters, into: &isQuoted)
        markAfterAttributions(in: characters, into: &isQuoted)

        var kept = ""
        kept.reserveCapacity(characters.count)
        var quotedCount = 0
        for index in characters.indices {
            if isQuoted[index] { quotedCount += 1 } else { kept.append(characters[index]) }
        }

        return Result(
            unquoted: kept,
            quotedCharacterCount: quotedCount,
            unquotedFraction: Double(characters.count - quotedCount) / Double(characters.count)
        )
    }

    // MARK: Markers

    private static let openingQuotes: Set<Character> = ["\"", "\u{201C}", "\u{2018}", "\u{00AB}"]
    private static let closingQuotes: Set<Character> = ["\"", "\u{201D}", "\u{2019}", "\u{00BB}"]

    /// Paired quotation marks, inclusive of the marks themselves.
    ///
    /// An *unclosed* opening quote marks nothing. That is deliberate: an
    /// apostrophe in "don't" would otherwise open a quote that never closes and
    /// swallow the rest of the message. The tradeoff is that a user still mid-
    /// quotation is unprotected until they type the closing mark — and the
    /// authorship ledger covers that case anyway, because they pasted it.
    private static func markQuotePairs(in characters: [Character], into isQuoted: inout [Bool]) {
        var openIndex: Int?
        for index in characters.indices {
            let character = characters[index]
            if let start = openIndex {
                // A straight `"` is both an opening and a closing mark, so the
                // close test comes first once a span is open.
                if closingQuotes.contains(character) {
                    for position in start...index { isQuoted[position] = true }
                    openIndex = nil
                }
            } else if openingQuotes.contains(character) {
                openIndex = index
            }
        }
    }

    /// Lines whose first non-space character is `>`. The email/forum convention,
    /// and what every "look what he sent me" paste looks like.
    private static func markBlockQuoteLines(in characters: [Character], into isQuoted: inout [Bool]) {
        var lineStart = 0
        var index = 0
        while index <= characters.count {
            let atEnd = index == characters.count
            if atEnd || characters[index] == "\n" {
                var probe = lineStart
                while probe < index, characters[probe] == " " || characters[probe] == "\t" { probe += 1 }
                if probe < index, characters[probe] == ">" {
                    for position in lineStart..<index { isQuoted[position] = true }
                }
                lineStart = index + 1
            }
            index += 1
        }
    }

    /// From an attribution marker to the end of its line.
    ///
    /// Matching is on lowercased characters with a word-boundary check on both
    /// ends, so "he said" does not fire inside "the said item".
    private static func markAfterAttributions(in characters: [Character], into isQuoted: inout [Bool]) {
        // `.lowercased().first ?? c` rather than `Character($0.lowercased())`:
        // the latter traps when a lowercase mapping yields more than one
        // grapheme, and a trap in safety code is not an acceptable failure mode.
        let lowered = characters.map { character -> Character in
            character.isUppercase ? (character.lowercased().first ?? character) : character
        }

        for marker in attributionMarkers {
            let needle = Array(marker.joined(separator: " "))
            guard needle.count <= lowered.count else { continue }
            var index = 0
            while index + needle.count <= lowered.count {
                if matchesWord(needle, in: lowered, at: index) {
                    var end = index
                    while end < characters.count, characters[end] != "\n" { end += 1 }
                    for position in index..<end { isQuoted[position] = true }
                    index = max(end, index + 1)
                } else {
                    index += 1
                }
            }
        }
    }

    private static func matchesWord(_ needle: [Character], in haystack: [Character], at start: Int) -> Bool {
        // Word boundary before.
        if start > 0, haystack[start - 1].isLetter || haystack[start - 1].isNumber { return false }
        for offset in needle.indices {
            let position = start + offset
            let expected = needle[offset]
            let actual = haystack[position]
            // Any run of whitespace satisfies a space in the needle.
            if expected == " " {
                if !actual.isWhitespace { return false }
            } else if actual != expected {
                return false
            }
        }
        // Word boundary after.
        let after = start + needle.count
        if after < haystack.count, haystack[after].isLetter || haystack[after].isNumber { return false }
        return true
    }
}

// MARK: - S2: language

/// Whether Aura can read this at all.
///
/// ---------------------------------------------------------------------------
/// WHY THIS DOES NOT SCORE AGAINST THE TRAINED VOCABULARY, AS §2.2 SAYS TO
/// ---------------------------------------------------------------------------
///
/// `failure-and-edge-cases.md` §2 step 2 says "score the buffer against the
/// trained vocabulary". Taken literally today that gate would suppress almost
/// all English, because the trained vocabulary is 65 hand-authored seeds of
/// character n-grams (`classifier/README.md`) — its coverage of ordinary English
/// is far below any threshold that would let a Tagalog sentence through.
/// Implementing the sentence as written would produce a gate that is either
/// always-on or useless, and would look like it worked.
///
/// So the primary signal here is the **English function-word rate**: the
/// fraction of tokens that are closed-class English words (pronouns, auxiliaries,
/// determiners, prepositions, conjunctions). Function words are ~40–50% of any
/// English sentence and are the standard cheap language discriminator; they are
/// also the part of English that a 65-seed model has no useful coverage of. The
/// list below is fixed, small, and auditable.
///
/// A real vocabulary probe can be injected as a *corroborator* once
/// `lexicon-en.txt` is more than the 300-word stub it is today. It is optional
/// and defaults to absent.
///
/// **The thresholds below are an unvalidated operating point.** They were chosen
/// by hand against a handful of examples, not measured against a multilingual
/// corpus. See the issue filed alongside this file.
public struct LanguageGate: Sendable {

    /// Below this many tokens there is not enough evidence to judge, and §0 says
    /// what to do with insufficient evidence.
    public var minimumTokensToJudge: Int
    /// Minimum fraction of tokens that must be English function words.
    public var minimumFunctionWordRate: Double
    /// Maximum fraction of *letters* that may be outside the Latin scripts.
    public var maximumNonLatinLetterFraction: Double

    public init(minimumTokensToJudge: Int = 6,
                minimumFunctionWordRate: Double = 0.25,
                maximumNonLatinLetterFraction: Double = 0.25) {
        self.minimumTokensToJudge = minimumTokensToJudge
        self.minimumFunctionWordRate = minimumFunctionWordRate
        self.maximumNonLatinLetterFraction = maximumNonLatinLetterFraction
    }

    public static let `default` = LanguageGate()

    /// `nil` means "no opinion is available and none is claimed".
    public func decide(text: String, inputModePrimaryLanguage: String? = nil) -> ScoringDecision {
        if let language = inputModePrimaryLanguage, !LanguageGate.isEnglishVariant(language) {
            // §2 step 3: a corroborator, not a substitute — but a *disagreeing*
            // corroborator is decisive in the suppressing direction only.
            return .suppress(.languageOutOfScope)
        }

        if nonLatinLetterFraction(text) > maximumNonLatinLetterFraction {
            return .suppress(.scriptOutOfScope)
        }

        let tokens = CrisisTextNormalizer.tokens(text)
        guard tokens.count >= minimumTokensToJudge else {
            return .suppress(.languageOutOfScope)
        }

        let hits = tokens.reduce(into: 0) { total, token in
            if LanguageGate.englishFunctionWords.contains(token) { total += 1 }
        }
        let rate = Double(hits) / Double(tokens.count)
        return rate >= minimumFunctionWordRate ? .score : .suppress(.languageOutOfScope)
    }

    /// Fraction of letters that are outside the Latin blocks. Digits,
    /// punctuation, whitespace and emoji are excluded from both numerator and
    /// denominator — a message that is mostly emoji is not a foreign language,
    /// it is a message that is mostly emoji.
    public func nonLatinLetterFraction(_ text: String) -> Double {
        var latin = 0
        var other = 0
        for scalar in text.unicodeScalars {
            guard scalar.properties.isAlphabetic else { continue }
            if LanguageGate.isLatinScalar(scalar) { latin += 1 } else { other += 1 }
        }
        let total = latin + other
        guard total > 0 else { return 0 }
        return Double(other) / Double(total)
    }

    /// Range membership rather than a script property, because `Unicode.Scalar`
    /// exposes no script in the standard library and this must compile on Linux
    /// without ICU. Basic Latin, Latin-1 Supplement, Latin Extended-A/B/Additional,
    /// IPA Extensions.
    static func isLatinScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0041...0x005A, 0x0061...0x007A: return true   // A–Z a–z
        case 0x00C0...0x024F:                  return true   // Latin-1 Supp … Extended-B
        case 0x0250...0x02AF:                  return true   // IPA Extensions
        case 0x1E00...0x1EFF:                  return true   // Latin Extended Additional
        default:                               return false
        }
    }

    static func isEnglishVariant(_ identifier: String) -> Bool {
        let lowered = identifier.lowercased()
        return lowered == "en" || lowered.hasPrefix("en-") || lowered.hasPrefix("en_")
    }

    /// Closed-class English. 185 words.
    ///
    /// Deliberately **excludes** high-frequency English words that are also
    /// high-frequency in the languages this gate most needs to reject: `a`, `no`,
    /// `me`, `son`, `sin`, `la`, `mi`, `su`, `en`, `un`. Dropping `a` costs real
    /// English coverage — it is the second most common word in the language — and
    /// it is dropped anyway, because a shared token inflates the score of exactly
    /// the text this gate exists to reject. Suppressing a little more English is
    /// the affordable error; §0 says which way to lean.
    public static let englishFunctionWords: Set<String> = [
        // pronouns
        "i", "you", "he", "she", "it", "we", "they", "him", "her", "them", "us",
        "my", "your", "his", "its", "our", "their", "mine", "yours", "hers",
        "myself", "yourself", "himself", "herself", "itself", "ourselves",
        "themselves", "who", "whom", "whose", "which", "that", "this", "these",
        "those", "anyone", "everyone", "someone", "nobody", "everything",
        "something", "nothing", "anything",
        // auxiliaries and common verbs
        "am", "is", "are", "was", "were", "be", "been", "being",
        "do", "does", "did", "done", "have", "has", "had", "having",
        "will", "would", "shall", "should", "can", "could", "may", "might",
        "must", "get", "got", "know", "think", "want", "need", "say", "said",
        "go", "going", "went", "make", "made", "take", "come", "see", "let",
        // determiners and quantifiers
        "the", "an", "some", "any", "all", "both", "each", "every", "few",
        "many", "much", "more", "most", "other", "another", "such",
        // prepositions and conjunctions
        "of", "to", "in", "for", "on", "with", "at", "by", "from", "about",
        "into", "through", "during", "before", "after", "above", "below",
        "between", "under", "over", "again", "further", "then", "once", "here",
        "there", "when", "where", "why", "how", "and", "but", "or", "because",
        "as", "until", "while", "if", "than", "so", "though", "although",
        "unless", "since", "whether",
        // negation, contractions and high-frequency adverbs
        "not", "don't", "dont", "doesn't", "doesnt", "didn't", "didnt",
        "can't", "cant", "won't", "wont", "isn't", "isnt", "aren't", "arent",
        "i'm", "im", "you're", "youre", "it's", "i've", "ive",
        "i'll", "ill", "just", "only", "even", "still", "always", "never",
        "ever", "very", "really", "too", "also", "now", "yes", "ok", "okay",
    ]
}

// MARK: - The gate stack

/// Runs the four gates. Stateless; the caller owns the ledger.
public struct SuppressionGates: Sendable {

    private let lexicon: CrisisLexicon
    private let language: LanguageGate

    public init(lexicon: CrisisLexicon = .shared, language: LanguageGate = .default) {
        self.lexicon = lexicon
        self.language = language
    }

    /// Everything the gates need. All of it is already in the controller's hand
    /// at the top of `sampleOnce()`.
    public struct Input {
        /// The ring-buffer snapshot. Held for the duration of one call; never
        /// stored, never logged.
        public var text: String
        /// `AuthorshipLedger.typedCharacterCount`.
        public var typedCharacterCount: Int
        /// The host field's traits, snapshotted at focus.
        public var field: FieldTraits
        /// `UITextInputMode.current?.primaryLanguage`. Optional corroborator.
        public var inputModePrimaryLanguage: String?

        public init(text: String,
                    typedCharacterCount: Int,
                    field: FieldTraits = FieldTraits(),
                    inputModePrimaryLanguage: String? = nil) {
            self.text = text
            self.typedCharacterCount = typedCharacterCount
            self.field = field
            self.inputModePrimaryLanguage = inputModePrimaryLanguage
        }
    }

    /// The single call site. `.suppress` means: no score, no signal, no nudge,
    /// no shield, no card. Nothing happens and nothing is recorded.
    ///
    /// Evaluation order is S1, S4, S3, S2. S1 is first so that the strongest
    /// gate is unmistakably independent of the others when this file is read by
    /// someone auditing it — which will happen. The order changes only which
    /// reason is reported, never whether scoring proceeds; the outcome is
    /// silence either way, and `SuppressionReason.telemetrySafeLabel` is what
    /// keeps the reported reason from becoming a record.
    public func evaluate(_ input: Input) -> ScoringDecision {
        // S1 — crisis vocabulary.
        //
        // In the keyboard the correct behaviour is total suppression, and
        // explicitly NOT a resource card. Three independently sufficient
        // reasons, from `failure-and-edge-cases.md` §1.2:
        //   1. Safety. A person disclosing something at the hardest moment of
        //      their life should not be interrupted by a keyboard handing them a
        //      phone number.
        //   2. Review. A crisis card inside a keyboard extension is the most
        //      Guideline 1.4.1-exposed surface Aura could construct; Apple
        //      rejected an app for "I'm here and ready to listen".
        //   3. Correctness. Keyword matching on a fragment is not detection, and
        //      `00-v1-scope.md` §B-1 defers detection permanently. Suppression
        //      makes no claim; a card makes one.
        // The card exists in the host app's conversation only. Do not "simplify"
        // this into a shared component.
        if lexicon.matches(input.text) {
            return .suppress(.crisisVocabulary)
        }

        // S4 — field type.
        guard input.field.permitsScoring else {
            return .suppress(.excludedFieldType)
        }

        // S3 — authorship, then quotation.
        guard authorshipPermits(input) else {
            return .suppress(.notAuthoredHere)
        }
        if QuotationScanner.scan(input.text).unquotedFraction < QuotationScanner.minimumUnquotedFraction {
            return .suppress(.quotedMaterial)
        }

        // S2 — language.
        return language.decide(text: input.text,
                               inputModePrimaryLanguage: input.inputModePrimaryLanguage)
    }

    private func authorshipPermits(_ input: Input) -> Bool {
        let length = input.text.count
        guard length > 0 else { return true }
        let fraction = min(1.0, Double(input.typedCharacterCount) / Double(length))
        return fraction >= AuthorshipLedger.minimumTypedFraction
    }
}

// MARK: - UIKit bridge

#if canImport(UIKit)
import UIKit

public extension FieldTraits {

    /// Snapshot the host field's traits.
    ///
    /// Reads go through `responds(to:)` for the same reason `ProxyTraits` in
    /// `KeyboardTheme.swift` does: these are `@objc optional` protocol
    /// requirements, and calling one the host's proxy does not implement is an
    /// unrecognised selector (Apple Forums 804509). That helper's own accessor
    /// is `private`, hence the small duplication here — consolidating it into
    /// `ProxyTraits` is a one-line change in a file this agent does not own.
    ///
    /// Every failed read falls back to the *scoring-permitted* value, because a
    /// keyboard that reads nothing must still work as a keyboard. S4 is the
    /// weakest of the four gates for exactly this reason, and it is the one
    /// whose failure is least harmful: the OS already withdraws third-party
    /// keyboards from secure fields.
    ///
    /// `permitsTextAssistance` rides along on the same snapshot rather than
    /// being tracked separately by the controller, so there is exactly one read
    /// of the field and exactly one place where "may Aura touch this field"
    /// is decided.
    static func snapshot(of proxy: UITextDocumentProxy) -> FieldTraits {
        let traits = scoringTraits(of: proxy)
        // The iOS counterpart of Android's `TYPE_TEXT_FLAG_NO_SUGGESTIONS`: the
        // host is asking for no autocorrection, which is a statement about
        // assistance only and must not change whether S4 permits scoring.
        guard ProxyTraits.autocorrectionType(of: proxy) == .no else { return traits }
        return traits.withoutTextAssistance()
    }

    private static func scoringTraits(of proxy: UITextDocumentProxy) -> FieldTraits {
        let secure = boolTrait(named: "isSecureTextEntry", of: proxy) ?? false

        var purpose = Purpose.unspecified
        if let raw = integerTrait(named: "keyboardType", of: proxy),
           let type = UIKeyboardType(rawValue: raw) {
            switch type {
            case .phonePad, .namePhonePad:
                purpose = .phoneNumber
            case .numberPad, .decimalPad, .numbersAndPunctuation, .asciiCapableNumberPad:
                purpose = .numeric
            case .URL:
                purpose = .url
            case .emailAddress:
                purpose = .emailAddress
            case .webSearch:
                purpose = .search
            default:
                purpose = .unspecified
            }
        }

        // One-time codes are a `textContentType`, not a keyboard type, and an
        // OTP field is very often `.numberPad` anyway — belt and braces.
        if let content = stringTrait(named: "textContentType", of: proxy) {
            if content == UITextContentType.oneTimeCode.rawValue {
                purpose = .oneTimeCode
            } else if content == UITextContentType.password.rawValue
                        || content == UITextContentType.newPassword.rawValue {
                return FieldTraits(isSecureTextEntry: true, purpose: purpose)
            } else if content == UITextContentType.telephoneNumber.rawValue {
                purpose = .phoneNumber
            } else if content == UITextContentType.URL.rawValue {
                purpose = .url
            } else if content == UITextContentType.emailAddress.rawValue {
                purpose = .emailAddress
            } else if let structured = structuredPersonalDataPurpose(for: content) {
                purpose = structured
            }
        }

        return FieldTraits(isSecureTextEntry: secure, purpose: purpose)
    }

    /// The six categories added to close `privacy-security-audit.md` D1.
    ///
    /// Kept as a separate function because the newer additions need
    /// `#available` checks and inlining those into the `else if` chain above
    /// would make it unreadable. Returns `nil` when the content type is not
    /// one of these, so the caller leaves `purpose` alone.
    ///
    /// **Availability, checked against Apple's own documentation JSON on
    /// 2026-07-26** (this file has never been compiled — see
    /// `docs/swift-on-linux.md` — so every symbol below was verified by
    /// reading `developer.apple.com/tutorials/data/documentation/uikit/
    /// uitextcontenttype/<symbol>.json` rather than by a build):
    ///
    /// - iOS 10.0 — `name`, `namePrefix`, `givenName`, `middleName`,
    ///   `familyName`, `nameSuffix`, `nickname`; `fullStreetAddress`,
    ///   `streetAddressLine1/2`, `addressCity`, `addressState`,
    ///   `addressCityAndState`, `postalCode`, `sublocality`, `countryName`;
    ///   `creditCardNumber`.
    /// - iOS 11.0 — `username`.
    /// - **iOS 15.0** — `dateTime`.
    /// - **iOS 17.0** — `birthdate`, `birthdateDay/Month/Year`;
    ///   `creditCardSecurityCode`; `creditCardName`, `creditCardGivenName`,
    ///   `creditCardMiddleName`, `creditCardFamilyName`;
    ///   `creditCardExpiration`, `creditCardExpirationMonth`,
    ///   `creditCardExpirationYear`, `creditCardType`.
    ///
    /// The repo declares no deployment target anywhere, and `CrisisCard.swift`
    /// already guards at iOS 16, so the two post-10 groups are guarded rather
    /// than assumed. Note the pre-existing `UITextContentType.oneTimeCode` use
    /// in `snapshot(of:)` is iOS 12.0 and is *not* guarded — flagged, not fixed
    /// here, because changing it is outside this change's remit.
    private static func structuredPersonalDataPurpose(
        for content: String
    ) -> Purpose? {
        // iOS 10.0 — no availability guard needed on any plausible target.
        let names: Set<String> = [
            UITextContentType.name.rawValue,
            UITextContentType.namePrefix.rawValue,
            UITextContentType.givenName.rawValue,
            UITextContentType.middleName.rawValue,
            UITextContentType.familyName.rawValue,
            UITextContentType.nameSuffix.rawValue,
            UITextContentType.nickname.rawValue,
        ]
        if names.contains(content) { return .personName }

        let addresses: Set<String> = [
            UITextContentType.fullStreetAddress.rawValue,
            UITextContentType.streetAddressLine1.rawValue,
            UITextContentType.streetAddressLine2.rawValue,
            UITextContentType.addressCity.rawValue,
            UITextContentType.addressState.rawValue,
            UITextContentType.addressCityAndState.rawValue,
            UITextContentType.postalCode.rawValue,
            UITextContentType.sublocality.rawValue,
            UITextContentType.countryName.rawValue,
        ]
        if addresses.contains(content) { return .postalAddress }

        if content == UITextContentType.username.rawValue { return .username }
        if content == UITextContentType.creditCardNumber.rawValue { return .paymentCardNumber }

        // `dateTime` is iOS 15.0, not iOS 10 as its neighbours are.
        if #available(iOS 15.0, *) {
            if content == UITextContentType.dateTime.rawValue { return .dateOfBirth }
        }

        // iOS 17 added first-class birthdate, CVC and card-expiry content types.
        // Below 17 there is no dedicated signal for any of them; see the note on
        // `Purpose.paymentCardSecurityCode` for why that is safe rather than
        // merely tolerable.
        if #available(iOS 17.0, *) {
            let birthdates: Set<String> = [
                UITextContentType.birthdate.rawValue,
                UITextContentType.birthdateDay.rawValue,
                UITextContentType.birthdateMonth.rawValue,
                UITextContentType.birthdateYear.rawValue,
            ]
            if birthdates.contains(content) { return .dateOfBirth }

            if content == UITextContentType.creditCardSecurityCode.rawValue {
                return .paymentCardSecurityCode
            }

            let cardNames: Set<String> = [
                UITextContentType.creditCardName.rawValue,
                UITextContentType.creditCardGivenName.rawValue,
                UITextContentType.creditCardMiddleName.rawValue,
                UITextContentType.creditCardFamilyName.rawValue,
            ]
            if cardNames.contains(content) { return .personName }

            let cardFields: Set<String> = [
                UITextContentType.creditCardExpiration.rawValue,
                UITextContentType.creditCardExpirationMonth.rawValue,
                UITextContentType.creditCardExpirationYear.rawValue,
                UITextContentType.creditCardType.rawValue,
            ]
            if cardFields.contains(content) { return .paymentCardNumber }
        }

        return nil
    }

    private static func integerTrait(named name: String, of proxy: UITextDocumentProxy) -> Int? {
        guard let object = proxy as? NSObject,
              object.responds(to: NSSelectorFromString(name)),
              let value = object.value(forKey: name) as? NSNumber
        else { return nil }
        return value.intValue
    }

    private static func boolTrait(named name: String, of proxy: UITextDocumentProxy) -> Bool? {
        guard let object = proxy as? NSObject,
              object.responds(to: NSSelectorFromString(name)),
              let value = object.value(forKey: name) as? NSNumber
        else { return nil }
        return value.boolValue
    }

    private static func stringTrait(named name: String, of proxy: UITextDocumentProxy) -> String? {
        guard let object = proxy as? NSObject,
              object.responds(to: NSSelectorFromString(name)),
              let value = object.value(forKey: name) as? String
        else { return nil }
        return value
    }
}
#endif

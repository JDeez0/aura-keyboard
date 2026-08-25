//
//  ConfusionSetCorrector.swift
//  AuraKeyboard
//
//  The one deliberate exception to the absolute rule that a correctly-typed
//  real word is never auto-corrected.
//
//  WHY A TABLE AND NOT A MODEL
//  ---------------------------
//  Every published statistical approach to this problem needs context on BOTH
//  sides of the word. Golding & Schabes 1996 showed the pairs at issue here
//  (its/it's, your/you're, were/we're, their/there/they're) are 100%
//  "different part-of-speech" pairs, decided by the tag of the FOLLOWING word;
//  LanguageTool has an 8 GB n-gram model loaded and still routes exactly these
//  pairs to hand-written part-of-speech rules keyed on what comes after.
//  A keyboard correcting on space-press has only what came BEFORE.
//
//  And the accuracy bar is brutal. Golding & Roth's best method gets 98.6-99.2%
//  on its/it's — one to two wrong flips per hundred uses. Carlson, Rosen & Roth
//  reached 99.6% only by staying silent on 23% of decisions. For a keyboard
//  that silently rewrites text, a wrong flip per hundred is a wrong flip most
//  days, and this product rejected the feature over a single "Fable" -> "table".
//
//  So: no statistics, no thresholds, no tuning. A curated token table for the
//  cases the PRECEDING word genuinely decides, and nothing at all for the rest
//  (those stay as tappable bar suggestions, which is the current behaviour).
//  Every entry is auditable by reading it, and the failure set is finite and
//  enumerable rather than a long tail of phrases needing exceptions --
//  LanguageTool needs ~300 hand-written phrase exemptions to keep its
//  statistical version tolerable.
//
//  This mirrors what AOSP ships to billions of devices: a dictionary word is
//  never auto-corrected unless an explicit allowlist entry names it, and such
//  an entry bypasses scoring entirely.
//

import Foundation

public enum ConfusionSetCorrector {

    /// A real word that may be replaced, and the evidence required.
    struct Entry {
        let literal: String
        let corrected: String
        /// Preceding words that make the contraction certain. Empty means the
        /// only trigger is sentence start.
        let triggers: Set<String>
        /// Preceding words that make the literal certain. Checked FIRST, so a
        /// blocker always beats a trigger.
        let blockers: Set<String>
        /// Whether the start of a sentence (no preceding word) is itself a
        /// trigger.
        let sentenceStartTriggers: Bool
    }

    /// Subject pronouns before a verb: the shared trigger for the contractions
    /// whose apostrophe-less form is a noun ("cant", "wont").
    private static let subjectPronouns: Set<String> = [
        "i", "you", "we", "they", "he", "she", "it", "who", "that", "there",
    ]

    /// Tier 1 only: pairs the PRECEDING word decides on its own.
    ///
    /// Deliberately excluded, with reasons:
    ///   its/it's, your/you're, were/we're, their/there/they're, well/we'll --
    ///     decided by the following word, not this one.
    ///   id/I'd -- "ID" is far too common on a phone ("photo id", "login id").
    ///   wed/hell/shell -- "we'd", "he'll", "she'll" are not even in the
    ///     lexicon, and all three literals are common words.
    static let entries: [Entry] = [
        // "cant" the noun is hypocritical talk, and it takes a determiner or
        // an adjective: "political cant", "the cant of politicians".
        Entry(literal: "cant", corrected: "can't",
              triggers: subjectPronouns,
              blockers: ["the", "a", "an", "my", "your", "his", "her", "their",
                         "our", "its", "of", "political", "religious", "moral",
                         "prison", "thieves"],
              sentenceStartTriggers: false),

        // "wont" the noun means habit, and appears as "his wont" / "was wont to".
        Entry(literal: "wont", corrected: "won't",
              triggers: subjectPronouns,
              blockers: ["his", "her", "my", "your", "their", "our", "was",
                         "is", "are", "be", "as", "usual"],
              sentenceStartTriggers: false),

        // "lets" the verb needs a third-person subject: "it lets you".
        Entry(literal: "lets", corrected: "let's",
              triggers: ["and", "so", "but", "ok", "okay", "then", "alright",
                         "now", "hey", "well"],
              blockers: ["it", "that", "which", "he", "she", "this", "who",
                         "one", "system", "app"],
              sentenceStartTriggers: true),

        // "sm" entered the lexicon as texting shorthand ("love you sm"), which
        // also made it a PROTECTED word — and it sits one adjacent key from
        // "am" (a/s), so "i am" typed with a slip becomes "i sm" and the
        // ordinary corrector may no longer touch it. "sm" never follows "i"
        // in its own reading, so the one trigger is decisive. This entry ships
        // WITH the lexicon addition (extend_lexicon_texting.py) as its safety
        // companion — remove one only with the other.
        Entry(literal: "sm", corrected: "am",
              triggers: ["i"],
              blockers: [],
              sentenceStartTriggers: false),

        // "gpt" (the model) is protected vocabulary one adjacent key from
        // "got" (o/p): "i got it" slips into "i gpt it". Personal subject
        // pronouns and "just" decide it — nobody writes "i gpt" meaning the
        // model. "that"/"there" are deliberately NOT triggers ("that gpt
        // update" is the model), and the blockers mark the model reading
        // ("use gpt", "chat gpt"). Companion to the lexicon addition, same
        // as "sm".
        Entry(literal: "gpt", corrected: "got",
              triggers: ["i", "you", "we", "they", "he", "she", "it", "who",
                         "just"],
              blockers: ["the", "a", "an", "use", "using", "used", "chat",
                         "ask", "asked", "asking", "with", "on", "my", "your",
                         "like", "than", "then", "and", "or", "to", "for",
                         "from", "about", "of", "vs", "versus"],
              sentenceStartTriggers: false),

        // "ill" the adjective follows a copula or an intensifier. Only sentence
        // start triggers the contraction, which is deliberately narrow.
        Entry(literal: "ill", corrected: "I'll",
              triggers: [],
              blockers: ["was", "is", "am", "are", "been", "be", "feel",
                         "feels", "felt", "look", "looks", "looked", "seem",
                         "seems", "get", "gets", "getting", "fell", "so",
                         "very", "too", "quite", "really", "terminally",
                         "seriously", "mentally", "gravely", "chronically",
                         "critically"],
              sentenceStartTriggers: true),
    ]

    private static let index: [String: Entry] = {
        Dictionary(uniqueKeysWithValues: entries.map { ($0.literal, $0) })
    }()

    /// Determiners that turn a plural-looking contraction spelling back into an
    /// ordinary plural noun: "the hows and whys", "all the whats and wheres".
    private static let pluralisingDeterminers: Set<String> = [
        "the", "a", "an", "these", "those", "all", "some", "many", "few",
    ]

    /// True when a restored-apostrophe spelling is really a plural noun here.
    /// Guards the Tier-0 restorations ("hows" -> "how's") against the one
    /// residual reading that survives removing them from the lexicon.
    public static func isPluralisedNoun(literal: String, previousWord: String?) -> Bool {
        guard let previous = previousWord?.lowercased(), pluralisingDeterminers.contains(previous) else {
            return false
        }
        return literal.lowercased().hasSuffix("s")
    }

    /// The confusable this word should become, or nil to leave it alone.
    ///
    /// Returns nil unless the evidence is affirmative: silence is the default
    /// and every guard below fails closed.
    public static func correction(for literal: String, previousWord: String?) -> String? {
        guard let entry = index[literal.lowercased()] else { return nil }

        // Guard 1: never touch a token capitalised mid-sentence. This is
        // LanguageTool's anti-proper-noun rule, and it is what would have
        // saved "Fable" -- a capitalised word mid-sentence is a name.
        let isCapitalised = literal.first?.isUppercase == true
        if isCapitalised, previousWord != nil { return nil }

        // Guard 2: shouting or mixed with digits is deliberate input (AOSP
        // refuses on isMostlyCaps and hasDigits).
        if literal.contains(where: { $0.isNumber }) { return nil }
        if literal.count > 1, literal.allSatisfy({ !$0.isLowercase && $0.isLetter }) { return nil }

        guard let previous = previousWord?.lowercased() else {
            // Sentence start, for the entries where that alone is decisive.
            return entry.sentenceStartTriggers ? cased(entry, like: literal) : nil
        }

        // Blockers are checked before triggers so the literal always wins ties.
        if entry.blockers.contains(previous) { return nil }
        return entry.triggers.contains(previous) ? cased(entry, like: literal) : nil
    }

    /// "cant" -> "can't", "Cant" -> "Can't". "ill" -> "I'll" keeps its own
    /// capital either way, since the pronoun is always capitalised.
    private static func cased(_ entry: Entry, like literal: String) -> String {
        guard literal.first?.isUppercase == true,
              entry.corrected.first?.isUppercase == false else {
            return entry.corrected
        }
        return entry.corrected.prefix(1).uppercased() + entry.corrected.dropFirst()
    }
}

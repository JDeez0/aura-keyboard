//
//  RetroCorrector.swift
//  AuraKeyboard
//
//  Fixes the PREVIOUS word once the next one arrives.
//
//  The confusable pairs people actually get wrong -- were/we're, your/you're,
//  its/it's, their/they're, lets/let's -- are decided almost entirely by the
//  word that FOLLOWS them. Golding & Schabes 1996 showed every one of them is a
//  "different part-of-speech" pair resolved by the next word's tag, and
//  LanguageTool has an 8 GB n-gram model loaded yet still routes exactly these
//  pairs to hand-written rules keyed on what comes after.
//
//  A keyboard correcting on space-press has only what came before, which is why
//  ConfusionSetCorrector can reach so few of them. This module is the other
//  half: when the next word is committed, look back one word and re-decide with
//  the evidence that was missing. Apple shipped the same idea in iOS 17 as
//  "sentence-level autocorrections".
//
//  PRECISION IS EVERYTHING HERE. Rewriting a word the user already looked at is
//  more jarring than never fixing it, so every rule needs BOTH sides to agree:
//  the left context must not rule the correction out, and the right context
//  must positively rule it in. "were going" becomes "we're going", but "they
//  were going" is left alone, because "they" is exactly the evidence that the
//  plural verb is correct.
//

import Foundation

public enum RetroCorrector {

    /// A pair that only the following word can decide.
    struct Rule {
        let literal: String
        let corrected: String
        /// Words that, appearing BEFORE the literal, prove the literal is right.
        let leftBlockers: Set<String>
        /// When true the literal must start a sentence — nothing before it.
        let requiresSentenceStart: Bool
        /// A gerund after it ("going", "coming") rules the correction in.
        let gerundConfirms: Bool
        /// Specific following words that rule the correction in.
        let followers: Set<String>
    }

    /// Subjects that make a plural verb correct: "they were going" must stand.
    private static let pluralSubjects: Set<String> = [
        "they", "we", "you", "there", "who", "these", "those", "people",
        "things", "others", "all", "both", "some", "many", "few", "kids",
        "they've", "children",
    ]

    /// Base-form verbs common after "let's". A closed list, because the whole
    /// point is that this fires only when it is certain.
    private static let baseVerbs: Set<String> = [
        "go", "do", "see", "try", "get", "make", "take", "start", "keep",
        "talk", "meet", "eat", "play", "work", "move", "call", "check",
        "find", "look", "think", "say", "give", "run", "walk", "watch",
        "hope", "hang", "grab", "head", "wait", "stop", "finish", "begin",
    ]

    /// Adjectives that follow "you're" far more often than they follow "your".
    /// Shared by the were/your/its/their rules; a predicate or predicative
    /// (adjective or adverb complement) after a possessive is a strong signal
    /// that a contraction was meant — nobody writes "your happy" or "their
    /// home" as a possessive, "its ready" is the error for "it's ready", and
    /// at a sentence start "Were happy" is a subject-less fragment that a
    /// past-tense "were" cannot head. Deliberately EXCLUDES gerunds (-ing
    /// words), which the `gerundConfirms` flags already handle with their own
    /// blockers — a bare "your running" / "their running shoes" possessive
    /// must survive.
    private static let predicateAdjectives: Set<String> = [
        "welcome", "right", "wrong", "sure", "awesome", "amazing", "good",
        "great", "ok", "okay", "fine", "late", "early", "correct", "funny",
        "crazy", "kidding", "joking", "lucky", "smart", "nice", "sweet",
        // Common predicatives/complements the classic set omitted — each an
        // everyday "we're/you're/they're/it's ___" (never a possessive).
        "happy", "sorry", "ready", "tired", "bored", "scared", "afraid",
        "glad", "proud", "excited", "hungry", "thirsty", "lonely", "busy",
        "alone", "done", "gone",
        // Bare intensifiers and function words that a possessive cannot take
        // before a complement: "you're really/too/quite" but never "your
        // really" as a possessive. "so" / "very" are deliberately EXCLUDED:
        // "your so-called friend" and "your very own/first" are real
        // possessives that the bar's next-words would corrupt (those reach
        // SENTENCE-INITIAL "Were so/very happy" via wereSentenceStartFollowers,
        // where the subject-less fragment makes the contraction safe). Also
        // excluded: common NOUN followers ("your home/back", "their open
        // door", "her free time", "your safe space", "your next step").
        "really", "too", "quite", "still", "just", "pretty",
        "here", "there", "not", "never", "that", "gonna",
        "about", "able", "now", "also", "even", "finally", "already",
        "always", "probably",
    ]


    /// Intensifier/adverb-followers that, after SENTENCE-INITIAL "were", can
    /// only be the contraction: past-tense "were" (plural "be") requires a
    /// subject pronoun or noun to follow — it cannot head a bare fragment the
    /// way "we're" can. "Were so happy", "Were really going", "Were gonna"
    /// are each the contraction; "so/very/gonna" etc. would need "they/you"
    /// after past-tense "were". Kept separate from `predicateAdjectives` so
    /// the sentence-start-only rule can safely include them without loosening
    /// the mid-sentence rules.
    private static let wereSentenceStartFollowers: Set<String> = [
        "so", "very", "really", "too", "quite", "still", "just", "pretty",
        "gonna", "about", "able", "not", "never", "here", "back", "home",
        "all", "both", "almost", "nearly", "also", "even", "finally", "now",
        "officially", "definitely", "probably", "already", "always",
    ]


    static let rules: [Rule] = [
        // "Were going" -> "We're going". The strongest rule of the set, and the
        // only one where a gerund is decisive: sentence-initial "Were" is a
        // yes/no question, so English puts the subject straight after the
        // auxiliary. Google Books `_START_ Were *` returns they/you/the/there/
        // not/it/we/these/I/this and ZERO -ing words -- the gerund is not merely
        // correlated with the answer, it is incompatible with the alternative.
        // Mid-sentence it collapses (that/and/if/when/but/because are top-10
        // left contexts for BOTH readings), which is why this never fires there.
        Rule(literal: "were", corrected: "we're",
             leftBlockers: pluralSubjects, requiresSentenceStart: true,
             gerundConfirms: true,
             followers: Set(predicateAdjectives).union(wereSentenceStartFollowers)),

        // "your going" -> "you're going". The gerund needs help here: a
        // possessive can precede an attributive gerund ("your running shoes"),
        // and "of your going" is a legitimate noun phrase, so the prepositions
        // that introduce one are blocked.
        Rule(literal: "your", corrected: "you're",
             leftBlockers: ["of", "about", "to", "in", "for", "on", "with",
                            "at", "from", "prevent", "justify"],
             requiresSentenceStart: false,
             gerundConfirms: true, followers: predicateAdjectives),

        // "its been" -> "it's been". A possessive cannot precede "been", which
        // makes this one unconditional -- unlike "its" + gerund, which reads
        // perfectly well as a possessive ("its running costs", "its opening
        // hours") and is therefore NOT used.
        Rule(literal: "its", corrected: "it's",
             leftBlockers: [], requiresSentenceStart: false,
             gerundConfirms: false,
             followers: Set(["been", "gonna"]).union(predicateAdjectives)),

        // "their the" -> "they're the". Two determiners cannot stack, so a
        // determiner after a possessive rules the possessive out. Gerunds are
        // not used for the same reason as "its".
        Rule(literal: "their", corrected: "they're",
             leftBlockers: [], requiresSentenceStart: false,
             gerundConfirms: false,
             followers: Set(["the", "my", "your", "our", "his", "her", "a", "an"])
                 .union(predicateAdjectives)),

        // "Lets go" -> "Let's go". SENTENCE-INITIAL ONLY. "lets you" is a fifth
        // of all occurrences of "lets" and is the correct third-person verb
        // ("it lets you sleep"), and the subject can be any noun at all ("my
        // phone lets you..."), so no blocker list can be complete. At a
        // sentence start there is no subject for that reading to use.
        Rule(literal: "lets", corrected: "let's",
             leftBlockers: [], requiresSentenceStart: true,
             gerundConfirms: false, followers: baseVerbs),

        // "id you want" -> "if you want" (founder report, 2026-08-25). d and f
        // are neighbours, and "id" is a real word ("photo id"), so the space-
        // press corrector is forbidden from touching it — and the slip
        // corrector deliberately excludes 2-letter words after "i id" became
        // "i is". This is the mechanism that CAN reach it: the following word.
        // The follower set is what comes after "if" but never after the noun
        // "id" — no noun takes a bare pronoun or determiner straight after it
        // ("id you", "id the") — and the blockers are the words that mark the
        // noun ("photo id", "my id"), each of which is also a word "if" cannot
        // follow, so blocking them costs nothing.
        Rule(literal: "id", corrected: "if",
             leftBlockers: idNounMarkers, requiresSentenceStart: false,
             gerundConfirms: false, followers: [
                 "you", "u", "ya", "ur", "i", "im", "we", "they", "he", "she",
                 "it", "its", "that", "this", "the", "a", "an", "my", "your",
                 "anyone", "someone", "everyone", "anybody", "somebody",
                 "nothing", "anything", "something", "not", "so", "possible",
                 "needed", "necessary", "thats", "theres", "youre", "hes",
                 "shes", "theyre",
             ]),

        // "id love to" -> "I'd love to". The other reading of the same slip-
        // less token: dropping the apostrophe from "I'd" (restoration can't
        // fire — "id" is a word). Followers are verbs and adverbs that follow
        // a modal but never the noun and never "if": "if love" / "if rather"
        // are not English, so the two id-rules cannot collide. Deliberately
        // excluded followers, each a real "if" continuation: "say" (if, say,
        // ten people), "just" (if just one), "still" (if still needed),
        // "already", "also".
        Rule(literal: "id", corrected: "I'd",
             leftBlockers: idNounMarkers, requiresSentenceStart: false,
             gerundConfirms: false, followers: [
                 "love", "like", "rather", "prefer", "go", "be", "have",
                 "need", "want", "take", "get", "do", "try", "come", "stay",
                 "wait", "suggest", "recommend", "appreciate", "imagine",
                 "assume", "guess", "bet", "never", "probably", "definitely",
                 "honestly",
             ]),

        // "dint knoq" -> "don't know" (founder report, 2026-08-26). "dint"
        // is a real word (rank ~47k, "by dint of") so the space-press
        // corrector is forbidden — and its only genuine usage carries "by"
        // in front, which is the entire blocker list. The follower is what
        // separates the auxiliary from the archaism: nothing follows the
        // noun "dint" but "of", and a bare verb after "dint" is a sentence
        // only the contraction can head. ("didn't" is the other reading of
        // the slip; the founder's call is "don't".)
        Rule(literal: "dint", corrected: "don't",
             leftBlockers: ["by"], requiresSentenceStart: false,
             gerundConfirms: false, followers: negatedAuxiliaryFollowers),

        // "cant"/"wont" + verb, the retro halves of the ConfusionSet entries:
        // those fire immediately after a subject pronoun ("i cant"), but a
        // sentence-start or unusual left context left "cant believe this"
        // standing. The blockers are the same noun contexts the immediate
        // rules protect.
        Rule(literal: "cant", corrected: "can't",
             leftBlockers: ["the", "a", "an", "my", "your", "his", "her",
                            "their", "our", "its", "of", "political",
                            "religious", "moral", "prison", "thieves"],
             requiresSentenceStart: false,
             gerundConfirms: false, followers: negatedAuxiliaryFollowers),
        Rule(literal: "wont", corrected: "won't",
             leftBlockers: ["his", "her", "my", "your", "their", "our",
                            "was", "is", "are", "be", "as", "usual"],
             requiresSentenceStart: false,
             gerundConfirms: false, followers: negatedAuxiliaryFollowers),
    ]

    /// Left contexts where "id" is the noun ("photo id", "my id"). Every one
    /// of them is also a word "if" cannot follow, so they are pure safety.
    private static let idNounMarkers: Set<String> = [
        "photo", "student", "user", "login", "touch", "face", "apple",
        "caller", "voter", "employee", "tax", "fake", "valid", "new", "real",
        "my", "your", "his", "her", "their", "our", "an", "the", "this",
        "that", "email",
    ]

    /// What follows a negated auxiliary ("don't/can't/won't ___") but never
    /// follows the rare-noun readings of dint/cant/wont: bare verbs plus the
    /// adverbs that sit between the auxiliary and its verb ("don't even
    /// know"). Shared by the three contraction-slip rules below.
    private static let negatedAuxiliaryFollowers: Set<String> = Set([
        "know", "think", "care", "want", "need", "like", "love", "have",
        "get", "see", "say", "tell", "understand", "remember", "forget",
        "mean", "feel", "mind", "matter", "worry", "believe", "trust",
        "blame", "ask", "answer", "text", "call", "reply", "respond",
        "listen", "look", "move", "stop", "start", "leave", "stay", "wait",
        "bother", "push", "touch", "judge", "panic", "stress", "expect",
        "deserve", "belong", "agree", "disagree", "regret", "apologize",
        "wanna", "gotta",
        "even", "really", "actually", "ever", "always", "never", "usually",
        "just", "also", "still", "quite", "wanna",
    ]).union([
        "go", "do", "try", "make", "take", "come", "keep", "talk", "meet",
        "eat", "play", "work", "give", "run", "walk", "watch", "hope",
        "hang", "grab", "check", "find",
    ])

    /// A literal may carry several rules ("id" -> "if" or "I'd"), with
    /// disjoint follower sets deciding which fires.
    private static let index: [String: [Rule]] = {
        Dictionary(grouping: rules, by: { $0.literal })
    }()

    /// A gerund or present participle, approximated without a tagger. Short
    /// words ending in "ing" that are nouns in their own right ("thing",
    /// "king", "ring") are excluded, since they are exactly the false friends.
    private static let gerundExceptions: Set<String> = [
        "thing", "things", "king", "ring", "wing", "sing", "bring", "spring",
        "string", "ceiling", "evening", "morning", "meaning", "building",
        "feeling", "nothing", "something", "anything", "everything",
    ]

    static func isGerund(_ word: String) -> Bool {
        let w = word.lowercased()
        return w.count >= 5 && w.hasSuffix("ing") && !gerundExceptions.contains(w)
    }

    /// What the previous word should become, or nil to leave it.
    ///
    /// - Parameters:
    ///   - previousWord: the already-typed word that may need fixing.
    ///   - beforePrevious: the word before THAT, or nil at a sentence start.
    ///   - nextWord: the word just committed, which supplies the evidence.
    public static func correction(previousWord: String,
                                  beforePrevious: String?,
                                  nextWord: String) -> String? {
        guard let candidates = index[previousWord.lowercased()] else { return nil }

        // Never rewrite a token capitalised mid-sentence — it is a name.
        if previousWord.first?.isUppercase == true, beforePrevious != nil { return nil }

        for rule in candidates {
            if rule.requiresSentenceStart, beforePrevious != nil { continue }
            if let before = beforePrevious?.lowercased(), rule.leftBlockers.contains(before) {
                continue
            }

            let next = nextWord.lowercased()
            let confirmed = (rule.gerundConfirms && isGerund(next)) || rule.followers.contains(next)
            guard confirmed else { continue }

            // Carry the typed capitalisation, so "Were going" becomes "We're
            // going". A correction that carries its own capital ("I'd") keeps it.
            guard previousWord.first?.isUppercase == true,
                  rule.corrected.first?.isUppercase == false else { return rule.corrected }
            return rule.corrected.prefix(1).uppercased() + rule.corrected.dropFirst()
        }
        return nil
    }

    /// The three words the rules need, read from the document text as it stood
    /// just BEFORE the committing space: `[... beforePrevious] previous this`.
    ///
    /// Lives here rather than in the controller because it decides where the
    /// sentence starts, and two rules fire only at a sentence start. The first
    /// version of this lived inline in AuraKeyboardController — a file no test
    /// on this machine can even compile — and split on every non-letter, which
    /// deleted the sentence boundary along with the punctuation. In "Hi. Were
    /// going" it reported "Hi" as the word before "Were", so those two rules
    /// could not fire anywhere except the opening sentence of an empty field
    /// (founder report, 2026-08-14).
    ///
    /// Returns nil when there are not two words to work with.
    public static func context(before text: String)
        -> (beforePrevious: String?, previous: String, thisWord: String)? {
        // A terminator ends the left context: nothing before it is evidence
        // about a word after it.
        let sentence = text.split(whereSeparator: { ".!?\n".contains($0) })
            .last.map(String.init) ?? text
        let tokens = sentence.split { !$0.isLetter && $0 != "'" && $0 != "\u{2019}" }
        guard tokens.count >= 2 else { return nil }
        return (beforePrevious: tokens.count >= 3 ? String(tokens[tokens.count - 3]) : nil,
                previous: String(tokens[tokens.count - 2]),
                thisWord: String(tokens[tokens.count - 1]))
    }

    /// How many characters to delete and what to type back, to replace
    /// `previousWord` when the document ends with "previousWord nextWord ".
    ///
    /// Verified against the real tail by the caller before anything is deleted —
    /// a miscount here would eat the user's text.
    public static func replacementPlan(previousWord: String,
                                       nextWord: String,
                                       replacement: String) -> (deleteCount: Int, insert: String) {
        (deleteCount: previousWord.count + 1 + nextWord.count + 1,
         insert: replacement + " " + nextWord + " ")
    }
}

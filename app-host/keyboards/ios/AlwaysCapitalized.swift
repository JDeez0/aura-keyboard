//
//  AlwaysCapitalized.swift
//  AuraKeyboard
//
//  Words that are wrong in lower case wherever they appear.
//
//  English has exactly one single-letter proper noun, and people type it in
//  lower case constantly because the shift key costs a press. Every keyboard
//  fixes this; Aura was not (founder report, 2026-08-14).
//
//  This is deliberately NOT a spelling correction and does not go through the
//  candidate ranking. Changing "i" to "I" alters case, not identity — nothing
//  the user meant is lost, there is no alternative reading to weigh, and no
//  frequency argument applies. That is why it sits outside the absolute rule
//  that protects real words: the rule exists to stop one word becoming a
//  DIFFERENT word, which a case change cannot do.
//
//  THE ENTRY BAR IS AMBIGUITY, NOT FREQUENCY. A word belongs here only if its
//  lower-case spelling has no other meaning. That is why the list omits things
//  it looks like it should contain:
//
//    "march", "may", "august"  — a verb, a modal, an adjective
//    "polish", "turkey", "china", "apple"  — ordinary nouns and verbs
//    "id", "ill", "ive", "im"  — "id" and "ill" are real words; the apostrophe
//                                restoration path handles the other two
//    "google"                  — a verb in lower case ("I googled it")
//
//  Getting one of those wrong would turn a word the user meant into a word they
//  did not, which is exactly what the absolute rule forbids.
//

import Foundation

public enum AlwaysCapitalized {

    /// "i" and its contractions, in both straight and typographic apostrophe
    /// forms, since the keyboard types the typographic one when the field asks
    /// for smart quotes.
    private static let pronoun: [String: String] = {
        var forms = ["i": "I"]
        for suffix in ["m", "ve", "ll", "d"] {
            forms["i'\(suffix)"] = "I'\(suffix)"
            forms["i\u{2019}\(suffix)"] = "I\u{2019}\(suffix)"
        }
        return forms
    }()

    /// Capitalised by convention and unambiguous in lower case. Days are all
    /// safe; three months are not and are absent by name above.
    private static let calendar = [
        "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday",
        "January", "February", "April", "June", "July",
        "September", "October", "November", "December",
    ]

    /// Names that carry a capital inside them, so lower-casing them is always
    /// wrong and no ordinary-word reading exists.
    private static let brands = [
        "iPhone", "iPad", "iOS", "iMessage", "MacBook", "AirPods", "FaceTime",
        "YouTube", "TikTok", "WhatsApp", "Netflix", "Spotify", "Instagram",
        "Snapchat", "LinkedIn", "PayPal", "eBay",
    ]

    private static let forms: [String: String] = {
        var all = pronoun
        for word in calendar + brands { all[word.lowercased()] = word }
        return all
    }()

    /// The capitalised form of `word`, or nil when it is already correct or is
    /// not one of these.
    public static func form(of word: String) -> String? {
        guard let correct = forms[word.lowercased()], correct != word else { return nil }
        return correct
    }
}

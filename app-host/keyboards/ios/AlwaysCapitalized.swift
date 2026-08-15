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
//  DIFFERENT word, which this cannot do.
//
//  The set is kept to forms whose lower-case spelling has no other meaning.
//  "im", "id", "ill" and "ive" are deliberately absent even though they look
//  like they belong: each is a real word or abbreviation in its own right
//  ("id" the psychological term, "ill" the adjective), and the contraction
//  path already handles the ones that are unambiguous.
//

import Foundation

public enum AlwaysCapitalized {

    /// Lower-case spelling → the form it must take. Apostrophe variants are
    /// listed in both straight and typographic forms, since the keyboard types
    /// the typographic one when the field asks for smart quotes.
    private static let forms: [String: String] = [
        "i": "I",
        "i'm": "I'm",
        "i've": "I've",
        "i'll": "I'll",
        "i'd": "I'd",
        "i\u{2019}m": "I\u{2019}m",
        "i\u{2019}ve": "I\u{2019}ve",
        "i\u{2019}ll": "I\u{2019}ll",
        "i\u{2019}d": "I\u{2019}d",
    ]

    /// The capitalised form of `word`, or nil when it is already correct or is
    /// not one of these.
    public static func form(of word: String) -> String? {
        guard let correct = forms[word.lowercased()], correct != word else { return nil }
        return correct
    }
}

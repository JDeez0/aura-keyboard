//
//  TapTrace.swift
//  AuraKeyboard
//
//  The per-word record of where each character's finger landed, and WHICH
//  character it was. Pure Foundation: this file compiles and is tested on
//  Linux, which is the only reason the alignment rule below can be trusted
//  before a Mac build exists.
//
//  Why the character is stored, and not just the point (gh#258)
//  ------------------------------------------------------------
//  The old buffer was `[TouchDecoder.Point]` and the controller decided whether
//  it described the current word with one comparison:
//
//      tapBuffer.count == word.count
//
//  That is a count coincidence, not an alignment. Two consequences, both
//  silent:
//
//    * A caret move the keyboard never observed as a keystroke (the user taps
//      into the text to reposition) leaves the previous word's points in the
//      buffer. If the next word happens to have the same number of characters,
//      `SpatialWordScorer` scores the new word's candidates against touch
//      coordinates describing a completely different region of the keyboard.
//      The result is an arbitrary candidate choice — "autocorrect is randomly
//      wrong" — never an added character, which is why nobody could reproduce
//      it deliberately.
//    * With only counts, nothing in the buffer could contradict the assumption.
//
//  Storing the tapped character makes the claim falsifiable: the trace is
//  aligned with a word only when the characters the user actually pressed spell
//  that word. A stale trace from a different word cannot pass, whatever its
//  length.
//
//  What this does NOT buy: a caret jump back to a position whose preceding text
//  happens to be an exact prefix of the previous sync, followed by typing the
//  SAME characters (the same letters on the same layout, in the same
//  orientation). Then the letters match and the points are stale. That residual
//  case is why `AuraKeyboardController.syncFromDocument` also drops the trace on
//  a discontinuous document change — but that guard is a heuristic in an
//  untested UIKit file, and this one is arithmetic that a test can pin.
//

import Foundation

/// Where the finger landed for each character of the word currently being
/// typed, plus which character that was.
public struct TapTrace: Equatable {

    /// A tap: the touch-down point in keyboard-view coordinates and the
    /// character the key inserts.
    public struct Entry: Equatable {
        public let x: Double
        public let y: Double
        public let character: Character

        public init(point: TouchDecoder.Point, character: Character) {
            self.x = point.x
            self.y = point.y
            self.character = character
        }

        /// The touch point in the shape `SpatialWordScorer` consumes.
        public var point: TouchDecoder.Point { (x: x, y: y) }
    }

    /// The pathologically-long-word guard the old buffer enforced inline.
    public static let capacity = 64

    public private(set) var entries: [Entry] = []

    public init() {}

    public var count: Int { entries.count }
    public var isEmpty: Bool { entries.isEmpty }

    /// The points alone, in the shape `TapAwareCorrector`/`SpatialWordScorer`
    /// consume.
    public var points: [TouchDecoder.Point] { entries.map(\.point) }

    /// The characters alone, in typing order. `nil` when a character could not
    /// be represented (see `append`).
    public var typedWord: String? {
        guard entries.allSatisfy({ $0.character != "\u{0}" }) else { return nil }
        return String(entries.map(\.character))
    }

    /// Append a tap. A trace that overflows stops describing the word, so it
    /// clears rather than silently keeping the tail of a pathological sequence
    /// (the behaviour the old inline check had).
    public mutating func append(point: TouchDecoder.Point, character: Character?) {
        if entries.count >= Self.capacity { removeAll() }
        // A key with no single character (shift, emoji, page switch) breaks the
        // trace's meaning, so it is recorded as a character that can never spell
        // a word. `typedWord` then returns nil and alignment fails — the
        // fail-safe direction: no spatial scoring, rather than wrong scoring.
        entries.append(Entry(point: point, character: character ?? "\u{0}"))
    }

    public mutating func removeAll() {
        entries.removeAll(keepingCapacity: true)
    }

    /// The last character was deleted, so its tap no longer describes anything
    /// the corrector will commit.
    public mutating func removeLast() {
        guard !entries.isEmpty else { return }
        entries.removeLast()
    }

    /// The characters a tap can record versus the characters that can reach the
    /// document. `insertCharacter` runs the key's text through `typographic`,
    /// which rewrites `'` to `’` on any host with smart quotes on (the default),
    /// so a word typed with an apostrophe is spelled with U+2019 in the document
    /// while the trace still records the key's own U+0027. Without folding the
    /// two, every contraction and possessive would fail alignment and silently
    /// lose spatial scoring.
    ///
    /// Only the two quote forms are folded: they are the only substitution the
    /// insertion path makes, and folding more would start forgiving real
    /// differences between the trace and the word.
    /// Delegates to `TextEditing.folded` so the trace and the commit/revert
    /// guards cannot drift apart: one definition of which substitutions the
    /// insertion path makes.
    static func folded(_ character: Character) -> Character {
        TextEditing.folded(character)
    }

    /// True when this trace describes exactly `word`: same characters, same
    /// order, and no extra taps.
    ///
    /// This is the whole of gh#258's alignment fix. A trace of the right LENGTH
    /// is not evidence of anything; a trace of the right LETTERS is.
    public func describes(word: String) -> Bool {
        guard count == word.count, let typed = typedWord else { return false }
        return typed.map(Self.folded) == word.map(Self.folded)
    }

    /// The points to hand the corrector for `word`, or nil when the trace does
    /// not describe it.
    public func points(describing word: String) -> [TouchDecoder.Point]? {
        describes(word: word) ? points : nil
    }

    /// Identity of the trace for cache keys: the typed characters AND where the
    /// taps landed, at 1 pt resolution.
    ///
    /// The characters alone would not be enough. The same word typed in a
    /// different place — a different region of the keyboard, a different
    /// orientation, a different width — produces different points and therefore
    /// a different spatial score, so a decision derived from one set of points
    /// must not answer for another. Including the coordinates makes the cache
    /// key describe what the decision actually depends on (gh#258).
    public var fingerprint: String {
        guard let typed = typedWord else { return "\u{0}" }
        let coordinates = entries
            .map { "\(Int($0.x.rounded()))x\(Int($0.y.rounded()))" }
            .joined(separator: ",")
        return "\(typed)|\(coordinates)"
    }
}

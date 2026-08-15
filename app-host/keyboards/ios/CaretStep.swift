//
//  CaretStep.swift
//  AuraKeyboard
//
//  Turning "move the caret one character" into the number the proxy wants.
//
//  `adjustTextPosition(byCharacterOffset:)` is named for characters but counts
//  UTF-16 code units, and the two differ for anything outside the Basic
//  Multilingual Plane: a thumbs-up is 2 units, a flag 4, a family emoji 11
//  (stackoverflow.com/questions/47016250, dev.to/cometkim — see
//  docs/research/cursor-navigation.md). Passing the raw step count walks the
//  caret INTO one of those and parks it between two halves of a single glyph.
//  Measuring the adjacent characters is the only way to step over them whole.
//
//  PURE SWIFT — no UIKit, so the arithmetic is tested on Linux.
//

import Foundation

public enum CaretStep {

    /// The UTF-16 offset that steps the caret past `characters` whole
    /// characters, negative to move toward the start.
    ///
    /// Falls back to the raw count when the context runs out: at the edge of
    /// what the host is willing to show there is nothing left to measure, and
    /// the caret is against the end of the document anyway.
    ///
    /// - Parameters:
    ///   - characters: signed step count, positive = toward the end.
    ///   - before: `documentContextBeforeInput`.
    ///   - after: `documentContextAfterInput`.
    public static func utf16Offset(characters: Int, before: String, after: String) -> Int {
        guard characters != 0 else { return 0 }
        if characters > 0 {
            let span = after.prefix(characters)
            return span.count == characters ? span.utf16.count : characters
        }
        let span = before.suffix(-characters)
        return span.count == -characters ? -span.utf16.count : characters
    }
}

//
//  CaretLineMove.swift
//  AuraKeyboard
//
//  Turning "move the caret up one line" into a character offset.
//
//  WHY THIS HAS TO EXIST. A keyboard extension has exactly one primitive for
//  moving the caret — `adjustTextPosition(byCharacterOffset:)` — and Apple's
//  own symbol list for UITextDocumentProxy confirms there is nothing else: five
//  read-only properties and three methods, none of them line- or geometry-aware
//  (developer.apple.com documentation JSON for UITextDocumentProxy, read
//  2026-08-14). The system keyboard moves vertically because it runs in-process
//  with the full UITextInput protocol, which extensions are not given. So up
//  and down have to be *computed* from the surrounding text.
//
//  WHAT A "LINE" MEANS HERE. A line is delimited by a newline. It is NOT a
//  visual line: where the host wraps a long paragraph depends on the width of
//  its text view, its font, and its line-break rules, none of which any
//  third-party keyboard can see. In hard-wrapped text — lists, addresses, code,
//  short chat lines — this is exactly right. In a long wrapped paragraph, one
//  "line" step moves by the whole paragraph. That is a limit of the platform,
//  not a shortcut taken here, and it is why the move is silent when it cannot
//  be computed rather than guessing at a wrap position.
//
//  OFFSETS ARE UTF-16 CODE UNITS. `adjustTextPosition(byCharacterOffset:)`
//  counts UTF-16 units, not Characters: an emoji is two or more. Every count
//  below therefore goes through `.utf16`.
//

import Foundation

public enum CaretLineMove {

    /// The offset that moves the caret `lines` lines (negative = up), keeping
    /// its column, or nil when the surrounding text cannot show where to land.
    ///
    /// Returns nil — meaning "do nothing" — when the target line is not present
    /// in the context given. That happens in a single-line field, at the top or
    /// bottom of the text, and when the host truncated the context short of the
    /// target. Those cases are indistinguishable from inside an extension, so
    /// the safe reading of all three is the same: do not move.
    ///
    /// - Parameters:
    ///   - lines: how many lines to move; negative is up.
    ///   - before: `documentContextBeforeInput`.
    ///   - after: `documentContextAfterInput`.
    public static func offset(lines: Int, before: String, after: String) -> Int? {
        guard lines != 0 else { return nil }

        let text = (before + after).components(separatedBy: "\n")
        let caret = before.utf16.count

        // Where each line begins, in UTF-16 units. "\n" is one unit.
        var starts: [Int] = []
        var running = 0
        for line in text {
            starts.append(running)
            running += line.utf16.count + 1
        }

        guard let current = starts.lastIndex(where: { $0 <= caret }) else { return nil }
        let target = current + lines
        guard target >= 0, target < text.count else { return nil }

        let column = caret - starts[current]
        return starts[target] + landingColumn(in: text[target], nearest: column) - caret
    }

    /// The UTF-16 offset that steps the caret past `steps` whole characters.
    ///
    /// `adjustTextPosition(byCharacterOffset:)` is named for characters but
    /// counts UTF-16 code units, and the two differ for anything outside the
    /// Basic Multilingual Plane: a thumbs-up is 2 units, a flag 4, a family
    /// emoji 11. Passing the raw step count walks the caret INTO one of those
    /// and leaves it between two halves of a single glyph. Measuring the actual
    /// adjacent characters is the only way to step over them whole.
    ///
    /// Falls back to `steps` when the context runs out — at the edge of what
    /// the host will show, a plain character step is the best guess available,
    /// and the caret is about to hit the end of the document anyway.
    public static func utf16Offset(characters steps: Int, before: String, after: String) -> Int {
        guard steps != 0 else { return 0 }
        if steps > 0 {
            let span = after.prefix(steps)
            return span.count == steps ? span.utf16.count : steps
        }
        let span = before.suffix(-steps)
        return span.count == -steps ? -span.utf16.count : steps
    }

    /// The largest column in `line` that is both a real character boundary and
    /// no further right than `column`.
    ///
    /// Clamping alone is not enough. Columns are UTF-16 units and a single
    /// emoji is two of them, so a bare `min(column, length)` can land *between*
    /// the halves of a surrogate pair — a caret position inside one character.
    /// Walking whole Characters can only ever stop on a boundary, and it gives
    /// the shorter-line clamp for free: the walk simply runs out.
    private static func landingColumn(in line: String, nearest column: Int) -> Int {
        var boundary = 0
        for character in line {
            let next = boundary + character.utf16.count
            if next > column { break }
            boundary = next
        }
        return boundary
    }
}

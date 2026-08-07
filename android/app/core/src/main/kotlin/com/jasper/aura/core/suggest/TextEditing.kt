package com.jasper.aura.core.suggest

/**
 * The arithmetic behind "replace the word the cursor is sitting in". Port of the iOS `TextEditing`
 * enum in `Autocorrect.swift`. Pure — no `InputConnection`, so it is testable without a device.
 */
object TextEditing {

    /** Characters that end a word for suggestion purposes. */
    fun isWordBoundary(character: Char): Boolean =
        !(character.isLetter() || character.isDigit() || character == '\'' || character == '-')

    /** The partial word immediately before the cursor. Empty when the cursor sits after a boundary. */
    fun currentWord(before: String): String {
        val characters = ArrayList<Char>()
        for (character in before.reversed()) {
            if (isWordBoundary(character)) break
            characters.add(character)
            if (characters.size > 64) break // pathological input guard
        }
        return characters.reversed().joinToString("")
    }

    data class ReplacementPlan(val deleteCount: Int, val insert: String)

    /** How many backspaces and what text to insert, to swap the current word for [replacement]. */
    fun replacementPlan(precedingText: String, replacement: String): ReplacementPlan {
        val word = currentWord(precedingText)
        return ReplacementPlan(deleteCount = word.length, insert = replacement)
    }

    /** True when the character just typed should commit an autocorrection. */
    fun commitsAutocorrection(character: Char): Boolean =
        character == ' ' || character == '\n' || character == '.' || character == ',' ||
            character == '!' || character == '?' || character == ';' || character == ':'
}

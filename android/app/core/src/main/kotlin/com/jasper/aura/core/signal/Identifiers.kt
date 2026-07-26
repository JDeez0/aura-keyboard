package com.jasper.aura.core.signal

/**
 * The constrained identifier types. Port of `Shared/AuraSignalKit/Identifiers.swift`.
 *
 * Every one of these is a value class over a `String` whose *charset is capped*. That is not
 * tidiness: an unconstrained `String` field on a type that gets persisted is a channel through
 * which typed text can reach the store, and `docs/audits/privacy-security-audit.md` CI-1c bans
 * `String` from the boundary schema outright for that reason.
 *
 * [RuleId] is the one exception the schema allows, and it is allowed *because* it is validated:
 * a slug of `[a-z0-9-]` capped at 64 characters cannot smuggle prose.
 */

/** Thrown when a value cannot be represented. Carries the *field name* only, never the value. */
class IdentifierValidationException(val field: String) :
    IllegalArgumentException("invalid value for field")

/**
 * A rule's stable identifier.
 *
 * Generated, not derived from the rule's name. A slug of the user's own words ("late-night-
 * replies-to-sam") would put user-authored text into every signal record, which is precisely the
 * leak the constrained charset is supposed to prevent.
 */
@JvmInline
value class RuleId private constructor(val raw: String) {

    override fun toString(): String = raw

    companion object {
        private const val MAX_LENGTH = 64
        private val allowed: Set<Char> =
            (('a'..'z') + ('0'..'9') + '-').toSet()

        fun validating(raw: String): RuleId {
            if (raw.isEmpty() || raw.length > MAX_LENGTH) throw IdentifierValidationException("ruleId")
            if (raw.any { it !in allowed }) throw IdentifierValidationException("ruleId")
            return RuleId(raw)
        }

        /**
         * A fresh, opaque identifier.
         *
         * `java.util.UUID.randomUUID()` is `SecureRandom`-backed on Android. The dashes are in
         * the allowed charset, so the string form validates unchanged.
         */
        fun generate(): RuleId = RuleId(java.util.UUID.randomUUID().toString())

        /** For tests and fixtures only. */
        fun unsafe(raw: String): RuleId = validating(raw)
    }
}

/**
 * A user-authored string: a rule name, a trigger description, a block-screen message.
 *
 * ## Why this exists as a type rather than being a plain `String`
 *
 * These are the only user text Aura stores, and `docs/audits/threat-model.md` rates rule/goal
 * text as an **Extreme**-sensitivity asset (A3) — "when I'm arguing with my brother" is a
 * disclosure about a relationship. The type exists so that:
 *
 *  * a grep for `UserAuthoredText` finds every place that text can be, and
 *  * [redactedForDiagnostics] gives the only representation that may appear anywhere near a
 *    log line, a crash report, or a support export.
 *
 * It does **not** protect the value at rest. That is the store's job (see the backup exclusion
 * in `:app`'s manifest).
 */
@JvmInline
value class UserAuthoredText(val raw: String) {

    val isBlank: Boolean get() = raw.isBlank()

    /**
     * A length class and nothing else.
     *
     * There is no `toString()` override that returns [raw] on purpose: Kotlin's string templates
     * call `toString()`, and a `value class` wrapping a `String` would otherwise print the text
     * the moment anyone wrote `"rule=$name"`. This returns the safe form instead, so the
     * accidental-interpolation path is safe by default and reading [raw] has to be deliberate.
     */
    override fun toString(): String = redactedForDiagnostics

    val redactedForDiagnostics: String
        get() = when {
            raw.isEmpty() -> "<empty>"
            raw.length < 32 -> "<text:short>"
            raw.length < 256 -> "<text:medium>"
            else -> "<text:long>"
        }

    companion object {
        /** Rule names and messages are UI strings; anything longer is a paste, not a name. */
        const val MAX_LENGTH: Int = 500

        fun truncating(raw: String): UserAuthoredText = UserAuthoredText(raw.take(MAX_LENGTH))
    }
}

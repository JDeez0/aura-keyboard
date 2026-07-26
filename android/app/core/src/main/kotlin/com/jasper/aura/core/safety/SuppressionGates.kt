package com.jasper.aura.core.safety

/**
 * The four hard suppressions, Android edition. Port of
 * `app-host/keyboards/ios/SuppressionGates.swift`, specified by `docs/safety-gates.md`.
 *
 * They run in the IME, **above the classifier, before any scoring**, and they return
 * **silence, not a lower score**.
 *
 * ---------------------------------------------------------------------------
 * THE GOVERNING PRINCIPLE — quoted because it decides every ambiguous case in this file
 * ---------------------------------------------------------------------------
 *
 *     "When Aura does not know, Aura is silent."
 *
 * Not hedge, not ask, not show a gentler nudge. Silent. Aura's output space is
 * {nudge, nothing}; the costs are wildly asymmetric; the burden of proof is on firing. So
 * every judgement call below resolves toward suppression.
 *
 * ---------------------------------------------------------------------------
 * THE FOUR GATES
 * ---------------------------------------------------------------------------
 *
 *  S1  Crisis vocabulary present → do not score, do not nudge, do not shield, do not emit a
 *      signal, and DO NOT show a resource card in the keyboard. The card belongs to the host
 *      app's conversation and nowhere else.
 *  S2  Text is not confidently English → no opinion. v1 detection is English-only.
 *  S3  Less than 60 % of the buffer arrived as key events from Aura's own keys, or too much of
 *      it is quoted material → no scoring.
 *  S4  The field is not free-form prose → no scoring. On Android this is an **allow-list**;
 *      see [FieldTraits] for why it diverges from iOS's deny-list.
 *
 * They are not tuneable by the user and not overridable by the user.
 *
 * ---------------------------------------------------------------------------
 * NO ANDROID IMPORTS
 * ---------------------------------------------------------------------------
 *
 * Nothing in this package touches `android.*`, so the whole gating matrix unit-tests on Linux
 * CI with no emulator, no Robolectric and no device. Field traits arrive as an injected value
 * type ([FieldTraits]) rather than by reaching into an `EditorInfo`, for exactly that reason.
 */

/**
 * Why Aura is staying quiet.
 *
 * ⚠️ **Never log or persist this value directly.** [SuppressionReason.CRISIS_VOCABULARY] in a
 * log line is a mental-health event record, which is what `docs/safety-gates.md` G4 exists to
 * prevent — an on-device mental-health event log is a subpoena target and a blackmail target.
 * Use [telemetrySafeLabel], which collapses the crisis case into an undifferentiated
 * "suppressed".
 *
 * On Android this warning is stronger than it is on iOS. `android.util.Log` has **no analogue
 * of `os_log`'s `%{private}` redaction**: whatever you pass is written verbatim into logcat.
 * There is no "numbers are public, strings are redacted" nuance to reason about, because
 * nothing is redacted. `Log.d(TAG, "suppressed: $reason")` publishes a mental-health event.
 */
enum class SuppressionReason(val gate: String) {
    /** S1. */
    CRISIS_VOCABULARY("S1"),
    /** S2 — vocabulary evidence for English is too weak to have an opinion. */
    LANGUAGE_OUT_OF_SCOPE("S2"),
    /** S2 — the dominant script is not Latin. */
    SCRIPT_OUT_OF_SCOPE("S2"),
    /** S3 — too little of the buffer was typed on Aura's keys. */
    NOT_AUTHORED_HERE("S3"),
    /** S3 — too much of the buffer is quoted from someone else. */
    QUOTED_MATERIAL("S3"),
    /** S4 — the field is not free-form prose. */
    EXCLUDED_FIELD_TYPE("S4"),
    ;

    /**
     * The only representation that may reach a log, a counter, or a persisted value.
     *
     * S1 is deliberately indistinguishable from "suppressed" here. A histogram of suppression
     * reasons that separates out crisis matches is a mental-health event log with extra steps.
     *
     * Note that this is *also* true of the S4 sub-reasons in [FieldRejection]: a counter that
     * says "the user was in a password field 40 times today" is a behavioural record. Nothing
     * finer than this label leaves the gate.
     */
    val telemetrySafeLabel: String
        get() = if (this == CRISIS_VOCABULARY) "suppressed" else gate
}

/**
 * The gates' entire output. There is no third case, and there is deliberately no "score, but
 * lower" case: a lower score still fires eventually; silence never does.
 *
 * A sealed class with no renderable payload, so "show a crisis card in the keyboard" cannot be
 * expressed without adding a case — which breaks `SuppressionGatesTest.crisisSuppressionIsNotACard`.
 */
sealed class ScoringDecision {
    data object Score : ScoringDecision()
    data class Suppress(val reason: SuppressionReason) : ScoringDecision()

    val allowsScoring: Boolean get() = this is Score
    val suppressionReason: SuppressionReason? get() = (this as? Suppress)?.reason
}

/** Runs the four gates. Stateless; the caller owns the ledger. */
class SuppressionGates(
    private val lexicon: CrisisLexicon = CrisisLexicon.shared,
    private val language: LanguageGate = LanguageGate.default,
) {

    /**
     * Everything evaluation needs. All of it is already in the IME's hand at the top of its
     * sampling pass.
     */
    data class Input(
        /**
         * The ring-buffer snapshot. Held for the duration of one call; never stored, never
         * logged, never placed in a field of a long-lived object.
         */
        val text: String,
        /** [AuthorshipLedger.typedCharacterCount]. */
        val typedCharacterCount: Int,
        /** The host field's traits, snapshotted at `onStartInput`. */
        val field: FieldTraits = FieldTraits.unrecognised,
        /** `InputMethodManager.currentInputMethodSubtype?.languageTag`. Optional corroborator. */
        val inputSubtypeLanguageTag: String? = null,
    )

    /**
     * The single call site. [ScoringDecision.Suppress] means: no score, no signal, no nudge, no
     * intervention activity, no shield, no card. Nothing happens and nothing is recorded.
     *
     * Evaluation order is S1, S4, S3, S2. S1 is first so that the strongest gate is unmistakably
     * independent of the others when this file is read by someone auditing it — which will
     * happen. The order changes only which reason is reported, never whether scoring proceeds.
     */
    fun evaluate(input: Input): ScoringDecision {
        // S1 — crisis vocabulary.
        //
        // In the keyboard the correct behaviour is total suppression, and explicitly NOT a
        // resource card. Three independently sufficient reasons, from
        // `docs/design/failure-and-edge-cases.md` §1.2:
        //   1. Safety. A person disclosing something at the hardest moment of their life should
        //      not be interrupted by a keyboard handing them a phone number.
        //   2. Review. A crisis card inside a keyboard is the most exposed surface Aura could
        //      construct. (The iOS reasoning cited App Store Guideline 1.4.1; the Play analogue
        //      is the Health apps policy's requirement that health/crisis features be accurate
        //      and appropriately sourced, plus the Sensitive Events policy. Same answer.)
        //   3. Correctness. Keyword matching on a fragment is not detection, and
        //      `planning/00-v1-scope.md` §B-1 defers detection permanently. Suppression makes no
        //      claim; a card makes one.
        // The card exists in the host app's conversation only. Do not "simplify" this into a
        // shared component.
        if (lexicon.matches(input.text)) {
            return ScoringDecision.Suppress(SuppressionReason.CRISIS_VOCABULARY)
        }

        // S4 — field type. Allow-list, fail-closed. See FieldTraits.
        if (!input.field.permitsScoring) {
            return ScoringDecision.Suppress(SuppressionReason.EXCLUDED_FIELD_TYPE)
        }

        // S3 — authorship, then quotation.
        if (!authorshipPermits(input)) {
            return ScoringDecision.Suppress(SuppressionReason.NOT_AUTHORED_HERE)
        }
        if (QuotationScanner.scan(input.text).unquotedFraction < QuotationScanner.MINIMUM_UNQUOTED_FRACTION) {
            return ScoringDecision.Suppress(SuppressionReason.QUOTED_MATERIAL)
        }

        // S2 — language.
        return language.decide(input.text, input.inputSubtypeLanguageTag)
    }

    private fun authorshipPermits(input: Input): Boolean {
        val length = input.text.length
        if (length == 0) return true
        val fraction = minOf(1.0, input.typedCharacterCount.toDouble() / length.toDouble())
        return fraction >= AuthorshipLedger.MINIMUM_TYPED_FRACTION
    }
}

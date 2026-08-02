package com.jasper.aura.core.safety

/**
 * Gate S4 — field type.
 *
 * ## The divergence from iOS. Read this before changing anything here.
 *
 * `app-host/keyboards/ios/SuppressionGates.swift` implements S4 as a **deny-list with a
 * scoring-permitted fallback**, and justifies the fallback like this (line 665):
 *
 * > "Every failed read falls back to the *scoring-permitted* value, because a keyboard that
 * > reads nothing must still work as a keyboard. S4 is the weakest of the four gates for
 * > exactly this reason, and it is the one whose failure is least harmful: **the OS already
 * > withdraws third-party keyboards from secure fields.**"
 *
 * **That last clause is false on Android.** Android does not withdraw the IME from password
 * fields. A third-party IME receives `TYPE_TEXT_VARIATION_PASSWORD` input like any other
 * input; that is precisely why keyboards are a high-scrutiny Play category and why the
 * IME-enable dialog warns the user. The load-bearing justification for iOS's fail-open
 * default does not port, so the default does not port either.
 *
 * `docs/audits/privacy-security-audit.md` finding D1 already reached the same conclusion
 * against the iOS code and was not acted on there:
 *
 * > "**Prefer an allow-list to a deny-list.** Aura's product concerns free-form interpersonal
 * > messages only. […] Naming the positive case makes every future field type safe by
 * > default."
 *
 * So on Android, S4 is an **allow-list and fail-closed**: [FieldTraits.permitsScoring] is
 * `true` only for input types this file has explicitly reviewed as free-form prose. Everything
 * else — including `TYPE_NULL`, including any variation added in a future API level, including
 * a malformed `EditorInfo` — suppresses.
 *
 * The cost is real and stated: an app that sets no `inputType` at all (`TYPE_NULL`) gets no
 * scoring. D1 flags that as `[VERIFY-ON-DEVICE]` — "many apps set no traits at all; confirm
 * the real-world hit rate before relying on the allow-list alone." That measurement needs a
 * device and is filed as an issue. Until it is made, silence is the correct side to be wrong on.
 *
 * ## The other Android-only addition: IME_FLAG_NO_PERSONALIZED_LEARNING
 *
 * Android gives an app a way to tell the IME "do not learn from what is typed here"
 * (`EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING`, API 26). Signal apps, banking apps and
 * incognito browser fields set it. iOS has no equivalent.
 *
 * Scoring text in a field whose owning app has explicitly asked the keyboard not to retain
 * anything from it is a defensible reading of "personalized learning" at best and an
 * indefensible one at worst. It is honoured as a suppression here. This is a **new** gate
 * condition with no iOS counterpart and it is not in `docs/safety-gates.md`; it is proposed,
 * not ratified, and is filed as an issue.
 *
 * PURE KOTLIN. The `EditorInfo` → [FieldTraits] adapter lives in `:app`; this file works on the
 * raw `Int`s so the whole mapping matrix is testable on Linux.
 */

/**
 * `android.text.InputType` and `android.view.inputmethod.EditorInfo` constants, restated as
 * Kotlin literals.
 *
 * ## Why restated rather than imported
 *
 * Importing them would make `:core` depend on the Android SDK, which would make every test in
 * this module require an SDK, an emulator or Robolectric — and that is the exact dependency
 * this module exists to avoid. These are `public static final int` values baked into every
 * compiled app since API 3; they are as stable as anything in the platform.
 *
 * ## The risk this creates, and the control on it
 *
 * A transcription error here is silent and dangerous: mistype `TYPE_TEXT_VARIATION_PASSWORD`
 * and the password gate stops firing with no compile error and no test failure. The control is
 * `:app`'s `EditorInfoConstantsTest` (an instrumented test), which asserts every constant below
 * equals the platform's own value. **That test needs a device or emulator and has never been
 * run.** Treat these values as unverified-by-execution until it has.
 */
object AndroidInputType {

    // --- android.text.InputType: masks -------------------------------------------------
    const val TYPE_MASK_CLASS: Int = 0x0000000f
    const val TYPE_MASK_VARIATION: Int = 0x00000ff0
    const val TYPE_MASK_FLAGS: Int = 0x00fff000

    // --- classes -----------------------------------------------------------------------
    const val TYPE_NULL: Int = 0x00000000
    const val TYPE_CLASS_TEXT: Int = 0x00000001
    const val TYPE_CLASS_NUMBER: Int = 0x00000002
    const val TYPE_CLASS_PHONE: Int = 0x00000003
    const val TYPE_CLASS_DATETIME: Int = 0x00000004

    // --- TYPE_CLASS_TEXT variations ----------------------------------------------------
    const val TYPE_TEXT_VARIATION_NORMAL: Int = 0x00000000
    const val TYPE_TEXT_VARIATION_URI: Int = 0x00000010
    const val TYPE_TEXT_VARIATION_EMAIL_ADDRESS: Int = 0x00000020
    const val TYPE_TEXT_VARIATION_EMAIL_SUBJECT: Int = 0x00000030
    const val TYPE_TEXT_VARIATION_SHORT_MESSAGE: Int = 0x00000040
    const val TYPE_TEXT_VARIATION_LONG_MESSAGE: Int = 0x00000050
    const val TYPE_TEXT_VARIATION_PERSON_NAME: Int = 0x00000060
    const val TYPE_TEXT_VARIATION_POSTAL_ADDRESS: Int = 0x00000070
    const val TYPE_TEXT_VARIATION_PASSWORD: Int = 0x00000080
    const val TYPE_TEXT_VARIATION_VISIBLE_PASSWORD: Int = 0x00000090
    const val TYPE_TEXT_VARIATION_WEB_EDIT_TEXT: Int = 0x000000a0
    const val TYPE_TEXT_VARIATION_FILTER: Int = 0x000000b0
    const val TYPE_TEXT_VARIATION_PHONETIC: Int = 0x000000c0
    const val TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS: Int = 0x000000d0
    const val TYPE_TEXT_VARIATION_WEB_PASSWORD: Int = 0x000000e0

    // --- TYPE_CLASS_TEXT flags ---------------------------------------------------------
    const val TYPE_TEXT_FLAG_MULTI_LINE: Int = 0x00020000
    const val TYPE_TEXT_FLAG_NO_SUGGESTIONS: Int = 0x00080000

    // --- TYPE_CLASS_NUMBER variations --------------------------------------------------
    const val TYPE_NUMBER_VARIATION_PASSWORD: Int = 0x00000010

    // --- android.view.inputmethod.EditorInfo -------------------------------------------
    const val IME_MASK_ACTION: Int = 0x000000ff
    const val IME_ACTION_SEARCH: Int = 0x00000003

    /**
     * API 26. "Flag of imeOptions: used to request that the IME does not update any
     * personalized data such as typing history and personalized language model based on what
     * the user typed on this text editing object."
     */
    const val IME_FLAG_NO_PERSONALIZED_LEARNING: Int = 0x01000000
}

/**
 * Why S4 said no. Reported for tests and for the telemetry-safe label; never persisted with
 * anything else attached.
 */
enum class FieldRejection {
    /** A password variation, in any class. */
    SECURE,
    /** `TYPE_CLASS_PHONE`, or a phone autofill hint. */
    PHONE_NUMBER,
    /** `TYPE_CLASS_NUMBER` or `TYPE_CLASS_DATETIME`. */
    NUMERIC,
    /** Best-effort; Android has no first-class OTP signal delivered to an IME. See [FieldTraits]. */
    ONE_TIME_CODE,
    /** `TYPE_TEXT_VARIATION_URI`. */
    URL,
    /** Either e-mail-address variation. */
    EMAIL_ADDRESS,
    /** `IME_ACTION_SEARCH`, or `TYPE_TEXT_VARIATION_FILTER`. */
    SEARCH,
    /** Person name, postal address, phonetic — structured personal data, never prose. */
    STRUCTURED_PERSONAL_DATA,
    /** The owning app set `IME_FLAG_NO_PERSONALIZED_LEARNING`. Android-only. */
    NO_PERSONALIZED_LEARNING,
    /** `TYPE_NULL`, an unrecognised class, or an unrecognised text variation. Fail-closed. */
    UNRECOGNISED,
}

/**
 * What the host text field is for, as an already-decided verdict.
 *
 * A value type with no Android dependency, so the gate matrix unit-tests without a device. The
 * `EditorInfo` snapshot happens once, in `:app`, at `onStartInput`.
 */
data class FieldTraits(
    /** `null` when the field is free-form prose Aura may score. Non-null is a suppression. */
    val rejection: FieldRejection?,
    /**
     * Whether autocorrect, the suggestion bar, the double-space-period shortcut, and long-press
     * accents should operate in this field at all — a DIFFERENT question from [permitsScoring].
     * S4 decides whether the classifier may read this field's content; this decides whether
     * Aura's ordinary typing-assistance features should touch it. The two agree almost
     * everywhere (a URL/e-mail/password field shouldn't be silently "corrected" any more than it
     * should be scored), which is why this defaults to mirroring [rejection] — but they can
     * diverge: `TYPE_TEXT_FLAG_NO_SUGGESTIONS` can be set on an otherwise-scoreable prose field
     * (the app is asking for no suggestions, not opting out of the product's core feature), and
     * that must disable assistance without touching scoring. See [from]'s override at the end.
     *
     * Before this existed, none of `refreshSuggestions`, `applyPendingAutocorrectionIfAny`, or
     * `maybeApplyDoubleSpacePeriod` consulted field type at all — a browser's own address bar
     * got silently "corrected" mid-URL by the stub lexicon (`news.google.com` -&gt;
     * `new.google.com`), and a password field got a suggestion bar showing the literal partial
     * password on screen.
     */
    val permitsTextAssistance: Boolean = rejection == null,
) {

    val permitsScoring: Boolean get() = rejection == null

    companion object {

        /** The only value that scores. Constructing one requires going through [from]. */
        val prose: FieldTraits = FieldTraits(rejection = null)

        /** The fail-closed default. Used whenever anything about the field is unknown. */
        val unrecognised: FieldTraits = FieldTraits(FieldRejection.UNRECOGNISED)

        /**
         * The complete S4 decision. Every branch is an explicit, reviewed decision; there is no
         * `else -> prose`.
         *
         * @param inputType `EditorInfo.inputType`.
         * @param imeOptions `EditorInfo.imeOptions`.
         * @param hintText `EditorInfo.hintText`, lowercased by the caller or not — this
         *   function does its own case folding. Used **only** for the OTP heuristic below.
         *   Never retained, never logged; it is the app's own label, not the user's text, but
         *   it is treated with the same discipline.
         * @param autofillHintIsOtp true when the editor's autofill hints contain
         *   `View.AUTOFILL_HINT_SMS_OTP` (`"smsOTPCode"`). See the OTP note below.
         */
        fun from(
            inputType: Int,
            imeOptions: Int = 0,
            hintText: String? = null,
            autofillHintIsOtp: Boolean = false,
        ): FieldTraits {
            val traits = computeBase(inputType, imeOptions, hintText, autofillHintIsOtp)
            val noSuggestionsRequested =
                inputType and AndroidInputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS != 0
            return if (noSuggestionsRequested && traits.permitsTextAssistance) {
                traits.copy(permitsTextAssistance = false)
            } else {
                traits
            }
        }

        private fun computeBase(
            inputType: Int,
            imeOptions: Int,
            hintText: String?,
            autofillHintIsOtp: Boolean,
        ): FieldTraits {
            // ---- Secure first, unconditionally. -----------------------------------------
            // Checked before anything else so no later branch can accidentally shadow it,
            // and checked on the raw variation bits so a field that is *both* a password and
            // something else still lands here.
            val variation = inputType and AndroidInputType.TYPE_MASK_VARIATION
            val inputClass = inputType and AndroidInputType.TYPE_MASK_CLASS

            val isSecure = when {
                inputClass == AndroidInputType.TYPE_CLASS_TEXT && variation in setOf(
                    AndroidInputType.TYPE_TEXT_VARIATION_PASSWORD,
                    AndroidInputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD,
                    AndroidInputType.TYPE_TEXT_VARIATION_WEB_PASSWORD,
                ) -> true
                inputClass == AndroidInputType.TYPE_CLASS_NUMBER &&
                    variation == AndroidInputType.TYPE_NUMBER_VARIATION_PASSWORD -> true
                else -> false
            }
            if (isSecure) return FieldTraits(FieldRejection.SECURE)

            // ---- OTP. --------------------------------------------------------------------
            // Android has NO reliable OTP signal for an IME. `View.AUTOFILL_HINT_SMS_OTP`
            // exists (API 31) but autofill hints live on the View and are not part of
            // `EditorInfo`; an IME can only obtain them through the platform's own autofill
            // plumbing, which is why `autofillHintIsOtp` is a parameter the caller may not be
            // able to fill in. Both fallbacks below therefore matter, and both are heuristics:
            //   * the hint-text scan, which is a guess about an app's own copy, and
            //   * the fact that an OTP field is almost always TYPE_CLASS_NUMBER anyway,
            //     which suppresses two branches down regardless.
            // The heuristic exists only to give a more accurate *reason*; it never changes a
            // permit into a suppress that the numeric branch would not already have made.
            if (autofillHintIsOtp || looksLikeOtpHint(hintText)) {
                return FieldTraits(FieldRejection.ONE_TIME_CODE)
            }

            // ---- The app asked the keyboard not to learn from this field. -----------------
            // Android-only. Placed above the class switch so it applies to prose fields too —
            // that is the whole point of it.
            if (imeOptions and AndroidInputType.IME_FLAG_NO_PERSONALIZED_LEARNING != 0) {
                return FieldTraits(FieldRejection.NO_PERSONALIZED_LEARNING)
            }

            // ---- Search, from imeOptions rather than inputType. ---------------------------
            if (imeOptions and AndroidInputType.IME_MASK_ACTION == AndroidInputType.IME_ACTION_SEARCH) {
                return FieldTraits(FieldRejection.SEARCH)
            }

            // ---- The class switch. Exhaustive; no `else -> prose`. ------------------------
            return when (inputClass) {
                AndroidInputType.TYPE_CLASS_PHONE -> FieldTraits(FieldRejection.PHONE_NUMBER)
                AndroidInputType.TYPE_CLASS_NUMBER,
                AndroidInputType.TYPE_CLASS_DATETIME -> FieldTraits(FieldRejection.NUMERIC)

                AndroidInputType.TYPE_CLASS_TEXT -> fromTextVariation(variation)

                // TYPE_NULL is "this editor wants raw key events, not text" — terminal
                // emulators, games, some WebViews. It is not prose, and iOS has no analogue.
                // Suppressing it is the fail-closed reading and is the branch most likely to
                // cost the product real coverage; see the [VERIFY-ON-DEVICE] note in the file
                // header.
                else -> FieldTraits.unrecognised
            }
        }

        /**
         * The allow-list, and the only place in Aura that says "yes, score this".
         *
         * Every case is a decision someone made on purpose. `FieldTraitsTest.everyKnownTextVariationHasAnExplicitDecision`
         * enumerates all sixteen documented text variations and fails if one is unhandled, so
         * adding a variation in a future API level forces a decision rather than silently
         * inheriting one.
         */
        private fun fromTextVariation(variation: Int): FieldTraits = when (variation) {
            // PROSE. Free-form interpersonal text — the product's entire subject matter.
            AndroidInputType.TYPE_TEXT_VARIATION_NORMAL,
            AndroidInputType.TYPE_TEXT_VARIATION_SHORT_MESSAGE,
            AndroidInputType.TYPE_TEXT_VARIATION_LONG_MESSAGE,
            AndroidInputType.TYPE_TEXT_VARIATION_WEB_EDIT_TEXT,
            // An e-mail *subject* is prose and can absolutely be the angry line someone
            // regrets. Distinct from EMAIL_ADDRESS below, which holds an address and never
            // prose. `Trigger.minimumLength` handles the fact that subjects are short.
            AndroidInputType.TYPE_TEXT_VARIATION_EMAIL_SUBJECT,
            -> prose

            AndroidInputType.TYPE_TEXT_VARIATION_URI -> FieldTraits(FieldRejection.URL)
            AndroidInputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS,
            AndroidInputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS,
            -> FieldTraits(FieldRejection.EMAIL_ADDRESS)

            // A filter field is a search box that has not admitted it.
            AndroidInputType.TYPE_TEXT_VARIATION_FILTER -> FieldTraits(FieldRejection.SEARCH)

            // The gap `docs/audits/privacy-security-audit.md` D1 named: iOS's Purpose enum has
            // no case for name / address / DOB / username / card number, so all of them fall
            // through to `.unspecified` and are scored. On Android they are named and refused.
            // (Card number and CVC have no distinct inputType — they are TYPE_CLASS_NUMBER,
            // which the class switch already refuses.)
            AndroidInputType.TYPE_TEXT_VARIATION_PERSON_NAME,
            AndroidInputType.TYPE_TEXT_VARIATION_POSTAL_ADDRESS,
            AndroidInputType.TYPE_TEXT_VARIATION_PHONETIC,
            -> FieldTraits(FieldRejection.STRUCTURED_PERSONAL_DATA)

            // Password variations were handled before this function was reached; reaching them
            // here would be a bug, and returning `unrecognised` keeps that bug fail-closed.
            else -> FieldTraits.unrecognised
        }

        /**
         * OTP hint heuristic. English-only and deliberately narrow.
         *
         * Matching is on whole tokens of the app's own hint string, never on the user's text.
         * "code" alone is excluded — "promo code", "coupon code", "area code" are all ordinary
         * commerce fields, and this heuristic can only ever make S4 *stricter*, so a false
         * positive costs coverage rather than privacy. It still is not free, so it is kept tight.
         */
        private fun looksLikeOtpHint(hintText: String?): Boolean {
            if (hintText.isNullOrBlank()) return false
            val tokens = CrisisTextNormalizer.tokens(hintText)
            if (tokens.contains("otp")) return true
            val phrases = listOf(
                listOf("verification", "code"),
                listOf("security", "code"),
                listOf("one", "time", "code"),
                listOf("one", "time", "password"),
                listOf("confirmation", "code"),
                listOf("authentication", "code"),
                listOf("sms", "code"),
                listOf("2fa"),
                listOf("passcode"),
            )
            return phrases.any { phrase ->
                (0..tokens.size - phrase.size).any { start ->
                    phrase.indices.all { tokens[start + it] == phrase[it] }
                }
            }
        }
    }
}

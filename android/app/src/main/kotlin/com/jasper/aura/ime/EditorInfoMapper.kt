package com.jasper.aura.ime

import android.text.InputType
import android.view.inputmethod.EditorInfo
import com.jasper.aura.core.safety.AndroidInputType
import com.jasper.aura.core.safety.FieldTraits

/**
 * `EditorInfo` → [FieldTraits]. The entire Android-specific surface of gate S4, and deliberately
 * the only thing in this file.
 *
 * ⚠️ NOT COMPILED. NOT RUN.
 *
 * ## Why this is four lines of real work and a page of comment
 *
 * The decision matrix lives in `:core`, where it is tested against 15 documented input-type
 * variations without a device. This file's only job is to hand the raw `Int`s across, plus the
 * two signals that are not on `EditorInfo.inputType`. Keeping it this thin is what makes the gate
 * testable at all.
 *
 * ## The OTP problem, stated honestly
 *
 * Android has no reliable "this is a one-time-code field" signal for an IME.
 * `View.AUTOFILL_HINT_SMS_OTP` (`"smsOTPCode"`, API 31) exists, but autofill hints live on the
 * `View` and are not carried on `EditorInfo`. An IME participating in autofill can see them
 * through the inline-suggestion path — which Aura deliberately does not implement, because being
 * in the autofill path means being in the password and OTP path, which is the traffic S4 exists
 * to refuse.
 *
 * So [autofillHintIsOtp] is always `false` today. What actually protects OTP fields is that they
 * are almost always `TYPE_CLASS_NUMBER` (refused) or a password variation (refused), plus the
 * hint-text heuristic in `:core`. That is adequate but it is not a guarantee, and it should be
 * measured on real apps rather than assumed. Filed as an issue.
 *
 * ## `EditorInfo.hintText`
 *
 * The app's own placeholder copy, not the user's text. It is passed for the OTP heuristic only,
 * is never stored, and is never logged. It is treated with the same discipline as user text
 * anyway: an app is free to put anything in a hint, including, in principle, a previous value.
 */
object EditorInfoMapper {

    fun traits(info: EditorInfo?): FieldTraits {
        // A null EditorInfo means Aura knows nothing about the field. Fail closed.
        if (info == null) return FieldTraits.unrecognised

        return FieldTraits.from(
            inputType = info.inputType,
            imeOptions = info.imeOptions,
            hintText = info.hintText?.toString(),
            autofillHintIsOtp = false, // see the class header
        )
    }

    /**
     * Asserts the constants transcribed into `:core` against the platform's own values.
     *
     * ⚠️ **This is the check `:core`'s unit tests structurally cannot do**, because `:core` has no
     * Android SDK to compare against. A transcription error in [AndroidInputType] is silent: the
     * password gate would simply stop firing, with no compile error and no failing unit test.
     *
     * It is a plain function rather than a test because there is no instrumented test suite yet.
     * **TODO — MOVE THIS INTO `androidTest` AND MAKE IT A REAL TEST.** Blocker: no device or
     * emulator in this environment; the suite does not exist. Until then, [AuraApplication] calls
     * it in debug builds so that a mismatch at least crashes loudly on a developer's phone rather
     * than shipping.
     */
    fun assertTranscribedConstantsMatchPlatform() {
        val mismatches = buildList {
            fun check(name: String, transcribed: Int, platform: Int) {
                if (transcribed != platform) add(name)
            }
            check("TYPE_MASK_CLASS", AndroidInputType.TYPE_MASK_CLASS, InputType.TYPE_MASK_CLASS)
            check("TYPE_MASK_VARIATION", AndroidInputType.TYPE_MASK_VARIATION, InputType.TYPE_MASK_VARIATION)
            check("TYPE_MASK_FLAGS", AndroidInputType.TYPE_MASK_FLAGS, InputType.TYPE_MASK_FLAGS)
            check("TYPE_NULL", AndroidInputType.TYPE_NULL, InputType.TYPE_NULL)
            check("TYPE_CLASS_TEXT", AndroidInputType.TYPE_CLASS_TEXT, InputType.TYPE_CLASS_TEXT)
            check("TYPE_CLASS_NUMBER", AndroidInputType.TYPE_CLASS_NUMBER, InputType.TYPE_CLASS_NUMBER)
            check("TYPE_CLASS_PHONE", AndroidInputType.TYPE_CLASS_PHONE, InputType.TYPE_CLASS_PHONE)
            check("TYPE_CLASS_DATETIME", AndroidInputType.TYPE_CLASS_DATETIME, InputType.TYPE_CLASS_DATETIME)
            check("VARIATION_NORMAL", AndroidInputType.TYPE_TEXT_VARIATION_NORMAL, InputType.TYPE_TEXT_VARIATION_NORMAL)
            check("VARIATION_URI", AndroidInputType.TYPE_TEXT_VARIATION_URI, InputType.TYPE_TEXT_VARIATION_URI)
            check("VARIATION_EMAIL", AndroidInputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS, InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS)
            check("VARIATION_EMAIL_SUBJECT", AndroidInputType.TYPE_TEXT_VARIATION_EMAIL_SUBJECT, InputType.TYPE_TEXT_VARIATION_EMAIL_SUBJECT)
            check("VARIATION_SHORT_MESSAGE", AndroidInputType.TYPE_TEXT_VARIATION_SHORT_MESSAGE, InputType.TYPE_TEXT_VARIATION_SHORT_MESSAGE)
            check("VARIATION_LONG_MESSAGE", AndroidInputType.TYPE_TEXT_VARIATION_LONG_MESSAGE, InputType.TYPE_TEXT_VARIATION_LONG_MESSAGE)
            check("VARIATION_PERSON_NAME", AndroidInputType.TYPE_TEXT_VARIATION_PERSON_NAME, InputType.TYPE_TEXT_VARIATION_PERSON_NAME)
            check("VARIATION_POSTAL_ADDRESS", AndroidInputType.TYPE_TEXT_VARIATION_POSTAL_ADDRESS, InputType.TYPE_TEXT_VARIATION_POSTAL_ADDRESS)
            check("VARIATION_PASSWORD", AndroidInputType.TYPE_TEXT_VARIATION_PASSWORD, InputType.TYPE_TEXT_VARIATION_PASSWORD)
            check("VARIATION_VISIBLE_PASSWORD", AndroidInputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD, InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD)
            check("VARIATION_WEB_EDIT_TEXT", AndroidInputType.TYPE_TEXT_VARIATION_WEB_EDIT_TEXT, InputType.TYPE_TEXT_VARIATION_WEB_EDIT_TEXT)
            check("VARIATION_FILTER", AndroidInputType.TYPE_TEXT_VARIATION_FILTER, InputType.TYPE_TEXT_VARIATION_FILTER)
            check("VARIATION_PHONETIC", AndroidInputType.TYPE_TEXT_VARIATION_PHONETIC, InputType.TYPE_TEXT_VARIATION_PHONETIC)
            check("VARIATION_WEB_EMAIL", AndroidInputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS, InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS)
            check("VARIATION_WEB_PASSWORD", AndroidInputType.TYPE_TEXT_VARIATION_WEB_PASSWORD, InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD)
            check("FLAG_MULTI_LINE", AndroidInputType.TYPE_TEXT_FLAG_MULTI_LINE, InputType.TYPE_TEXT_FLAG_MULTI_LINE)
            check("FLAG_NO_SUGGESTIONS", AndroidInputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS, InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS)
            check("NUMBER_VARIATION_PASSWORD", AndroidInputType.TYPE_NUMBER_VARIATION_PASSWORD, InputType.TYPE_NUMBER_VARIATION_PASSWORD)
            check("IME_MASK_ACTION", AndroidInputType.IME_MASK_ACTION, EditorInfo.IME_MASK_ACTION)
            check("IME_ACTION_SEARCH", AndroidInputType.IME_ACTION_SEARCH, EditorInfo.IME_ACTION_SEARCH)
            check(
                "IME_FLAG_NO_PERSONALIZED_LEARNING",
                AndroidInputType.IME_FLAG_NO_PERSONALIZED_LEARNING,
                EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING,
            )
        }

        // The message names the constants only — no values, nothing derived from user input.
        check(mismatches.isEmpty()) {
            "AndroidInputType has drifted from the platform: " + mismatches.joinToString(",")
        }
    }
}

package com.jasper.aura

import android.util.Log

/**
 * The only logging surface in the app, and the reason it takes no arguments.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * THE ANDROID-SPECIFIC FACT THAT MAKES THIS STRICTER THAN THE iOS RULE
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * `docs/audits/privacy-security-audit.md` spends several pages on `os_log`'s redaction model —
 * strings are redacted by default, **numbers are not** ("your scalars are public. This is the
 * mechanism behind finding C1 and it is worse than assumed"), `%{private}` protects against
 * casual disclosure, `OSLogPrivacy.sensitive` is a misleading alias for `.private`, and so on.
 * The conclusion it reaches, after all that analysis, is CI-2a: **the keyboard target may write a
 * constant string and nothing else.**
 *
 * On Android there is no analysis to do, because there is nothing to analyse:
 *
 *  * **`android.util.Log` has no redaction mechanism at all.** No `%{private}`, no `%{public}`, no
 *    privacy qualifier of any kind. Whatever you pass is written verbatim to the log buffer. The
 *    iOS distinction between public scalars and redacted strings does not exist here — everything
 *    is public.
 *  * **Release builds keep their log statements.** `Log.d` is not stripped by anything unless a
 *    ProGuard `-assumenosideeffects` rule removes it, which `proguard-rules.pro` does — but that
 *    rule only covers `android.util.Log`, only in release, and only if minification stays on.
 *  * **Reading it is not privileged in the way people assume.** Since Android 4.1 an app cannot
 *    read another app's logs, which is often quoted as though it settles the matter. It does not:
 *    `adb logcat` over USB shows everything with only developer options and a trusted host, and
 *    `adb bugreport` captures the buffer wholesale. The iOS equivalent (`sysdiagnose`) is the
 *    channel the audit calls out as needing "no jailbreak"; Android's is comparable and the
 *    device-side barrier is lower.
 *  * **Kotlin adds a leak shape Swift does not have.** `require(x) { "buf=$text" }` evaluates its
 *    message lambda on failure; the message lands in the stack trace, the stack trace lands in an
 *    ART tombstone, and the tombstone lands in Play Console's crash reports. The iOS rule bans the
 *    Swift analogue (CI-2b: `assert` with an interpolated message). `:core`'s `assertNoLogging`
 *    Gradle task enforces the Kotlin one.
 *
 * So the rule ports, and it ports as the *only* option rather than as the safest of several:
 * **log constants, never values.**
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * HOW THE RULE IS ENFORCED
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * The signature is `String` and not `Any`, and every call site in this module passes a literal.
 * That is currently a convention, and a convention is not a control.
 *
 * **TODO — THE CONTROL DOES NOT EXIST FOR `:app` YET.** `:core` has a Gradle task
 * (`assertNoLogging`) that fails the build on any output channel or interpolated throw. `:app`
 * needs the CI-2a equivalent: fail on any `Log.*` / `println` / `System.out` call outside this
 * file, and on any string template reaching this file. That is a lint rule or a Gradle scan and it
 * is a small job; it is not done because it is a build-tooling change and this scaffold's job was
 * the architecture. Filed as an issue.
 *
 * Until then the only thing standing between the product and a logged buffer is that everyone
 * reads this comment. That is not good enough and it is written down as not good enough.
 */
object AuraLog {

    private const val TAG = "Aura"

    /**
     * A compile-time-constant message. **Do not pass a string template.**
     *
     * There is no overload taking a value, and there will not be one. If you find yourself
     * wanting to log a score, a package name, a buffer length, or a suppression reason finer than
     * `SuppressionReason.telemetrySafeLabel`, the answer is no — those are the exact values
     * findings B1, B2, C1 and the S1 histogram rule exist to keep out of a record.
     */
    fun d(message: String) {
        if (BuildConfig.DEBUG) Log.d(TAG, message)
    }

    /**
     * Warnings survive into release builds' logcat until ProGuard strips them, so this is the
     * level to be most careful about. Same rule: constants only.
     */
    fun w(message: String) {
        Log.w(TAG, message)
    }

    /**
     * There is deliberately **no `e(message, throwable)` overload.**
     *
     * A `Throwable` carries a stack trace and, for many exception types, a message built from the
     * value that caused it — `NumberFormatException: For input string: "<the user's text>"` being
     * the obvious one. Logging an exception from code that has touched the input buffer is a text
     * leak with extra steps.
     */
    fun e(message: String) {
        Log.e(TAG, message)
    }
}

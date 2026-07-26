# Aura — release ProGuard/R8 rules.
#
# ⚠️ NEVER APPLIED. No release build has been produced; there is no Android SDK on the machine
# these were written on.

# ---------------------------------------------------------------------------
# STRIP LOGGING FROM RELEASE BUILDS
# ---------------------------------------------------------------------------
#
# Android has no `os_log`-style redaction: `android.util.Log` writes whatever it is given,
# verbatim, into a buffer that `adb logcat` and `adb bugreport` read wholesale. Release builds do
# NOT strip log statements by default — that is a difference from what many people assume, and it
# is why this rule exists.
#
# This is defence in depth, not the control. The control is that `AuraLog` accepts only
# compile-time constants and `:core` cannot log at all (`assertNoLogging`). If this rule were the
# only thing keeping typed text out of logcat, a debug build would leak it.
#
# `assumenosideeffects` is only sound because no Aura code uses a Log call's return value.
-assumenosideeffects class android.util.Log {
    public static *** d(...);
    public static *** v(...);
    public static *** i(...);
    public static *** w(...);
    public static *** e(...);
    public static *** wtf(...);
}

-assumenosideeffects class java.io.PrintStream {
    public void println(...);
    public void print(...);
}

# ---------------------------------------------------------------------------
# KEEP: the IME service and everything the platform instantiates by name
# ---------------------------------------------------------------------------
#
# These are referenced from AndroidManifest.xml by string, so R8 cannot see the reference.
-keep class com.jasper.aura.ime.AuraInputMethodService { *; }
-keep class com.jasper.aura.shield.AuraUsageMonitorService { *; }
-keep class com.jasper.aura.shield.BootCompletedReceiver { *; }
-keep class com.jasper.aura.AuraApplication { *; }

# ---------------------------------------------------------------------------
# KEEP: the crisis lexicon and the suppression gates
# ---------------------------------------------------------------------------
#
# Not for correctness — R8 does not remove reachable code — but so that a stack trace from a
# safety-critical path is legible, and so that a future `-assumenosideeffects` or aggressive
# optimisation cannot elide a gate whose return value is only used in a branch.
#
# A minifier removing a suppression gate because its result "does not escape" is the exact class
# of failure this codebase cannot detect from the outside: the product would still nudge, just
# without the gates.
-keep class com.jasper.aura.core.safety.** { *; }
-keep class com.jasper.aura.core.classifier.IntentionPipeline { *; }

# ---------------------------------------------------------------------------
# KEEP: types touched by the privacy reflection tests
# ---------------------------------------------------------------------------
#
# `SignalSchemaTest` reflects over AuraSignal's declared fields to prove none can hold text. Those
# tests run on the JVM against unminified classes, so this is belt-and-braces — but if anyone ever
# runs them as instrumented tests, renamed fields would make them pass vacuously.
-keepclassmembers class com.jasper.aura.core.signal.AuraSignal { <fields>; }
-keepclassmembers class com.jasper.aura.core.signal.SignalDigest { <fields>; }

# ---------------------------------------------------------------------------
# NOT PRESENT, deliberately
# ---------------------------------------------------------------------------
#
# No -keepattributes SourceFile,LineNumberTable and no -renamesourcefileattribute. Those exist to
# make production crash reports readable, and Aura has no crash reporter — finding H4: "no crash
# SDK in the keyboard target, ever." An ART tombstone from an IME can contain the input buffer.

package com.jasper.aura.core.reflection

import com.jasper.aura.core.signal.EscalationLevel
import com.jasper.aura.core.signal.LengthBucket
import com.jasper.aura.core.signal.UserAuthoredText
import java.time.Instant
import java.util.UUID

/**
 * One turn of the reflection conversation. Port of `ReflectionMessage` in
 * `app-host/ios/AuraHost/Core/Models/ReflectionEntry.swift`.
 *
 * Every field is either a number, an instant, an opaque identifier, or a [UserAuthoredText]
 * (which by construction can only come from Aura's own UI or Aura's own copy). There is no field
 * that could hold a message the user typed in another app.
 */
data class ReflectionMessage(
    val id: String = UUID.randomUUID().toString(),
    val speaker: Speaker,
    val text: UserAuthoredText,
    val at: Instant,
) {
    enum class Speaker { AURA, USER }
}

// MARK (kept as a comment, not a Swift `// MARK:`, per Kotlin convention): How the bands are
// said out loud.
//
// These extensions live here, on the reflection surface, rather than in `signal/AuraSignal.kt`:
// that file declares the derived-value wire shape and nothing else, and product copy is not part
// of that shape. Both `ScriptedReflectionEngine` and (eventually) a reflection detail screen read
// them, so there is one wording rather than several.
//
// The wording is deliberately about the *rule*, not about the user: "above the bar you set" is a
// statement about a setting they chose, never a statement about their state.
// `docs/claims-language.md` governs every string below exactly as it governs the templates in
// `ScriptedReflectionEngine.kt`.

/** Port of `SignalLevel.reflectionDescription` (iOS). */
val EscalationLevel.reflectionDescription: String
    get() = when (this) {
        EscalationLevel.CALM -> "below every bar"
        EscalationLevel.WATCHFUL -> "above the earliest bar (Watchful)"
        EscalationLevel.ELEVATED -> "above the middle bar (Balanced)"
        EscalationLevel.HIGH -> "above the highest bar (Gentle)"
    }

/** Port of `LengthBucket.reflectionDescription` (iOS). */
val LengthBucket.reflectionDescription: String
    get() = when (this) {
        LengthBucket.SHORT -> "short (under 60 characters)"
        LengthBucket.MEDIUM -> "medium (60–200 characters)"
        LengthBucket.LONG -> "long (over 200 characters)"
    }

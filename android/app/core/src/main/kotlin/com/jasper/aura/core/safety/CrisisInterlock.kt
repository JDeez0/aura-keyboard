package com.jasper.aura.core.safety

/**
 * G1–G4, the host-side refusal interlock. Counterpart to gates S1–S4, which live in the IME.
 *
 * `docs/safety-gates.md` keeps these two mechanisms deliberately separate. They share one
 * artefact — `classifier/data/crisis_terms.txt` — and nothing else:
 *
 * | | Where | What it does | What it never does |
 * |---|---|---|---|
 * | S1–S4 | IME, above the classifier | `Score` or `Suppress`. On suppress: no scoring, no signal, no nudge, no shield. | Never shows anything. Never lowers a score. Never records why. |
 * | G1–G4 | Host app, in front of every model call | Refuses to engage, releases every shield, shows a static authored card, increments a count. | Never invokes a model. Never assesses. Never persists anything but the count. |
 *
 * The flow, verbatim from `docs/safety-gates.md`:
 *
 * ```
 * user types a reply in the bot surface
 *         │
 *         ▼
 *   G1 deterministic matcher  ──match──►  G3 release ALL shields   (awaited, FIRST)
 *         │ no match                      └► G4 increment counter  (a count, nothing else)
 *         ▼                               └► G2 static authored card
 *   the composer runs                     └► end the conversation
 * ```
 *
 * ## Android-specific notes on G4
 *
 * The iOS implementation writes "one integer under one key in `UserDefaults` — **not** the
 * document store, which is encoded, versioned, migrated and, decisively, *exportable*."
 *
 * The Android analogue is a dedicated `SharedPreferences`/DataStore file holding exactly one key,
 * separate from the app's own store, **and excluded from Android Auto Backup**. The backup point
 * is not a nicety: `docs/audits/threat-model.md` T6 notes that Android Auto Backup is on by
 * default and uploads to Google Drive, so on Android the "not exportable" property that
 * `UserDefaults` gets for free has to be asserted in `dataExtractionRules.xml`. If that file is
 * wrong, a crisis counter rides into a cloud backup.
 *
 * That is a single XML attribute a future contributor can flip in one character, so `:app`'s
 * manifest carries a comment saying so and the exclusion is asserted by a test that has never
 * been run (it needs a device). Filed as an issue.
 */

/** The interlock's entire output. Neither case carries a score, severity, category or confidence. */
sealed class CrisisInterlockOutcome {
    /** No match. The composer may run. */
    data object Proceed : CrisisInterlockOutcome()

    /**
     * A match. The caller must, in this order: await the shield release, increment the counter,
     * show the static card, and end the conversation. **No model is invoked.**
     */
    data object Refuse : CrisisInterlockOutcome()
}

/**
 * Counts crisis encounters and does nothing else.
 *
 * **Do not add a parameter to [recordCrisisEncounter].** Not a timestamp, not a term, not a
 * severity, not a rule id. `docs/safety-gates.md`: "If you need to know when something happened,
 * the answer is that you do not."
 *
 * A count of N is not a log: it cannot be correlated with a message, a contact, a time of day or
 * a mood; it cannot be diffed against a backup to recover a date; and it survives a device
 * seizure telling an adversary nothing except that a number is large.
 */
interface CrisisEventCounting {
    fun recordCrisisEncounter()
}

/** In-memory counter for tests and for builds with no store. */
class InMemoryCrisisCounter : CrisisEventCounting {
    var count: Int = 0
        private set

    override fun recordCrisisEncounter() {
        count++
    }
}

/**
 * G1. The matcher that runs in front of every model call.
 *
 * Composed into the engine rather than called from it, so the guard cannot be forgotten at a call
 * site — "remember to call the interlock" is not a control.
 */
class CrisisInterlock(private val lexicon: CrisisLexicon = CrisisLexicon.shared) {

    /**
     * Returns [CrisisInterlockOutcome.Refuse] when the text matches. Returns a verdict and
     * nothing else: no term, no count of matches, no position.
     */
    fun evaluate(text: String): CrisisInterlockOutcome =
        if (lexicon.matches(text)) CrisisInterlockOutcome.Refuse else CrisisInterlockOutcome.Proceed
}

/**
 * G2. The static card. Four strings, identical for every user.
 *
 * The card takes **one** input — a region code — and there is no parameter through which anything
 * the user typed could reach it. Resources carry phone numbers and short codes only: a URL can
 * carry a query parameter, and a query parameter is a way for a crisis event to leave the device.
 *
 * This copy is out of scope for tone review and in scope for legal review. Do not let a
 * copywriter near it.
 *
 * ## Why these strings are here and not in `res/values/strings.xml`
 *
 * Same reason the crisis lexicon is compiled in: a resource can be dropped by a build
 * configuration, and a crisis card that renders as an empty string is the worst possible failure
 * of this feature. It also means the strings cannot be translated by a translation service
 * without someone reading this comment first — which is correct, because a mistranslated crisis
 * card is a safety incident, not a localisation bug.
 */
object CrisisCard {
    const val TITLE: String = "Aura isn't able to help with this."
    const val BODY: String =
        "If you want to talk to someone right now, these lines are free and open 24 hours."
    const val DISABLE: String = "You can turn Aura off in Settings."
    const val DISMISS: String = "Not now"

    /**
     * Resources for a region. Phone numbers and short codes only — never URLs.
     *
     * **TODO — INCOMPLETE.** Only `US` is populated, from the same source the iOS card uses. The
     * full region table is a legal-review deliverable, not an engineering one, and inventing
     * crisis numbers for regions nobody has verified would be the single most harmful thing this
     * file could do. `resourcesFor` returning `null` must render the card with [BODY] and no
     * numbers rather than falling back to another region's.
     */
    fun resourcesFor(regionCode: String): List<Resource>? = when (regionCode.uppercase()) {
        "US" -> listOf(
            Resource("988 Suicide & Crisis Lifeline", "988"),
            Resource("Crisis Text Line", "Text HOME to 741741"),
        )
        else -> null
    }

    data class Resource(val name: String, val contact: String)
}

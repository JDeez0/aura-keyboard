package com.jasper.aura.core.rules

import com.jasper.aura.core.shield.AppSelection
import com.jasper.aura.core.shield.DegradedBehavior
import com.jasper.aura.core.shield.LockoutDuration
import com.jasper.aura.core.shield.ShieldConfig
import com.jasper.aura.core.shield.ShieldStateCodec
import com.jasper.aura.core.signal.EscalationLevel
import com.jasper.aura.core.signal.LengthBucket
import com.jasper.aura.core.signal.RuleId
import com.jasper.aura.core.signal.UserAuthoredText
import java.time.Duration
import java.time.Instant

/**
 * The rules store: the document, its JSON schema, its migration chain, and the pure half of the
 * store itself.
 *
 * PURE KOTLIN. No `android.*`, no `Context`, no filesystem. The only thing this file cannot do is
 * touch a byte on disk, and that is deliberate — see [RulesFileStoring] below.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * WHY THIS FILE EXISTS AT ALL
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * Until it landed, four files in `:app` carried the same TODO: `AuraInputMethodService` evaluated
 * against `emptyList<Rule>()`, `InterventionActivity` could not show `Rule.botMessage`,
 * `BlockActivity` fell back to `ShieldConfig.DEFAULT_BLOCK_MESSAGE`, and `MainActivity` had no way
 * to create a rule. No intervention could fire, by construction. `:core` had the complete,
 * tested domain model and no way to keep it.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * WHY A PLAIN JSON FILE AND NOT ROOM / SQLITE / DataStore
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * Ported wholesale from `app-host/ios/AuraHost/Core/Persistence/AuraDocument.swift`, whose
 * argument is platform-independent:
 *
 * > The privacy posture makes a claim Aura has to be able to *demonstrate*: "here is everything we
 * > keep about you." That claim is auditable when the answer is one JSON document a reviewer can
 * > print, and much less auditable when the answer is a SQLite store with an opaque,
 * > framework-owned schema plus WAL and `-shm` sidecar files whose residual contents nobody on the
 * > team can characterise.
 *
 * On Android the argument is *stronger*, for two reasons iOS does not have:
 *
 *  1. **Room and Proto DataStore are dependencies**, and the module that would carry them is the
 *     module that also contains the IME. `docs/audits/threat-model.md` T5's rule for the keyboard
 *     target is "zero third-party dependencies — not 'audited dependencies', zero". The same
 *     reasoning already produced `ShieldStateCodec` and `:classifier`'s hand-written `Json`; a
 *     third hand-written reader is a consistent position, not an accident.
 *  2. **SQLite's residue is worse than a file's.** A deleted row lives on in a freelist page until
 *     the page is reused; `VACUUM` is not automatic, and neither is `secure_delete`. "Delete all
 *     my data" over a JSON document is one `unlink`, and what remains is whatever the filesystem's
 *     erase semantics are — which is the floor either way, not a layer on top of it.
 *
 * What a plain file gives up, and what is done about it:
 *
 *  * **No partial writes** → the document is rewritten in full, atomically, on every save. It is a
 *    few kilobytes; a heavy user has tens of rules, not thousands.
 *  * **No free migration** → [RulesDocumentMigration] is explicit, version-chained and tested, and
 *    refuses a future version rather than truncating it.
 *  * **No concurrency control** → there is none needed. Everything in this app is one process (no
 *    `android:process` anywhere in the manifest — checked), and the store serialises on a lock.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * THE PRIVACY POSITION OF THIS PARTICULAR FILE
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * This is the **one** place in Aura where user-authored prose is written to disk, and
 * `docs/audits/threat-model.md` rates it an **Extreme**-sensitivity asset (A3): "when I'm arguing
 * with my brother" is a disclosure about a relationship.
 *
 * Two invariants hold it in place, and both are structural rather than remembered:
 *
 *  * **Every prose field is a [UserAuthoredText]**, so a grep for the type finds all of them, and
 *    `toString()` on one yields a length class rather than the text. The one exception is
 *    [ShieldConfig.blockMessage], which is a bare `String` on Android where iOS types it as
 *    `UserAuthoredText` — an Android divergence this file cannot fix (`ShieldState.kt` is a
 *    different owner) but *can* contain: the codec runs every decoded block message through
 *    [UserAuthoredText.truncating] so the length cap applies regardless.
 *  * **Nothing derived from typed text can reach this document.** A rule is entirely
 *    configured-in-advance data. There is no field for a message, a buffer, a score, a length or a
 *    host package name, and `RulesDocumentSchemaTest` asserts the emitted key set is exactly the
 *    declared one — so adding a field is a test failure, not a review miss.
 *
 * The at-rest protection is `:app`'s: `Context.filesDir` is credential-encrypted storage, and the
 * manifest excludes everything from cloud backup and device transfer.
 */

// ═══════════════════════════════════════════════════════════════════════════════════════════
// 1. THE BYTE SEAM
// ═══════════════════════════════════════════════════════════════════════════════════════════

/**
 * The one operation this module cannot perform: touching a file.
 *
 * Direct port of the `FileStoring` seam in `app-host/ios/AuraHost/Core/Persistence/FileStore.swift`,
 * and it exists for the same reason: everything above the byte layer is pure value manipulation and
 * is tested against [InMemoryRulesFileStore] with no filesystem, no `Context`, and no device.
 * `:app` supplies one implementation (`AndroidRulesFileStore`, ~70 lines of `java.io.File`), and
 * that implementation is the *only* part of the rules store that cannot be tested on a Linux box.
 *
 * Text rather than bytes: the document is UTF-8 JSON and the whole point of the format is that a
 * human can read it. A `ByteArray` seam would push the charset decision down to two call sites.
 */
interface RulesFileStoring {

    /** The document, or `null` if it has never been written. Throws only on an unreadable file. */
    fun read(): String?

    /** Replace the document. Implementations must write atomically. */
    fun write(text: String)

    /**
     * Preserve bytes that failed to decode, so a bad load is recoverable rather than destructive.
     * Never read back automatically.
     */
    fun quarantine(text: String)

    /** "Delete all my data". Removes the document and any quarantine. */
    fun delete()

    fun hasQuarantine(): Boolean

    fun discardQuarantine()
}

/**
 * Why an I/O operation failed, as a closed enum.
 *
 * A `String` message, or a wrapped `IOException`, would carry a path — and on some Android builds a
 * path carries the user profile id. More to the point, `docs/audits/privacy-security-audit.md`
 * CI-2b's Kotlin analogue is that any value in an exception message lands in the stack trace, which
 * lands in an ART tombstone, which lands in Play Console. This type carries a constant.
 */
class RulesStoreException(val reason: Reason) : Exception("rules store failure") {
    enum class Reason { UNREADABLE, WRITE_FAILED, QUARANTINE_FAILED, DELETE_FAILED }
}

/**
 * In-memory [RulesFileStoring]. The test double, and usable as a preview/demo store.
 *
 * Not thread-safe on purpose: it is a test fixture, and a lock here would hide a threading bug in
 * the code under test rather than surface it.
 */
class InMemoryRulesFileStore(seed: String? = null) : RulesFileStoring {

    var document: String? = seed
        private set
    var quarantined: String? = null
        private set

    /** Set to make the next write throw, so the store's recovery paths are reachable from a test. */
    var writeFailure: RulesStoreException? = null

    var writeCount: Int = 0
        private set

    override fun read(): String? = document

    override fun write(text: String) {
        writeFailure?.let { throw it }
        document = text
        writeCount++
    }

    override fun quarantine(text: String) {
        quarantined = text
    }

    override fun delete() {
        document = null
        quarantined = null
    }

    override fun hasQuarantine(): Boolean = quarantined != null

    override fun discardQuarantine() {
        quarantined = null
    }
}

// ═══════════════════════════════════════════════════════════════════════════════════════════
// 2. THE DOCUMENT
// ═══════════════════════════════════════════════════════════════════════════════════════════

/** A per-rule snooze. "Not this one, not right now." */
data class SnoozeRecord(val ruleId: RuleId, val until: Instant)

/**
 * When a rule last fired. Feeds [RuleEvaluationContext.lastFired], i.e. the cooldown gate.
 *
 * **iOS derives this from the reflection journal** (`AuraDocument.lastFiredByRule`) and does not
 * store it separately, which is the better design: one source of truth, survives an export/import
 * round trip. Android has no reflection journal yet, and cooldown that does not survive a process
 * restart is cooldown that does not exist — an IME process is killed and recreated constantly, so
 * an in-memory `lastFired` would let one bad evening produce a lockout every three seconds.
 *
 * So this is stored explicitly, and it is **the one field in this document that should be deleted**
 * when the reflection journal lands. Flagged rather than left to be discovered.
 */
data class FiringRecord(val ruleId: RuleId, val at: Instant)

/**
 * The complete on-disk rules state, as one versioned value.
 *
 * Scoped to *rules* rather than being Android's whole `AuraDocument`: reflections, preferences,
 * onboarding and signal-ingestion bookkeeping are separate workstreams that do not exist yet, and
 * a document with four empty sections invites someone to fill them in without thinking about what
 * the version bump costs. When they land, they are new top-level keys plus a migration step, which
 * is exactly the shape [RulesDocumentMigration] is built for.
 */
data class RulesDocument(
    val version: Int = CURRENT_VERSION,
    val rules: List<Rule> = emptyList(),
    val snoozes: List<SnoozeRecord> = emptyList(),
    val lastFired: List<FiringRecord> = emptyList(),
    /** App-wide "give me an hour off". */
    val globalPauseUntil: Instant? = null,
) {

    fun rule(id: RuleId): Rule? = rules.firstOrNull { it.id == id }

    val enabledRules: List<Rule> get() = rules.filter { it.isEnabled }

    /**
     * Insert or replace, preserving position on replace.
     *
     * Position matters: `RuleEvaluator` fires at most one rule per pass and picks the *first*
     * firing in rule order, "which is the order the user arranged them in". Reordering on edit
     * would silently change which rule wins.
     */
    fun upserting(rule: Rule): RulesDocument {
        val index = rules.indexOfFirst { it.id == rule.id }
        return if (index >= 0) {
            copy(rules = rules.toMutableList().also { it[index] = rule })
        } else {
            copy(rules = (rules + rule).take(MAX_RULES))
        }
    }

    fun removing(id: RuleId): RulesDocument = copy(
        rules = rules.filterNot { it.id == id },
        snoozes = snoozes.filterNot { it.ruleId == id },
        lastFired = lastFired.filterNot { it.ruleId == id },
    )

    fun snoozing(id: RuleId, until: Instant): RulesDocument =
        copy(snoozes = snoozes.filterNot { it.ruleId == id } + SnoozeRecord(id, until))

    /** Record that a rule fired. Called on the intervention path, so cooldown survives a restart. */
    fun recordingFiring(id: RuleId, at: Instant): RulesDocument =
        copy(lastFired = lastFired.filterNot { it.ruleId == id } + FiringRecord(id, at))

    /**
     * Drop expired snoozes, an elapsed global pause, and firing records older than the longest
     * cooldown that could still matter.
     *
     * Bounded storage is part of the privacy posture (AB-9), not a performance concern: a firing
     * record is a timestamped "this person was escalated at 23:14 on a Tuesday", and keeping a
     * year of them would build exactly the fine-grained emotional time series
     * `docs/audits/privacy-security-audit.md` B1 exists to prevent.
     */
    fun pruned(now: Instant): RulesDocument {
        val horizon = now.minus(FIRING_RETENTION)
        return copy(
            snoozes = snoozes.filter { it.until > now },
            lastFired = lastFired.filter { it.at > horizon },
            globalPauseUntil = globalPauseUntil?.takeIf { it > now },
        )
    }

    val snoozeLookup: Map<RuleId, Instant> get() = snoozes.associate { it.ruleId to it.until }

    val lastFiredLookup: Map<RuleId, Instant> get() = lastFired.associate { it.ruleId to it.at }

    companion object {
        /** Bump when the on-disk shape changes, and append a [SchemaMigration] for the step. */
        const val CURRENT_VERSION: Int = 1

        /**
         * ⚠️ FOUNDER DECISION, defaulted rather than blocked on.
         *
         * 50 is a guess at "far more than anyone will make, low enough that a corrupt or
         * adversarial file cannot make the IME's per-signal evaluation loop unbounded". The
         * evaluator is O(rules × signals-in-window) on the IME's sampling path, so this number is
         * a latency bound on the keyboard as well as a product limit. Filed as an issue.
         */
        const val MAX_RULES: Int = 50

        /**
         * How long a firing record is kept. The longest shipped cooldown is 15 minutes; 14 days is
         * `docs/audits/threat-model.md` AB-9's signal-retention ceiling, and matching it means one
         * retention number to explain rather than two.
         */
        val FIRING_RETENTION: Duration = Duration.ofDays(14)

        val empty: RulesDocument = RulesDocument()
    }
}

// ═══════════════════════════════════════════════════════════════════════════════════════════
// 3. JSON
// ═══════════════════════════════════════════════════════════════════════════════════════════

/**
 * Why a decode failed. A closed enum, and — unlike `:classifier`'s `Json.ParseException`, which
 * embeds the offending token — **it carries no value and no offset into the document**.
 *
 * `:classifier` parses a model file the app ships with itself. This parses a file containing the
 * user's own sentences about their own relationships. `NumberFormatException: For input string:
 * "<the user's text>"` is the exact shape `AuraLog`'s header calls "a text leak with extra steps",
 * and a parser is where it happens.
 */
class RulesDecodeException(val reason: Reason) : Exception("rules document decode failure") {
    enum class Reason {
        NOT_JSON,
        NOT_AN_OBJECT,
        MISSING_VERSION,
        FUTURE_VERSION,
        NO_MIGRATION_PATH,
        WRONG_TYPE,
        OVERSIZE,
    }
}

/**
 * A dependency-free JSON reader and writer, scoped to exactly this document.
 *
 * Third hand-written parser in the repo, and the reason is the same each time
 * (`:classifier/Json.kt`, `ShieldStateCodec`): the module has zero runtime dependencies because it
 * is linked into the IME's process. `org.json` exists on Android but not on a desktop JVM, so using
 * it would make this module untestable on the only machine that can currently test it.
 *
 * Deliberate deviations from RFC 8259, all in the restrictive direction:
 *
 *  * Numbers are read as [Long] only. There is no `Double` anywhere in this schema and there must
 *    not be — every timestamp is epoch seconds and every duration is whole seconds. A parser that
 *    cannot produce a `Double` cannot be the route by which a score gets persisted.
 *  * Nesting depth is capped, so a hand-edited file cannot blow the stack of the process the user's
 *    typing latency depends on.
 *  * Total length is capped for the same reason.
 */
internal object RulesJson {

    private const val MAX_DEPTH = 32

    fun parse(text: String): Any? {
        val parser = Parser(text)
        parser.skipWhitespace()
        val value = parser.readValue(0)
        parser.skipWhitespace()
        if (!parser.atEnd()) throw RulesDecodeException(RulesDecodeException.Reason.NOT_JSON)
        return value
    }

    private class Parser(private val s: String) {
        private var i = 0

        fun atEnd(): Boolean = i >= s.length

        fun fail(): Nothing = throw RulesDecodeException(RulesDecodeException.Reason.NOT_JSON)

        fun skipWhitespace() {
            while (i < s.length) {
                when (s[i]) {
                    ' ', '\t', '\n', '\r' -> i++
                    else -> return
                }
            }
        }

        fun readValue(depth: Int): Any? {
            if (depth > MAX_DEPTH) fail()
            if (atEnd()) fail()
            return when (s[i]) {
                '{' -> readObject(depth)
                '[' -> readArray(depth)
                '"' -> readString()
                't' -> readLiteral("true", true)
                'f' -> readLiteral("false", false)
                'n' -> readLiteral("null", null)
                else -> readNumber()
            }
        }

        private fun readLiteral(word: String, value: Any?): Any? {
            if (!s.startsWith(word, i)) fail()
            i += word.length
            return value
        }

        private fun readObject(depth: Int): LinkedHashMap<String, Any?> {
            expect('{')
            val out = LinkedHashMap<String, Any?>()
            skipWhitespace()
            if (peek() == '}') { i++; return out }
            while (true) {
                skipWhitespace()
                if (peek() != '"') fail()
                val key = readString()
                skipWhitespace()
                expect(':')
                skipWhitespace()
                out[key] = readValue(depth + 1)
                skipWhitespace()
                when (peek()) {
                    ',' -> i++
                    '}' -> { i++; return out }
                    else -> fail()
                }
            }
        }

        private fun readArray(depth: Int): ArrayList<Any?> {
            expect('[')
            val out = ArrayList<Any?>()
            skipWhitespace()
            if (peek() == ']') { i++; return out }
            while (true) {
                skipWhitespace()
                out.add(readValue(depth + 1))
                skipWhitespace()
                when (peek()) {
                    ',' -> i++
                    ']' -> { i++; return out }
                    else -> fail()
                }
            }
        }

        private fun readString(): String {
            expect('"')
            val sb = StringBuilder()
            while (true) {
                if (atEnd()) fail()
                when (val c = s[i++]) {
                    '"' -> return sb.toString()
                    '\\' -> {
                        if (atEnd()) fail()
                        when (s[i++]) {
                            '"' -> sb.append('"')
                            '\\' -> sb.append('\\')
                            '/' -> sb.append('/')
                            'b' -> sb.append('\b')
                            // Kotlin has no '\f' escape.
                            'f' -> sb.append('\u000C')
                            'n' -> sb.append('\n')
                            'r' -> sb.append('\r')
                            't' -> sb.append('\t')
                            'u' -> {
                                if (i + 4 > s.length) fail()
                                val code = s.substring(i, i + 4).toIntOrNull(16) ?: fail()
                                i += 4
                                // Raw UTF-16 unit. A surrogate pair arrives as two escapes and
                                // reassembles for free, because Kotlin's String is UTF-16 already.
                                sb.append(code.toChar())
                            }
                            else -> fail()
                        }
                    }
                    else -> sb.append(c)
                }
            }
        }

        /**
         * Integers only. A token with a `.`, `e` or `E` is rejected rather than widened — see the
         * class header on why this schema must not be able to carry a `Double`.
         */
        private fun readNumber(): Long {
            val start = i
            if (!atEnd() && s[i] == '-') i++
            // `in '0'..'9'`, not Char.isDigit(): the latter is Unicode-aware and accepts
            // Arabic-Indic digits, which JSON does not permit.
            while (i < s.length && s[i] in '0'..'9') i++
            if (i == start) fail()
            if (i < s.length && (s[i] == '.' || s[i] == 'e' || s[i] == 'E')) fail()
            return s.substring(start, i).toLongOrNull() ?: fail()
        }

        private fun peek(): Char = if (atEnd()) fail() else s[i]

        private fun expect(c: Char) {
            if (atEnd() || s[i] != c) fail()
            i++
        }
    }

    // --- writing -------------------------------------------------------------------------

    /**
     * Pretty-printed with two-space indentation, because the format's whole justification is that
     * someone can `cat` the file and see everything Aura keeps. A compact encoding would save a few
     * hundred bytes and cost the property the format was chosen for.
     */
    fun write(value: Any?): String = StringBuilder().also { writeInto(it, value, 0) }.toString()

    private fun writeInto(sb: StringBuilder, value: Any?, indent: Int) {
        when (value) {
            null -> sb.append("null")
            is Boolean -> sb.append(if (value) "true" else "false")
            is Long -> sb.append(value.toString())
            is Int -> sb.append(value.toString())
            is String -> writeString(sb, value)
            is List<*> -> {
                if (value.isEmpty()) { sb.append("[]"); return }
                sb.append("[\n")
                value.forEachIndexed { index, element ->
                    pad(sb, indent + 1)
                    writeInto(sb, element, indent + 1)
                    if (index != value.size - 1) sb.append(',')
                    sb.append('\n')
                }
                pad(sb, indent)
                sb.append(']')
            }
            is Map<*, *> -> {
                if (value.isEmpty()) { sb.append("{}"); return }
                sb.append("{\n")
                val entries = value.entries.toList()
                entries.forEachIndexed { index, entry ->
                    pad(sb, indent + 1)
                    writeString(sb, entry.key as String)
                    sb.append(": ")
                    writeInto(sb, entry.value, indent + 1)
                    if (index != entries.size - 1) sb.append(',')
                    sb.append('\n')
                }
                pad(sb, indent)
                sb.append('}')
            }
            // Unreachable: every value handed to this writer comes from `RulesDocumentCodec`,
            // which builds only the types above. Emitting `null` rather than throwing means an
            // encoding bug degrades to a missing field rather than to a save that fails and loses
            // the user's edit.
            else -> sb.append("null")
        }
    }

    private fun pad(sb: StringBuilder, indent: Int) {
        repeat(indent) { sb.append("  ") }
    }

    private fun writeString(sb: StringBuilder, raw: String) {
        sb.append('"')
        for (c in raw) {
            when {
                c == '"' -> sb.append("\\\"")
                c == '\\' -> sb.append("\\\\")
                c == '\n' -> sb.append("\\n")
                c == '\r' -> sb.append("\\r")
                c == '\t' -> sb.append("\\t")
                // Everything below 0x20 must be escaped; JSON permits no literal control
                // characters in a string. `` and the C1 range are legal literals and are
                // left alone, matching every mainstream encoder.
                c < ' ' -> sb.append("\\u").append(String.format(java.util.Locale.ROOT, "%04x", c.code))
                else -> sb.append(c)
            }
        }
        sb.append('"')
    }
}

// --- typed accessors ---------------------------------------------------------------------
//
// Every one throws WRONG_TYPE and carries nothing else. The `path` a `:classifier` accessor
// reports is omitted here on purpose: a JSON path in a corrupt document can contain a key the
// user wrote, and an exception message is the one place that must never happen.

@Suppress("UNCHECKED_CAST")
private fun Any?.jsonObject(): Map<String, Any?> =
    (this as? Map<String, Any?>)
        ?: throw RulesDecodeException(RulesDecodeException.Reason.WRONG_TYPE)

private fun Any?.jsonArray(): List<Any?> =
    (this as? List<Any?>) ?: throw RulesDecodeException(RulesDecodeException.Reason.WRONG_TYPE)

private fun Any?.jsonString(): String =
    (this as? String) ?: throw RulesDecodeException(RulesDecodeException.Reason.WRONG_TYPE)

private fun Any?.jsonLong(): Long =
    (this as? Long) ?: throw RulesDecodeException(RulesDecodeException.Reason.WRONG_TYPE)

private fun Any?.jsonBoolean(): Boolean =
    (this as? Boolean) ?: throw RulesDecodeException(RulesDecodeException.Reason.WRONG_TYPE)

// ═══════════════════════════════════════════════════════════════════════════════════════════
// 4. THE CODEC
// ═══════════════════════════════════════════════════════════════════════════════════════════

/**
 * [RulesDocument] ⟷ JSON text.
 *
 * ## Every decoded value is clamped, not trusted
 *
 * A hand-edited file, a restored backup, or a migration from a future build must not be able to
 * produce a rule the UI could never have created. This mirrors `ShieldStateCodec`'s stance and
 * `LockoutDuration.decoding`'s, and it is load-bearing in one specific place:
 * `docs/audits/threat-model.md` AB-3 makes the 24-hour lockout ceiling a *threat-model* constraint
 * ("an abusive partner could otherwise lock someone out of their phone for a week"), and a store
 * that decoded `durationSeconds: 604800` verbatim would be the hole in it.
 *
 * | field                 | clamp                                                    |
 * |-----------------------|----------------------------------------------------------|
 * | `id`                  | `RuleId.validating` — `[a-z0-9-]`, ≤ 64. Invalid ⇒ rule dropped |
 * | prose fields          | `UserAuthoredText.truncating` — ≤ 500 chars              |
 * | `shield.durationSeconds` | `LockoutDuration.decoding` — 1 min … 8 h, ceiling 24 h |
 * | `shield.packages`     | `ShieldStateCodec.isValidPackageName` — invalid entries dropped |
 * | `sustain*`            | `SustainCondition.sanitised` — samples ≥ 1, window ≥ 1 s |
 * | `cooldownSeconds`     | ≥ 0                                                      |
 * | `activeHours*`        | `TimeWindow.of` — floorMod 1440                          |
 * | unknown enum name     | falls back to the shipped default (see [enumOrDefault])   |
 *
 * ## Partial recovery, which is where this diverges from iOS
 *
 * iOS decodes the document all-or-nothing: one malformed rule quarantines the whole file and the
 * user loses every rule. That is defensible when the alternative is silent data loss, but it is
 * not the best available answer. Here, a rule that fails to decode is **skipped and counted**, the
 * surviving rules load, and the untouched original is quarantined whenever the count is non-zero —
 * so nothing is destroyed, the user is told, and one bad rule does not cost them the other nine.
 * [RuleLoadOutcome.Loaded.skippedRules] carries the count to the UI.
 */
object RulesDocumentCodec {

    /**
     * A ceiling on what the IME will read into memory. 1 MB is ~2,000 maximum-length rules;
     * `MAX_RULES` is 50. The cap exists so a corrupt or adversarial file cannot OOM the process the
     * user's keyboard runs in.
     */
    const val MAX_DOCUMENT_CHARS: Int = 1_000_000

    // Schema keys. Named constants because `RulesDocumentSchemaTest` asserts the emitted key set
    // is exactly this set — adding a field to the document without adding it here fails the build.
    internal const val KEY_VERSION = "version"
    internal const val KEY_RULES = "rules"
    internal const val KEY_SNOOZES = "snoozes"
    internal const val KEY_LAST_FIRED = "lastFired"
    internal const val KEY_GLOBAL_PAUSE_UNTIL = "globalPauseUntilEpochSeconds"

    internal const val KEY_ID = "id"
    internal const val KEY_NAME = "name"
    internal const val KEY_ENABLED = "enabled"
    internal const val KEY_TRIGGER = "trigger"
    internal const val KEY_SHIELD = "shield"
    internal const val KEY_BOT_MESSAGE = "botMessage"
    internal const val KEY_CREATED_AT = "createdAtEpochSeconds"
    internal const val KEY_UPDATED_AT = "updatedAtEpochSeconds"

    internal const val KEY_USER_DESCRIPTION = "userDescription"
    internal const val KEY_KEYWORD_CUES = "keywordCues"
    internal const val KEY_SENSITIVITY = "sensitivity"
    internal const val KEY_LEVEL_OVERRIDE = "levelOverride"
    internal const val KEY_MINIMUM_LENGTH = "minimumLength"
    internal const val KEY_SUSTAIN_SAMPLES = "sustainRequiredSamples"
    internal const val KEY_SUSTAIN_WINDOW = "sustainWindowSeconds"
    internal const val KEY_COOLDOWN = "cooldownSeconds"
    internal const val KEY_ACTIVE_FROM = "activeHoursStartMinute"
    internal const val KEY_ACTIVE_TO = "activeHoursEndMinute"

    internal const val KEY_PACKAGES = "packages"
    internal const val KEY_DURATION = "durationSeconds"
    internal const val KEY_BLOCK_MESSAGE = "blockMessage"
    internal const val KEY_WHEN_UNAVAILABLE = "whenUnavailable"

    internal const val KEY_RULE_ID = "ruleId"
    internal const val KEY_UNTIL = "untilEpochSeconds"
    internal const val KEY_AT = "atEpochSeconds"

    // --- encoding -------------------------------------------------------------------------

    fun encode(document: RulesDocument): String = RulesJson.write(encodeToMap(document))

    internal fun encodeToMap(document: RulesDocument): Map<String, Any?> = linkedMapOf<String, Any?>(
        KEY_VERSION to RulesDocument.CURRENT_VERSION.toLong(),
        KEY_RULES to document.rules.map(::encodeRule),
        KEY_SNOOZES to document.snoozes.map {
            linkedMapOf<String, Any?>(
                KEY_RULE_ID to it.ruleId.raw,
                KEY_UNTIL to it.until.epochSecond,
            )
        },
        KEY_LAST_FIRED to document.lastFired.map {
            linkedMapOf<String, Any?>(
                KEY_RULE_ID to it.ruleId.raw,
                KEY_AT to it.at.epochSecond,
            )
        },
        KEY_GLOBAL_PAUSE_UNTIL to document.globalPauseUntil?.epochSecond,
    )

    private fun encodeRule(rule: Rule): Map<String, Any?> = linkedMapOf<String, Any?>(
        KEY_ID to rule.id.raw,
        KEY_NAME to rule.name.raw,
        KEY_ENABLED to rule.isEnabled,
        KEY_BOT_MESSAGE to rule.botMessage.raw,
        KEY_CREATED_AT to rule.createdAt.epochSecond,
        KEY_UPDATED_AT to rule.updatedAt.epochSecond,
        KEY_TRIGGER to encodeTrigger(rule.trigger),
        KEY_SHIELD to encodeShield(rule.shield),
    )

    private fun encodeTrigger(trigger: Trigger): Map<String, Any?> = linkedMapOf<String, Any?>(
        KEY_USER_DESCRIPTION to trigger.userDescription.raw,
        KEY_KEYWORD_CUES to trigger.keywordCues.map { it.raw },
        KEY_SENSITIVITY to trigger.sensitivity.name,
        KEY_LEVEL_OVERRIDE to trigger.levelOverride?.name,
        KEY_MINIMUM_LENGTH to trigger.minimumLength.name,
        KEY_SUSTAIN_SAMPLES to trigger.sustain.requiredSamples.toLong(),
        KEY_SUSTAIN_WINDOW to trigger.sustain.window.seconds,
        KEY_COOLDOWN to trigger.cooldown.seconds,
        KEY_ACTIVE_FROM to trigger.activeHours?.startMinute?.toLong(),
        KEY_ACTIVE_TO to trigger.activeHours?.endMinute?.toLong(),
    )

    private fun encodeShield(shield: ShieldConfig): Map<String, Any?> = linkedMapOf<String, Any?>(
        // Sorted so the file is byte-stable across saves that changed nothing. A store whose
        // bytes churn for no reason is a store whose diffs cannot be reviewed.
        KEY_PACKAGES to shield.apps.packageNames.sorted(),
        KEY_DURATION to shield.duration.seconds,
        KEY_BLOCK_MESSAGE to shield.blockMessage,
        KEY_WHEN_UNAVAILABLE to shield.whenUnavailable.name,
    )

    // --- decoding -------------------------------------------------------------------------

    /**
     * Read the `version` field without decoding anything else, so an old or unknown shape does not
     * have to be decodable by the *current* schema. Same trick as iOS's `DocumentMigration.version`.
     */
    fun versionOf(text: String): Int {
        val root = RulesJson.parse(text).jsonObject()
        val version = root[KEY_VERSION] ?: throw RulesDecodeException(
            RulesDecodeException.Reason.MISSING_VERSION,
        )
        return version.jsonLong().toInt()
    }

    /**
     * Full decode: parse → migrate → build. Throws [RulesDecodeException] on anything the migration
     * chain cannot resolve; individual malformed *rules* are skipped rather than fatal.
     */
    fun decode(text: String): DecodedDocument {
        if (text.length > MAX_DOCUMENT_CHARS) {
            throw RulesDecodeException(RulesDecodeException.Reason.OVERSIZE)
        }
        val parsed = try {
            RulesJson.parse(text)
        } catch (e: RulesDecodeException) {
            throw e
        } catch (_: RuntimeException) {
            // A parser bug must not take the app down with a stack trace built from the document.
            throw RulesDecodeException(RulesDecodeException.Reason.NOT_JSON)
        }
        val root = (parsed as? Map<*, *>)
            ?: throw RulesDecodeException(RulesDecodeException.Reason.NOT_AN_OBJECT)

        @Suppress("UNCHECKED_CAST")
        val typed = root as Map<String, Any?>
        val found = (typed[KEY_VERSION] ?: throw RulesDecodeException(
            RulesDecodeException.Reason.MISSING_VERSION,
        )).jsonLong().toInt()

        val migrated = RulesDocumentMigration.migrateToCurrent(typed, found)
        return buildDocument(migrated, foundVersion = found)
    }

    /** A decoded document plus what had to be thrown away to get it. */
    data class DecodedDocument(
        val document: RulesDocument,
        val foundVersion: Int,
        val skippedRules: Int,
    )

    private fun buildDocument(root: Map<String, Any?>, foundVersion: Int): DecodedDocument {
        var skipped = 0
        val rules = (root[KEY_RULES] ?: emptyList<Any?>()).jsonArray().mapNotNull { raw ->
            try {
                decodeRule(raw.jsonObject())
            } catch (_: RulesDecodeException) {
                skipped++
                null
            } catch (_: IllegalArgumentException) {
                // `RuleId.validating` and `SustainCondition.init` both throw this shape.
                skipped++
                null
            }
        }.take(RulesDocument.MAX_RULES)

        val snoozes = (root[KEY_SNOOZES] ?: emptyList<Any?>()).jsonArray().mapNotNull { raw ->
            decodeIdAndInstant(raw, KEY_UNTIL)?.let { SnoozeRecord(it.first, it.second) }
        }
        val fired = (root[KEY_LAST_FIRED] ?: emptyList<Any?>()).jsonArray().mapNotNull { raw ->
            decodeIdAndInstant(raw, KEY_AT)?.let { FiringRecord(it.first, it.second) }
        }

        // A snooze or firing record naming a rule that no longer exists is dropped rather than
        // kept: it can never be read again, and it is a dangling timestamped record about a rule
        // the user deleted — exactly what "delete means delete" has to mean.
        val known = rules.mapTo(HashSet()) { it.id }

        return DecodedDocument(
            document = RulesDocument(
                version = RulesDocument.CURRENT_VERSION,
                rules = rules,
                snoozes = snoozes.filter { it.ruleId in known },
                lastFired = fired.filter { it.ruleId in known },
                globalPauseUntil = (root[KEY_GLOBAL_PAUSE_UNTIL])
                    ?.let { Instant.ofEpochSecond(it.jsonLong()) },
            ),
            foundVersion = foundVersion,
            skippedRules = skipped,
        )
    }

    private fun decodeIdAndInstant(raw: Any?, key: String): Pair<RuleId, Instant>? = try {
        val obj = raw.jsonObject()
        RuleId.validating(obj[KEY_RULE_ID].jsonString()) to
            Instant.ofEpochSecond(obj[key].jsonLong())
    } catch (_: RulesDecodeException) {
        null
    } catch (_: IllegalArgumentException) {
        null
    }

    private fun decodeRule(obj: Map<String, Any?>): Rule {
        val created = Instant.ofEpochSecond(obj[KEY_CREATED_AT].jsonLong())
        return Rule(
            id = RuleId.validating(obj[KEY_ID].jsonString()),
            name = UserAuthoredText.truncating(obj[KEY_NAME].jsonString()),
            isEnabled = obj[KEY_ENABLED]?.jsonBoolean() ?: true,
            trigger = decodeTrigger(obj[KEY_TRIGGER].jsonObject()),
            shield = decodeShield(obj[KEY_SHIELD].jsonObject()),
            botMessage = UserAuthoredText.truncating(
                obj[KEY_BOT_MESSAGE]?.jsonString() ?: Rule.DEFAULT_BOT_MESSAGE,
            ),
            createdAt = created,
            updatedAt = obj[KEY_UPDATED_AT]?.let { Instant.ofEpochSecond(it.jsonLong()) } ?: created,
        )
    }

    private fun decodeTrigger(obj: Map<String, Any?>): Trigger {
        val from = obj[KEY_ACTIVE_FROM]?.jsonLong()
        val to = obj[KEY_ACTIVE_TO]?.jsonLong()
        return Trigger(
            userDescription = UserAuthoredText.truncating(
                obj[KEY_USER_DESCRIPTION]?.jsonString().orEmpty(),
            ),
            keywordCues = (obj[KEY_KEYWORD_CUES] ?: emptyList<Any?>()).jsonArray()
                .mapNotNull { it as? String }
                .map(UserAuthoredText::truncating),
            sensitivity = enumOrDefault(
                Sensitivity.entries, obj[KEY_SENSITIVITY], Sensitivity.BALANCED,
            ),
            levelOverride = (obj[KEY_LEVEL_OVERRIDE] as? String)
                ?.let { name -> EscalationLevel.entries.firstOrNull { it.name == name } },
            minimumLength = enumOrDefault(
                LengthBucket.entries, obj[KEY_MINIMUM_LENGTH], LengthBucket.MEDIUM,
            ),
            sustain = SustainCondition.sanitised(
                requiredSamples = (obj[KEY_SUSTAIN_SAMPLES]?.jsonLong() ?: 2L).toInt(),
                windowSeconds = obj[KEY_SUSTAIN_WINDOW]?.jsonLong() ?: 30L,
            ),
            cooldown = Duration.ofSeconds((obj[KEY_COOLDOWN]?.jsonLong() ?: 900L).coerceAtLeast(0L)),
            activeHours = if (from != null && to != null) {
                TimeWindow.of(from.toInt(), to.toInt())
            } else {
                null
            },
        )
    }

    private fun decodeShield(obj: Map<String, Any?>): ShieldConfig = ShieldConfig(
        apps = AppSelection(
            (obj[KEY_PACKAGES] ?: emptyList<Any?>()).jsonArray()
                .mapNotNull { it as? String }
                .filter(ShieldStateCodec::isValidPackageName)
                .toSet(),
        ),
        // `decoding` applies LockoutPolicy: floor 1 min, cap 8 h, absolute ceiling 24 h (AB-3).
        duration = LockoutDuration.decoding(obj[KEY_DURATION]?.jsonLong() ?: 900L),
        // Bare `String` on Android where iOS types it `UserAuthoredText`; the truncation is
        // applied here anyway so the 500-char cap holds on both platforms. See the file header.
        blockMessage = UserAuthoredText.truncating(
            obj[KEY_BLOCK_MESSAGE]?.jsonString() ?: ShieldConfig.DEFAULT_BLOCK_MESSAGE,
        ).raw,
        whenUnavailable = enumOrDefault(
            DegradedBehavior.entries, obj[KEY_WHEN_UNAVAILABLE], DegradedBehavior.NOTIFY_AND_REFLECT,
        ),
    )

    /**
     * Unknown enum name ⇒ the shipped default, not a thrown decode.
     *
     * The asymmetry with `RuleId` (invalid ⇒ drop the rule) is deliberate. An unrecognised
     * sensitivity is recoverable — "Balanced" is a sane thing for the rule to mean — whereas an
     * unrecognised id is not, because every snooze, firing record and lockout is keyed by it.
     *
     * One value must never take this path and cannot: there is no enum here whose default fires
     * MORE readily than the value it replaces. `Sensitivity.BALANCED`'s threshold (0.78) is higher
     * than `STRICT`'s (0.55) — despite `STRICT`'s name, it is the more eager of the two (see its
     * KDoc in `Rule.kt`), so falling back to `BALANCED` narrows when the rule fires, never widens
     * it. `DegradedBehavior.NOTIFY_AND_REFLECT` is the *less* silent of its two values. A future
     * enum whose fallback would fire more often than the value it replaces must throw instead.
     */
    private fun <T : Enum<T>> enumOrDefault(values: List<T>, raw: Any?, fallback: T): T {
        val name = raw as? String ?: return fallback
        return values.firstOrNull { it.name == name } ?: fallback
    }
}

// ═══════════════════════════════════════════════════════════════════════════════════════════
// 5. MIGRATION
// ═══════════════════════════════════════════════════════════════════════════════════════════

/**
 * One step: read the untyped JSON object at version [from], return it at version [to].
 *
 * Untyped on purpose — the whole point is to handle shapes the *current* [RulesDocument] cannot
 * decode. Port of iOS's `SchemaMigration`.
 */
class SchemaMigration(
    val from: Int,
    val to: Int,
    val transform: (Map<String, Any?>) -> Map<String, Any?>,
)

/**
 * Explicit, version-chained, testable migration.
 *
 * The rule this machinery enforces, ported verbatim from iOS's `DocumentMigration.swift`: **an
 * Aura build must never silently discard a user's rules because it did not understand the file.**
 * It either migrates the file forward, or it refuses and quarantines — never "oh well, start
 * fresh" without saying so.
 *
 * There is exactly one shipped version today, so [chain] is empty. The machinery is here anyway,
 * with tests, because migration code written after the first user has data is migration code
 * written under pressure.
 */
object RulesDocumentMigration {

    /**
     * Ordered chain. Append a step whenever [RulesDocument.CURRENT_VERSION] is bumped.
     *
     * The shape a real step takes, kept as a comment rather than as dead code:
     *
     * ```
     * SchemaMigration(from = 1, to = 2) { root ->
     *     val next = LinkedHashMap(root)
     *     // v2 moved the shield's block message onto the rule
     *     next[RulesDocumentCodec.KEY_RULES] = (root[RulesDocumentCodec.KEY_RULES] as List<*>)
     *         .filterIsInstance<Map<String, Any?>>()
     *         .map { rule -> LinkedHashMap(rule).also { … } }
     *     next
     * }
     * ```
     */
    val chain: List<SchemaMigration> = emptyList()

    /**
     * Walk [root] forward to [RulesDocument.CURRENT_VERSION].
     *
     * Refuses a document from a newer build rather than reading what it can. A v2 file opened by a
     * v1 build, half-decoded and saved back, is silent data destruction on downgrade — and
     * downgrade happens routinely (a user reinstalling an older APK, a staged rollout rolled back).
     */
    fun migrateToCurrent(
        root: Map<String, Any?>,
        foundVersion: Int,
        // Injected rather than read from `chain` so a test can exercise a real multi-step walk.
        // The shipped chain is empty and will be for as long as there is one shipped version, so
        // without this parameter the only tested paths would be "no-op" and "throw" — i.e. every
        // line that actually moves a user's data forward would be untested until the day it is
        // needed. That is the specific failure this machinery exists to avoid.
        steps: List<SchemaMigration> = chain,
        target: Int = RulesDocument.CURRENT_VERSION,
    ): Map<String, Any?> {
        if (foundVersion == target) return root
        if (foundVersion > target) {
            throw RulesDecodeException(RulesDecodeException.Reason.FUTURE_VERSION)
        }

        var current = foundVersion
        var working = root
        while (current < target) {
            val step = steps.firstOrNull { it.from == current }
                ?: throw RulesDecodeException(RulesDecodeException.Reason.NO_MIGRATION_PATH)
            working = LinkedHashMap(step.transform(working)).also {
                it[RulesDocumentCodec.KEY_VERSION] = step.to.toLong()
            }
            current = step.to
        }
        return working
    }
}

// ═══════════════════════════════════════════════════════════════════════════════════════════
// 6. THE STORE
// ═══════════════════════════════════════════════════════════════════════════════════════════

/**
 * What happened on load.
 *
 * Surfaced in the UI rather than swallowed, because "your rules disappeared" with no explanation is
 * worse than an honest banner. Port of iOS's `DocumentLoadOutcome`, plus
 * [Loaded.skippedRules] which iOS has no equivalent of (see [RulesDocumentCodec]'s header on
 * partial recovery).
 */
sealed class RuleLoadOutcome {

    /** No document on disk. A new install, or the user erased everything. */
    data object FreshInstall : RuleLoadOutcome()

    data class Loaded(val skippedRules: Int = 0) : RuleLoadOutcome()

    data class Migrated(val from: Int, val to: Int, val skippedRules: Int = 0) : RuleLoadOutcome()

    /**
     * The document could not be decoded. It has been quarantined — **not deleted** — and a fresh
     * document is in use. The user is told, and offered a way to discard the quarantine.
     */
    data class RecoveredFromCorruption(val reason: RulesDecodeException.Reason) : RuleLoadOutcome()

    /**
     * The file came from a newer build. Aura refuses to touch it and runs read-only, so a
     * downgraded APK cannot destroy data written by a newer one.
     */
    data class RefusedFutureVersion(val supported: Int) : RuleLoadOutcome()

    /** Whether the UI should say something. */
    val isProblem: Boolean
        get() = when (this) {
            is RecoveredFromCorruption, is RefusedFutureVersion -> true
            is Loaded -> skippedRules > 0
            is Migrated -> skippedRules > 0
            FreshInstall -> false
        }
}

/**
 * The rules store, as the rest of the app sees it.
 *
 * Deliberately narrow. There is no `observe()`, no `Flow`, and no listener registry: the IME reads
 * on its own sampling pass, the editor writes on a button press, and a reactive layer between them
 * would be machinery in the process the keyboard's latency depends on, for a file that changes when
 * a human taps Save.
 */
interface RuleStoring {

    fun load(): Loaded

    /** Replace the document. The [RulesDocument.version] written is always the current one. */
    fun save(document: RulesDocument)

    /**
     * Read-modify-write. The only safe way to change one field, because [save] writes the whole
     * document and two callers doing load-then-save can lose each other's edit.
     */
    fun update(transform: (RulesDocument) -> RulesDocument): RulesDocument

    /** "Delete all my data". Removes the document and any quarantine. */
    fun erase()

    /**
     * The exported bytes are *exactly* the persisted bytes. The export cannot show less than is
     * stored, which is what makes it a transparency feature rather than a curated summary.
     */
    fun exportJson(): String

    val hasQuarantinedDocument: Boolean

    fun discardQuarantine()

    data class Loaded(val document: RulesDocument, val outcome: RuleLoadOutcome)
}

/**
 * The pure implementation. Everything except the bytes.
 *
 * This class — load, migrate, recover, quarantine, save, erase, export — is fully unit-tested on a
 * Linux box with no Android SDK, against [InMemoryRulesFileStore]. That is the entire reason
 * [RulesFileStoring] exists as a seam.
 *
 * ## No cache, deliberately
 *
 * [load] hits the file every time. The obvious optimisation — hold the document in memory and
 * serve it — is a staleness bug waiting for the first person who writes from a second entry point,
 * and the cost it saves is a few-kilobyte read on a background dispatcher, on a pass that has just
 * run a Naive Bayes classifier over a text buffer. If profiling ever says otherwise, the fix is an
 * mtime check in `:app`'s file store, not a cache here.
 */
class RulesDocumentStore(private val files: RulesFileStoring) : RuleStoring {

    /**
     * Set after a future-version refusal, so a downgraded build cannot overwrite a newer file.
     * Cleared by [erase] only — the user explicitly discarding everything is the one action that
     * legitimately supersedes a newer document.
     */
    var isReadOnly: Boolean = false
        private set

    private val lock = Any()

    override fun load(): RuleStoring.Loaded = synchronized(lock) {
        val raw = try {
            files.read()
        } catch (_: RulesStoreException) {
            // Unreadable is not corrupt: there is nothing to quarantine and nothing to recover
            // from, and overwriting on the next save would destroy a file that might be fine.
            isReadOnly = true
            return@synchronized RuleStoring.Loaded(
                RulesDocument.empty,
                RuleLoadOutcome.RecoveredFromCorruption(RulesDecodeException.Reason.NOT_JSON),
            )
        }

        if (raw.isNullOrBlank()) {
            return@synchronized RuleStoring.Loaded(RulesDocument.empty, RuleLoadOutcome.FreshInstall)
        }

        val decoded = try {
            RulesDocumentCodec.decode(raw)
        } catch (e: RulesDecodeException) {
            if (e.reason == RulesDecodeException.Reason.FUTURE_VERSION) {
                isReadOnly = true
                return@synchronized RuleStoring.Loaded(
                    RulesDocument.empty,
                    RuleLoadOutcome.RefusedFutureVersion(RulesDocument.CURRENT_VERSION),
                )
            }
            quarantine(raw)
            return@synchronized RuleStoring.Loaded(
                RulesDocument.empty,
                RuleLoadOutcome.RecoveredFromCorruption(e.reason),
            )
        }

        // Anything was dropped ⇒ keep the original bytes before the next save overwrites them.
        if (decoded.skippedRules > 0) quarantine(raw)

        val outcome = if (decoded.foundVersion != RulesDocument.CURRENT_VERSION) {
            RuleLoadOutcome.Migrated(
                from = decoded.foundVersion,
                to = RulesDocument.CURRENT_VERSION,
                skippedRules = decoded.skippedRules,
            )
        } else {
            RuleLoadOutcome.Loaded(skippedRules = decoded.skippedRules)
        }
        RuleStoring.Loaded(decoded.document, outcome)
    }

    override fun save(document: RulesDocument) {
        synchronized(lock) {
            if (isReadOnly) return
            files.write(
                RulesDocumentCodec.encode(
                    document.copy(
                        version = RulesDocument.CURRENT_VERSION,
                        rules = document.rules.take(RulesDocument.MAX_RULES),
                    ),
                ),
            )
        }
    }

    override fun update(transform: (RulesDocument) -> RulesDocument): RulesDocument =
        synchronized(lock) {
            // `load()` re-enters the lock; `synchronized` is reentrant on the JVM and on ART.
            val next = transform(load().document)
            save(next)
            next
        }

    override fun erase() {
        synchronized(lock) {
            files.delete()
            isReadOnly = false
        }
    }

    override fun exportJson(): String = synchronized(lock) {
        files.read().orEmpty().ifBlank { RulesDocumentCodec.encode(RulesDocument.empty) }
    }

    override val hasQuarantinedDocument: Boolean get() = files.hasQuarantine()

    override fun discardQuarantine() {
        files.discardQuarantine()
    }

    private fun quarantine(raw: String) {
        try {
            files.quarantine(raw)
        } catch (_: RulesStoreException) {
            // Nothing further to do. Failing the load because the *backup* could not be written
            // would turn a recoverable problem into an unusable app.
        }
    }
}

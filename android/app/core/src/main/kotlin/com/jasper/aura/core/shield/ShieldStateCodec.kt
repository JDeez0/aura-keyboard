package com.jasper.aura.core.shield

import com.jasper.aura.core.signal.RuleId
import java.time.Instant

/**
 * Serialisation for [ShieldState], as a pure function so the schema's guarantees are testable.
 *
 * ## Why a hand-written format rather than Proto DataStore or kotlinx.serialization
 *
 * `docs/android/architecture-sketch.md` §2.5 originally proposed Proto DataStore, on the grounds
 * that "the IME never writes text — enforce with a schema that has no string field for message
 * content — structural, not policy". The goal is right; the mechanism was chosen before anyone
 * looked at what the shield state actually contains.
 *
 * Three reasons this is a text format instead:
 *
 *  1. **Proto DataStore needs the protobuf Gradle plugin and codegen**, which pulls a build-time
 *    dependency and a generated-source directory into the module that also contains the IME.
 *    `docs/audits/threat-model.md` T5's rule for the keyboard target is "zero third-party
 *    dependencies — not 'audited dependencies', zero". A serialisation library is a dependency.
 *  2. **A proto `string` field is still a string.** Proto's type system stops a *typo*; it does
 *    not stop someone adding `optional string last_message = 7;`. The guarantee has to come from
 *    a validating parser, and once you have a validating parser the wire format is a detail.
 *  3. **This format is auditable by reading it.** Someone investigating "what does Aura keep on
 *    disk" can `cat` the file. That is worth more than a compact encoding for a file that holds
 *    at most three records.
 *
 * ## The schema, and what makes it structurally incapable of holding typed text
 *
 * One record per line, five tab-separated fields, in a fixed order:
 *
 * ```
 * v1<TAB>ruleId<TAB>startedAtEpochSeconds<TAB>endsAtEpochSeconds<TAB>pkg,pkg,pkg
 * ```
 *
 * The **block message is not stored**. It is a property of the rule, and the rule lives in the
 * rules store; duplicating it here would put user-authored prose into the file the blocking
 * service reads on every poll. The block screen looks it up by [ActiveLockout.ruleId].
 *
 * Every field is validated on read:
 *
 *  * `ruleId` must satisfy [RuleId.validating] — `[a-z0-9-]`, ≤ 64 chars.
 *  * the timestamps must parse as `Long`.
 *  * every package name must match [isValidPackageName] — reverse-DNS, ≤ 255 chars.
 *
 * A line that fails any check is **dropped, not repaired and not thrown on**. A corrupt shield
 * store must degrade to "nothing is blocked", which is the safe direction: the alternative is an
 * app that refuses to start because a lockout record is malformed, while the user is locked out.
 *
 * There is no field, anywhere in the grammar, that can hold a space — let alone a sentence.
 */
object ShieldStateCodec {

    private const val VERSION = "v1"
    private const val FIELD_SEPARATOR = '\t'
    private const val PACKAGE_SEPARATOR = ','

    /** Placeholder used when a lockout is read back but its rule's message is not available. */
    const val MESSAGE_NOT_STORED: String = ""

    fun encode(state: ShieldState): String = buildString {
        for (lockout in state.lockouts) {
            append(VERSION).append(FIELD_SEPARATOR)
            append(lockout.ruleId.raw).append(FIELD_SEPARATOR)
            append(lockout.startedAt.epochSecond).append(FIELD_SEPARATOR)
            append(lockout.endsAt.epochSecond).append(FIELD_SEPARATOR)
            append(lockout.apps.packageNames.sorted().joinToString(PACKAGE_SEPARATOR.toString()))
            append('\n')
        }
    }

    /**
     * Parse, dropping anything that does not validate.
     *
     * @param now used to drop already-expired records at read time, so an app that was killed for
     *   a week does not come back holding a stale lockout.
     */
    fun decode(text: String, now: Instant): ShieldState {
        val lockouts = text.lineSequence()
            .mapNotNull(::decodeLine)
            .filter { it.isActiveAt(now) }
            .take(ShieldState.MAX_CONCURRENT_LOCKOUTS)
            .toList()
        return ShieldState(lockouts)
    }

    private fun decodeLine(line: String): ActiveLockout? {
        if (line.isBlank()) return null
        val fields = line.split(FIELD_SEPARATOR)
        if (fields.size != 5) return null
        if (fields[0] != VERSION) return null

        val ruleId = try {
            RuleId.validating(fields[1])
        } catch (_: IllegalArgumentException) {
            return null
        }

        val startedAt = fields[2].toLongOrNull() ?: return null
        val endsAt = fields[3].toLongOrNull() ?: return null
        if (endsAt <= startedAt) return null

        // The clamp is applied on read as well as on write. A hand-edited file, a restored
        // backup, or a future migration cannot smuggle in a lockout longer than policy allows —
        // this is the Android equivalent of `LockoutDuration.init(from: decoder)` clamping on iOS.
        val clamped = LockoutDuration.decoding(endsAt - startedAt)

        val packages = fields[4]
            .split(PACKAGE_SEPARATOR)
            .filter { it.isNotEmpty() }
            .filter(::isValidPackageName)
            .toSet()
        if (packages.isEmpty()) return null

        return ActiveLockout(
            ruleId = ruleId,
            apps = AppSelection(packages),
            startedAt = Instant.ofEpochSecond(startedAt),
            endsAt = Instant.ofEpochSecond(startedAt).plus(clamped.duration),
            blockMessage = MESSAGE_NOT_STORED,
        )
    }

    /**
     * Reverse-DNS package name, as the platform defines one.
     *
     * Segments of `[A-Za-z0-9_]` starting with a letter or underscore, at least two segments,
     * ≤ 255 characters total. Deliberately slightly stricter than the platform (which permits
     * some legacy shapes): a package name that this rejects simply cannot be shielded, which is a
     * coverage bug, whereas a permissive parser is a hole in the "no free text on disk" claim.
     */
    fun isValidPackageName(candidate: String): Boolean {
        if (candidate.isEmpty() || candidate.length > 255) return false
        val segments = candidate.split('.')
        if (segments.size < 2) return false
        return segments.all { segment ->
            segment.isNotEmpty() &&
                (segment[0].isLetter() || segment[0] == '_') &&
                segment.all { it.isLetterOrDigit() || it == '_' }
        }
    }
}

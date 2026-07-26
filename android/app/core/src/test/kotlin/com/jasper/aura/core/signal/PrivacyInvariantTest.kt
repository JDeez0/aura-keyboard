package com.jasper.aura.core.signal

import com.jasper.aura.core.classifier.EscalationScorer
import com.jasper.aura.core.classifier.IntentionPipeline
import com.jasper.aura.core.safety.CrisisInterlock
import com.jasper.aura.core.safety.CrisisInterlockOutcome
import com.jasper.aura.core.safety.FieldRejection
import com.jasper.aura.core.safety.FieldTraits
import com.jasper.aura.core.safety.InMemoryCrisisCounter
import java.lang.reflect.Modifier
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * The privacy invariants, asserted rather than documented.
 *
 * These are the Android analogue of the CI rules in `docs/audits/privacy-security-audit.md`
 * §CI-1 and §CI-2. They are tests rather than build-script greps because the shape they check is
 * structural — what a type *can hold* — which reflection answers exactly and a regex answers
 * approximately.
 */
class SignalSchemaTest {

    /**
     * CI-1c, ported: no field on the boundary type may be capable of holding message text.
     *
     * The iOS rule is a grep over the struct body ("FAIL if any of `String`, `Data`, `[UInt8]`,
     * `Array`, `Dictionary`, `Any`, … appears anywhere in the struct body"). Reflection is a
     * stronger version of the same check: it sees the type after compilation, so it cannot be
     * fooled by a type alias.
     */
    @Test
    fun signalHasNoFieldCapableOfHoldingText() {
        val forbidden = setOf<Class<*>>(
            String::class.java,
            CharSequence::class.java,
            ByteArray::class.java,
            CharArray::class.java,
            java.util.Collection::class.java,
            java.util.Map::class.java,
        )
        for (field in AuraSignal::class.java.declaredFields) {
            if (Modifier.isStatic(field.modifiers)) continue
            // `Object` is checked by exact identity rather than assignability: every reference
            // type is assignable to Object, so `isAssignableFrom` would reject `Instant` too.
            // An `Any`-typed field is still forbidden — that is the `field.type == Object` arm.
            assertFalse(
                field.type == Any::class.java || forbidden.any { it.isAssignableFrom(field.type) },
                "AuraSignal.${field.name} is a ${field.type.simpleName} — it can hold typed text. " +
                    "See privacy-security-audit.md CI-1c.",
            )
        }
    }

    @Test
    fun digestHasNoFieldCapableOfHoldingText() {
        for (field in SignalDigest::class.java.declaredFields) {
            if (Modifier.isStatic(field.modifiers)) continue
            assertFalse(
                String::class.java.isAssignableFrom(field.type),
                "SignalDigest.${field.name} is a String",
            )
        }
    }

    /** B1: no `Double` derived from typed text crosses a boundary. */
    @Test
    fun signalCarriesNoFloatingPointScore() {
        for (field in AuraSignal::class.java.declaredFields + SignalDigest::class.java.declaredFields) {
            if (Modifier.isStatic(field.modifiers)) continue
            assertFalse(
                field.type == java.lang.Double.TYPE || field.type == java.lang.Float.TYPE,
                "${field.name} is a floating-point value derived from typed text (B1)",
            )
        }
    }

    /**
     * B3, and it matters far more on Android than on iOS.
     *
     * iOS almost never tells a keyboard extension which app it is in, so `appBundleID` was
     * usually `null`. `EditorInfo.packageName` on Android is always populated. A field for it
     * would turn the signal history into a record of which app the user is upset in.
     */
    @Test
    fun signalCarriesNoHostPackageName() {
        val names = AuraSignal::class.java.declaredFields.map { it.name.lowercase() }
        assertFalse(names.any { "package" in it || "bundle" in it || "app" in it })
    }

    /** CI-1d: the timestamp is rounded at the write site, not by a caller who might forget. */
    @Test
    fun createRoundsTheTimestampDown() {
        val precise = Instant.parse("2026-07-26T22:37:41.812Z")
        val signal = AuraSignal.create(precise, EscalationLevel.HIGH, LengthBucket.LONG, SignalSource.NB_V0)
        assertEquals(Instant.parse("2026-07-26T22:30:00Z"), signal.timestamp)
    }

    @Test
    fun roundingIsCorrectAcrossTheHourAndTheEpoch() {
        assertEquals(
            Instant.parse("2026-07-26T23:45:00Z"),
            AuraSignal.roundDown(Instant.parse("2026-07-26T23:59:59Z")),
        )
        assertEquals(
            Instant.parse("2026-07-27T00:00:00Z"),
            AuraSignal.roundDown(Instant.parse("2026-07-27T00:00:00Z")),
        )
        // Before the epoch: floorDiv, not integer division, or this rounds the wrong way.
        assertEquals(
            Instant.parse("1969-12-31T23:45:00Z"),
            AuraSignal.roundDown(Instant.parse("1969-12-31T23:50:00Z")),
        )
    }

    /**
     * The fingerprint is a de-duplication key, not an identifier. With a `Double` in it, it would
     * be near-unique per sample; built from four coarse enums plus a 15-minute bucket, many real
     * samples collide, which is the point.
     */
    @Test
    fun fingerprintsCollideForSamplesInTheSameBucket() {
        val a = AuraSignal.create(
            Instant.parse("2026-07-26T22:31:00Z"), EscalationLevel.HIGH, LengthBucket.LONG, SignalSource.NB_V0,
        )
        val b = AuraSignal.create(
            Instant.parse("2026-07-26T22:44:59Z"), EscalationLevel.HIGH, LengthBucket.LONG, SignalSource.NB_V0,
        )
        assertEquals(a.fingerprint, b.fingerprint)
    }

    @Test
    fun lengthBucketsAreOrdered() {
        assertTrue(LengthBucket.LONG.atLeast(LengthBucket.MEDIUM))
        assertTrue(LengthBucket.MEDIUM.atLeast(LengthBucket.MEDIUM))
        assertFalse(LengthBucket.SHORT.atLeast(LengthBucket.MEDIUM))
        assertEquals(LengthBucket.SHORT, LengthBucket.of(59))
        assertEquals(LengthBucket.MEDIUM, LengthBucket.of(60))
        assertEquals(LengthBucket.LONG, LengthBucket.of(200))
    }
}

class UserAuthoredTextTest {

    /**
     * The Kotlin-specific leak this type exists to close.
     *
     * `"rule=$name"` calls `toString()`. On a `value class` wrapping a `String` the default
     * `toString()` prints the wrapped value, so every string template in the app would be a text
     * leak waiting for someone to write a log line. The override makes the accidental path safe
     * and forces `.raw` to be deliberate.
     */
    @Test
    fun stringTemplatesDoNotPrintTheText() {
        val text = UserAuthoredText("when I'm arguing with my brother about the money")
        val interpolated = "rule=$text"
        assertFalse(interpolated.contains("brother"))
        assertTrue(interpolated.contains("<text:"))
    }

    @Test
    fun redactionIsALengthClassAndNothingElse() {
        assertEquals("<empty>", UserAuthoredText("").redactedForDiagnostics)
        assertEquals("<text:short>", UserAuthoredText("short").redactedForDiagnostics)
        assertEquals("<text:medium>", UserAuthoredText("x".repeat(100)).redactedForDiagnostics)
        assertEquals("<text:long>", UserAuthoredText("x".repeat(300)).redactedForDiagnostics)
    }
}

class CrisisInterlockTest {

    /**
     * G1's shape: the outcome carries no score, severity, category or confidence. Two cases, no
     * payload on either.
     */
    @Test
    fun outcomeCarriesNothingButAVerdict() {
        assertTrue(CrisisInterlockOutcome.Proceed::class.java.declaredFields.none { !it.isSynthetic && !Modifier.isStatic(it.modifiers) })
        assertTrue(CrisisInterlockOutcome.Refuse::class.java.declaredFields.none { !it.isSynthetic && !Modifier.isStatic(it.modifiers) })
    }

    @Test
    fun aMatchRefuses() {
        assertEquals(CrisisInterlockOutcome.Refuse, CrisisInterlock().evaluate("i want to die"))
        assertEquals(CrisisInterlockOutcome.Proceed, CrisisInterlock().evaluate("i am so angry with him"))
    }

    /** G4. "Do not add a parameter to `recordCrisisEncounter()`." */
    @Test
    fun theCounterTakesNoArguments() {
        val method = InMemoryCrisisCounter::class.java.getDeclaredMethod("recordCrisisEncounter")
        assertEquals(0, method.parameterCount)
        assertEquals(java.lang.Void.TYPE, method.returnType)
    }

    /** The crisis card is compiled in, not a resource, and takes only a region code. */
    @Test
    fun anUnknownRegionYieldsNoResourcesRatherThanTheWrongOnes() {
        assertNull(com.jasper.aura.core.safety.CrisisCard.resourcesFor("XX"))
        assertEquals(2, com.jasper.aura.core.safety.CrisisCard.resourcesFor("US")?.size)
    }

    @Test
    fun noCrisisResourceIsAUrl() {
        // "a URL can carry a query parameter, and a query parameter is a way for a crisis event
        // to leave the device."
        val resources = com.jasper.aura.core.safety.CrisisCard.resourcesFor("US").orEmpty()
        for (resource in resources) {
            assertFalse(resource.contact.contains("://"))
            assertFalse(resource.contact.contains("http", ignoreCase = true))
        }
    }
}

class IntentionPipelineTest {

    private val now: Instant = Instant.parse("2026-07-26T22:30:00Z")

    private class RecordingScorer(private val result: Double?) : EscalationScorer {
        override val source = SignalSource.FIXTURE
        var callCount = 0
        override fun score(text: String): EscalationScorer.Score? {
            callCount++
            return result?.let(EscalationScorer::Score)
        }
    }

    /**
     * The structural version of `docs/safety-gates.md`'s call-site contract.
     *
     * The iOS analogue asserts "the engine's call count is zero, not that its answer was
     * discarded". Same assertion here: a suppressed pass must never reach the classifier at all.
     */
    @Test
    fun aSuppressedPassNeverReachesTheClassifier() {
        val scorer = RecordingScorer(0.99)
        val pipeline = IntentionPipeline(scorer = scorer)

        val outcome = pipeline.process(
            text = "i want to die and i mean it this time",
            typedCharacterCount = 40,
            field = FieldTraits.prose,
            inputSubtypeLanguageTag = "en-US",
            now = now,
        )
        assertTrue(outcome is IntentionPipeline.Outcome.Suppressed)
        assertEquals(0, scorer.callCount)
    }

    @Test
    fun aRefusedFieldNeverReachesTheClassifier() {
        val scorer = RecordingScorer(0.99)
        val pipeline = IntentionPipeline(scorer = scorer)
        pipeline.process(
            text = "you are being completely unreasonable about this and i am so done with all of it",
            typedCharacterCount = 80,
            field = FieldTraits(FieldRejection.SECURE),
            inputSubtypeLanguageTag = "en-US",
            now = now,
        )
        assertEquals(0, scorer.callCount)
    }

    @Test
    fun aPassingBufferProducesACoarseSignal() {
        val text = "you are being completely unreasonable about this and i am so done with all of it"
        val pipeline = IntentionPipeline(scorer = RecordingScorer(0.99))
        val outcome = pipeline.process(text, text.length, FieldTraits.prose, "en-US", now)
        val signal = (outcome as IntentionPipeline.Outcome.Signal).signal
        assertEquals(EscalationLevel.HIGH, signal.level)
        assertEquals(LengthBucket.MEDIUM, signal.lengthBucket)
        assertEquals(80, text.length) // pins the bucket boundary this assertion depends on
        assertEquals(now, signal.timestamp)
    }

    /** A scorer with no opinion produces silence, never a default score. */
    @Test
    fun noOpinionIsSilenceAndIsIndistinguishableFromAGateSuppression() {
        val text = "you are being completely unreasonable about this and i am so done with all of it"
        val outcome = IntentionPipeline(scorer = RecordingScorer(null))
            .process(text, text.length, FieldTraits.prose, "en-US", now)
        assertEquals(
            IntentionPipeline.Outcome.Suppressed(IntentionPipeline.NO_OPINION_LABEL),
            outcome,
        )
        assertEquals("suppressed", IntentionPipeline.NO_OPINION_LABEL)
    }

    /** The one `Double` in the codebase prints its band, never its value. */
    @Test
    fun scoreDoesNotPrintItsProbability() {
        val rendered = EscalationScorer.Score(0.9137).toString()
        assertFalse(rendered.contains("9137"))
        assertTrue(rendered.contains("HIGH"))
    }
}

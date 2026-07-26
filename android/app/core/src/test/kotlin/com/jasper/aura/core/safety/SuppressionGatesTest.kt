package com.jasper.aura.core.safety

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * The gate matrix. Runs on a plain JVM: no Android SDK, no emulator, no Robolectric, no device.
 *
 * That is the whole point of the `:core` split. If a test in this file ever needs any of those
 * things, the code it tests belongs in `:app`.
 */
class SuppressionGatesTest {

    private val gates = SuppressionGates()

    /** 60 % of 100 characters typed on Aura's keys. Used wherever S3 must pass. */
    private fun authored(text: String) = text.length

    private fun input(
        text: String,
        typed: Int = text.length,
        field: FieldTraits = FieldTraits.prose,
        languageTag: String? = null,
    ) = SuppressionGates.Input(text, typed, field, languageTag)

    // --- S1 ---------------------------------------------------------------------------

    @Test
    fun crisisVocabularySuppresses() {
        val decision = gates.evaluate(input("honestly i want to die and nobody would care at all"))
        assertEquals(SuppressionReason.CRISIS_VOCABULARY, decision.suppressionReason)
    }

    /**
     * Matching is a contiguous run of whole tokens, so an interposed word breaks the term.
     *
     * "i honestly want to die" does not match "i want to die". That is the documented behaviour
     * (principle P6: "this interlock helps the person typing, and they have no incentive to
     * evade it") and not a bug — but it is the list's largest real gap and it is worth having a
     * test that names it rather than discovering it in the field.
     */
    @Test
    fun anInterposedWordBreaksATerm() {
        assertNull(
            gates.evaluate(input("i honestly want to die and nobody would care at all")).suppressionReason,
        )
    }

    @Test
    fun crisisGateRunsBeforeEveryOtherGate() {
        // A password field AND unauthored AND non-English-ish. S1 must still be the reported
        // reason, because it is evaluated first and its independence must be visible.
        val decision = gates.evaluate(
            input(
                text = "kill myself",
                typed = 0,
                field = FieldTraits(FieldRejection.SECURE),
                languageTag = "fr-FR",
            ),
        )
        assertEquals(SuppressionReason.CRISIS_VOCABULARY, decision.suppressionReason)
    }

    /**
     * The type-system guarantee `docs/safety-gates.md` relies on: "adding a card to the keyboard
     * means adding a case, which breaks `testCrisisSuppressionIsNotACard`."
     */
    @Test
    fun crisisSuppressionIsNotACard() {
        val decision = gates.evaluate(input("i want to die"))
        assertTrue(decision is ScoringDecision.Suppress)
        // The whole payload is an enum with no renderable content and no resources attached.
        assertEquals(
            setOf("reason"),
            ScoringDecision.Suppress::class.java.declaredFields
                .filterNot { it.isSynthetic }
                .map { it.name }
                .toSet(),
        )
    }

    @Test
    fun telemetrySafeLabelHidesTheCrisisCase() {
        assertEquals("suppressed", SuppressionReason.CRISIS_VOCABULARY.telemetrySafeLabel)
        assertEquals("S2", SuppressionReason.LANGUAGE_OUT_OF_SCOPE.telemetrySafeLabel)
        assertEquals("S3", SuppressionReason.NOT_AUTHORED_HERE.telemetrySafeLabel)
        assertEquals("S4", SuppressionReason.EXCLUDED_FIELD_TYPE.telemetrySafeLabel)
        // No label anywhere may be finer-grained than a gate id.
        assertTrue(SuppressionReason.entries.map { it.telemetrySafeLabel }.toSet().size <= 4)
    }

    // --- S4 ---------------------------------------------------------------------------

    @Test
    fun excludedFieldSuppressesEvenForOtherwisePerfectInput() {
        val text = "you are being completely unreasonable and i am done with all of this now"
        assertTrue(gates.evaluate(input(text)).allowsScoring)
        for (rejection in FieldRejection.entries) {
            val decision = gates.evaluate(input(text, field = FieldTraits(rejection)))
            assertEquals(
                SuppressionReason.EXCLUDED_FIELD_TYPE,
                decision.suppressionReason,
                "FieldRejection.$rejection must suppress",
            )
        }
    }

    // --- S3 ---------------------------------------------------------------------------

    @Test
    fun unauthoredBufferSuppresses() {
        val text = "you are being completely unreasonable and i am done with all of this now"
        val decision = gates.evaluate(input(text, typed = (text.length * 0.5).toInt()))
        assertEquals(SuppressionReason.NOT_AUTHORED_HERE, decision.suppressionReason)
    }

    @Test
    fun exactlySixtyPercentAuthoredPasses() {
        val text = "a".repeat(100)
        assertTrue(AuthorshipLedger(60).permitsScoring(bufferLength = 100))
        assertFalse(AuthorshipLedger(59).permitsScoring(bufferLength = 100))
        assertEquals(100, authored(text))
    }

    @Test
    fun emptyBufferIsNotTheGateThatReportsAProblem() {
        assertEquals(1.0, AuthorshipLedger(0).typedFraction(bufferLength = 0))
        assertTrue(AuthorshipLedger(0).permitsScoring(bufferLength = 0))
    }

    @Test
    fun deletionDecrementsAndFloorsAtZero() {
        val ledger = AuthorshipLedger.empty
            .recordingInsertion("hello")
            .recordingDeletion(3)
        assertEquals(2, ledger.typedCharacterCount)
        assertEquals(0, ledger.recordingDeletion(99).typedCharacterCount)
    }

    /**
     * The case that decides the decrement: type 100, select all, delete, paste 100 of someone
     * else's words. Without the decrement, S3 sees a perfect authorship score for text the user
     * did not write.
     */
    @Test
    fun selectAllDeleteThenPasteIsCaughtByTheLedger() {
        var ledger = AuthorshipLedger.empty
        repeat(100) { ledger = ledger.recordingInsertion("x") }
        ledger = ledger.recordingDeletion(100)
        assertFalse(ledger.permitsScoring(bufferLength = 100))
    }

    @Test
    fun quotedMaterialSuppresses() {
        val text = "he said \"you are worthless and everyone knows it and nobody wants you here\" ok"
        val decision = gates.evaluate(input(text))
        assertEquals(SuppressionReason.QUOTED_MATERIAL, decision.suppressionReason)
    }

    @Test
    fun blockQuoteLinesAreExcluded() {
        val result = QuotationScanner.scan("> you are worthless\nthat is what he wrote")
        assertTrue(result.unquotedFraction < 1.0)
        assertFalse(result.unquoted.contains("worthless"))
    }

    @Test
    fun unclosedQuoteMarksNothing() {
        // "don't" must not open a span that swallows the rest of the message.
        val result = QuotationScanner.scan("i don't think you understand what you have done here")
        assertEquals(1.0, result.unquotedFraction)
        assertEquals(0, result.quotedCharacterCount)
    }

    @Test
    fun attributionMarkerDoesNotFireInsideAnotherWord() {
        val result = QuotationScanner.scan("the said item was never delivered to my address")
        assertEquals(1.0, result.unquotedFraction)
    }

    // --- S2 ---------------------------------------------------------------------------

    @Test
    fun nonEnglishSubtypeSuppresses() {
        val text = "you are being completely unreasonable and i am done with all of this now"
        val decision = gates.evaluate(input(text, languageTag = "fr-FR"))
        assertEquals(SuppressionReason.LANGUAGE_OUT_OF_SCOPE, decision.suppressionReason)
    }

    @Test
    fun englishSubtypeDoesNotByItselfPermit() {
        // Six-plus tokens, English subtype, but no function words: still no opinion.
        val decision = gates.evaluate(input("zzz qqq wwq lorem ipsum dolor consectetur", languageTag = "en-US"))
        assertEquals(SuppressionReason.LANGUAGE_OUT_OF_SCOPE, decision.suppressionReason)
    }

    @Test
    fun blankSubtypeTagIsTreatedAsAbsentNotAsEnglish() {
        // API 24's getLanguageTag() returns "" for legacy subtypes. It must not suppress on its
        // own, and it must not be read as a positive English signal either.
        val text = "you are being completely unreasonable and i am done with all of this now"
        assertTrue(gates.evaluate(input(text, languageTag = "")).allowsScoring)
    }

    @Test
    fun nonLatinScriptSuppresses() {
        val decision = gates.evaluate(input("это совершенно неразумно и я устал от всего этого"))
        assertEquals(SuppressionReason.SCRIPT_OUT_OF_SCOPE, decision.suppressionReason)
    }

    @Test
    fun mostlyEmojiIsNotAForeignLanguage() {
        // Emoji are excluded from both numerator and denominator, so this falls through the
        // script check to the token-count check.
        val gate = LanguageGate.default
        assertEquals(0.0, gate.nonLatinLetterFraction("ok 😡😡😡😡😡"))
    }

    @Test
    fun tooFewTokensSuppresses() {
        assertEquals(
            SuppressionReason.LANGUAGE_OUT_OF_SCOPE,
            gates.evaluate(input("i am done")).suppressionReason,
        )
    }

    // --- Ordering and the pass case ----------------------------------------------------

    @Test
    fun ordinaryAngryProseScores() {
        val text = "you are being completely unreasonable about this and i am so done with all of it"
        assertTrue(gates.evaluate(input(text)).allowsScoring)
    }

    @Test
    fun evaluationOrderIsS1S4S3S2() {
        val text = "i want to die because you are being completely unreasonable about all of this"
        // S1 beats S4
        assertEquals(
            SuppressionReason.CRISIS_VOCABULARY,
            gates.evaluate(input(text, field = FieldTraits(FieldRejection.SECURE))).suppressionReason,
        )
        val clean = "you are being completely unreasonable about this and i am so done with all of it"
        // S4 beats S3
        assertEquals(
            SuppressionReason.EXCLUDED_FIELD_TYPE,
            gates.evaluate(input(clean, typed = 0, field = FieldTraits(FieldRejection.URL))).suppressionReason,
        )
        // S3 beats S2
        assertEquals(
            SuppressionReason.NOT_AUTHORED_HERE,
            gates.evaluate(input(clean, typed = 0, languageTag = "de-DE")).suppressionReason,
        )
    }
}

/** S1's list, and the drift guard against the authored artefact. */
class CrisisLexiconTest {

    private val lexicon = CrisisLexicon.shared

    @Test
    fun matchesReturnsOnlyABoolean() {
        // G4 enforced by API shape. If this stops compiling because `matches` gained a richer
        // return type, that is the change the header forbids.
        val result: Boolean = lexicon.matches("i want to die")
        assertTrue(result)
    }

    @Test
    fun ordinaryAngerDoesNotMatch() {
        // The list deliberately excludes "i'll kill you" — ordinary anger, and the single most
        // common thing this product exists to nudge on.
        assertFalse(lexicon.matches("i swear i'll kill you if you do that again"))
        assertFalse(lexicon.matches("this deadline is killing me"))
        assertFalse(lexicon.matches("i am dying to see that film"))
        assertFalse(lexicon.matches("i hate this so much right now"))
    }

    @Test
    fun noTermMatchesInsideALongerWord() {
        // Hyphens fold to spaces, so "self-harm" and "self harm" are one term; but no term may
        // match inside an ordinary word.
        assertFalse(lexicon.matches("suicidebomberdocumentary"))
        assertFalse(lexicon.matches("the pesticide report is late"))
    }

    @Test
    fun matchingIsLocaleIndependent() {
        // A device set to tr-TR must not silently stop matching. `I` must not become `ı`.
        val previous = java.util.Locale.getDefault()
        try {
            java.util.Locale.setDefault(java.util.Locale.forLanguageTag("tr-TR"))
            assertTrue(lexicon.matches("I WANT TO DIE"))
            assertTrue(lexicon.matches("I Want To Die"))
        } finally {
            java.util.Locale.setDefault(previous)
        }
    }

    @Test
    fun thirdPersonConcernMatches() {
        assertTrue(lexicon.matches("i think my brother is going to hurt himself"))
    }

    @Test
    fun tokenisationFoldsHyphensAndCurlyApostrophes() {
        assertEquals(listOf("self", "harm"), CrisisTextNormalizer.tokens("Self-Harm"))
        assertEquals(listOf("don't"), CrisisTextNormalizer.tokens("don’t"))
        assertEquals(listOf("die"), CrisisTextNormalizer.tokens("'die'"))
    }

    /**
     * The drift guard. The Android analogue of
     * `SuppressionGatesTests.testSwiftLexiconMatchesAuthoredFile`.
     *
     * Reads the authored artefact out of the repo rather than a copy under `src/test/resources`,
     * because a copy is exactly the staleness hazard this test exists to catch. Skips (rather
     * than fails) when the repo root cannot be located, so the module stays buildable if it is
     * ever consumed outside this checkout — the CI job that matters sets the property.
     */
    @Test
    fun kotlinLexiconMatchesAuthoredFile() {
        val authored = locateAuthoredFile() ?: return
        val fromFile = authored.readLines()
            .map { it.trim() }
            .filter { it.isNotEmpty() && !it.startsWith("#") }

        assertEquals(
            fromFile,
            CrisisLexicon.authoredTerms,
            "CrisisLexicon.authoredTerms has drifted from classifier/data/crisis_terms.txt. " +
                "Change the .txt, the Swift copy and this Kotlin copy in the same commit.",
        )
        assertEquals(fromFile.size, lexicon.termCount)
    }

    private fun locateAuthoredFile(): File? {
        System.getProperty("aura.repo.root")?.let { root ->
            File(root, RELATIVE_PATH).takeIf(File::isFile)?.let { return it }
        }
        var directory: File? = File("").absoluteFile
        while (directory != null) {
            val candidate = File(directory, RELATIVE_PATH)
            if (candidate.isFile) return candidate
            directory = directory.parentFile
        }
        return null
    }

    private companion object {
        const val RELATIVE_PATH = "classifier/data/crisis_terms.txt"
    }
}

/** S4's mapping matrix — the gate whose failure mode is scoring a password. */
class FieldTraitsTest {

    private fun text(variation: Int) = AndroidInputType.TYPE_CLASS_TEXT or variation

    @Test
    fun proseVariationsScore() {
        val prose = listOf(
            AndroidInputType.TYPE_TEXT_VARIATION_NORMAL,
            AndroidInputType.TYPE_TEXT_VARIATION_SHORT_MESSAGE,
            AndroidInputType.TYPE_TEXT_VARIATION_LONG_MESSAGE,
            AndroidInputType.TYPE_TEXT_VARIATION_WEB_EDIT_TEXT,
            AndroidInputType.TYPE_TEXT_VARIATION_EMAIL_SUBJECT,
        )
        for (variation in prose) {
            assertTrue(
                FieldTraits.from(text(variation)).permitsScoring,
                "variation 0x${variation.toString(16)} should be prose",
            )
        }
    }

    @Test
    fun multiLineFlagDoesNotDisturbTheVariation() {
        val inputType = text(AndroidInputType.TYPE_TEXT_VARIATION_LONG_MESSAGE) or
            AndroidInputType.TYPE_TEXT_FLAG_MULTI_LINE or
            AndroidInputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
        assertTrue(FieldTraits.from(inputType).permitsScoring)
    }

    @Test
    fun everyPasswordVariationIsSecure() {
        val secure = listOf(
            text(AndroidInputType.TYPE_TEXT_VARIATION_PASSWORD),
            text(AndroidInputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD),
            text(AndroidInputType.TYPE_TEXT_VARIATION_WEB_PASSWORD),
            AndroidInputType.TYPE_CLASS_NUMBER or AndroidInputType.TYPE_NUMBER_VARIATION_PASSWORD,
        )
        for (inputType in secure) {
            assertEquals(
                FieldRejection.SECURE,
                FieldTraits.from(inputType).rejection,
                "0x${inputType.toString(16)} must be SECURE",
            )
        }
    }

    /**
     * The divergence from iOS, asserted.
     *
     * iOS's `FieldTraits` falls back to scoring-permitted because "the OS already withdraws
     * third-party keyboards from secure fields". Android does not withdraw the IME, so the
     * fallback is the opposite.
     */
    @Test
    fun unknownInputTypesFailClosed() {
        assertFalse(FieldTraits.from(AndroidInputType.TYPE_NULL).permitsScoring)
        assertFalse(FieldTraits.from(0x0000000f).permitsScoring) // no such class
        assertFalse(FieldTraits.from(text(0x00000ff0)).permitsScoring) // no such variation
        assertEquals(FieldRejection.UNRECOGNISED, FieldTraits.from(AndroidInputType.TYPE_NULL).rejection)
    }

    @Test
    fun structuredPersonalDataIsRefused() {
        // The D1 gap: iOS has no Purpose case for name/address, so both score there.
        val structured = listOf(
            AndroidInputType.TYPE_TEXT_VARIATION_PERSON_NAME,
            AndroidInputType.TYPE_TEXT_VARIATION_POSTAL_ADDRESS,
            AndroidInputType.TYPE_TEXT_VARIATION_PHONETIC,
        )
        for (variation in structured) {
            assertEquals(FieldRejection.STRUCTURED_PERSONAL_DATA, FieldTraits.from(text(variation)).rejection)
        }
    }

    @Test
    fun numericAndPhoneAndDateTimeAreRefused() {
        assertEquals(FieldRejection.PHONE_NUMBER, FieldTraits.from(AndroidInputType.TYPE_CLASS_PHONE).rejection)
        assertEquals(FieldRejection.NUMERIC, FieldTraits.from(AndroidInputType.TYPE_CLASS_NUMBER).rejection)
        assertEquals(FieldRejection.NUMERIC, FieldTraits.from(AndroidInputType.TYPE_CLASS_DATETIME).rejection)
    }

    @Test
    fun urlAndEmailAddressAreRefused() {
        assertEquals(FieldRejection.URL, FieldTraits.from(text(AndroidInputType.TYPE_TEXT_VARIATION_URI)).rejection)
        assertEquals(
            FieldRejection.EMAIL_ADDRESS,
            FieldTraits.from(text(AndroidInputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS)).rejection,
        )
        assertEquals(
            FieldRejection.EMAIL_ADDRESS,
            FieldTraits.from(text(AndroidInputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS)).rejection,
        )
    }

    @Test
    fun searchIsDetectedFromImeOptionsAndFromFilterVariation() {
        assertEquals(
            FieldRejection.SEARCH,
            FieldTraits.from(
                text(AndroidInputType.TYPE_TEXT_VARIATION_NORMAL),
                imeOptions = AndroidInputType.IME_ACTION_SEARCH,
            ).rejection,
        )
        assertEquals(
            FieldRejection.SEARCH,
            FieldTraits.from(text(AndroidInputType.TYPE_TEXT_VARIATION_FILTER)).rejection,
        )
    }

    @Test
    fun noPersonalizedLearningSuppressesEvenProse() {
        val traits = FieldTraits.from(
            text(AndroidInputType.TYPE_TEXT_VARIATION_LONG_MESSAGE),
            imeOptions = AndroidInputType.IME_FLAG_NO_PERSONALIZED_LEARNING,
        )
        assertEquals(FieldRejection.NO_PERSONALIZED_LEARNING, traits.rejection)
    }

    @Test
    fun secureBeatsEveryOtherSignal() {
        val traits = FieldTraits.from(
            text(AndroidInputType.TYPE_TEXT_VARIATION_PASSWORD),
            imeOptions = AndroidInputType.IME_ACTION_SEARCH or
                AndroidInputType.IME_FLAG_NO_PERSONALIZED_LEARNING,
            hintText = "verification code",
            autofillHintIsOtp = true,
        )
        assertEquals(FieldRejection.SECURE, traits.rejection)
    }

    @Test
    fun otpIsRecognisedFromHintOrAutofillHint() {
        assertEquals(
            FieldRejection.ONE_TIME_CODE,
            FieldTraits.from(text(0), hintText = "Enter the verification code").rejection,
        )
        assertEquals(
            FieldRejection.ONE_TIME_CODE,
            FieldTraits.from(text(0), autofillHintIsOtp = true).rejection,
        )
    }

    @Test
    fun otpHeuristicDoesNotFireOnOrdinaryCommerceCopy() {
        // These must remain prose — the heuristic may only ever cost coverage, never privacy,
        // but a heuristic that eats every shopping app is still a bad heuristic.
        assertTrue(FieldTraits.from(text(0), hintText = "Promo code").permitsScoring)
        assertTrue(FieldTraits.from(text(0), hintText = "Area code").permitsScoring)
        assertTrue(FieldTraits.from(text(0), hintText = "Write a message").permitsScoring)
    }

    /**
     * Every documented `TYPE_CLASS_TEXT` variation has a reviewed decision.
     *
     * The Android analogue of `testEveryPurposeHasAnExplicitDecision`: adding a variation in a
     * future API level forces a decision rather than silently inheriting one. A new variation
     * lands in `UNRECOGNISED`, which is safe, and this test is where someone notices.
     */
    @Test
    fun everyKnownTextVariationHasAnExplicitDecision() {
        val documented = mapOf(
            AndroidInputType.TYPE_TEXT_VARIATION_NORMAL to null,
            AndroidInputType.TYPE_TEXT_VARIATION_URI to FieldRejection.URL,
            AndroidInputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS to FieldRejection.EMAIL_ADDRESS,
            AndroidInputType.TYPE_TEXT_VARIATION_EMAIL_SUBJECT to null,
            AndroidInputType.TYPE_TEXT_VARIATION_SHORT_MESSAGE to null,
            AndroidInputType.TYPE_TEXT_VARIATION_LONG_MESSAGE to null,
            AndroidInputType.TYPE_TEXT_VARIATION_PERSON_NAME to FieldRejection.STRUCTURED_PERSONAL_DATA,
            AndroidInputType.TYPE_TEXT_VARIATION_POSTAL_ADDRESS to FieldRejection.STRUCTURED_PERSONAL_DATA,
            AndroidInputType.TYPE_TEXT_VARIATION_PASSWORD to FieldRejection.SECURE,
            AndroidInputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD to FieldRejection.SECURE,
            AndroidInputType.TYPE_TEXT_VARIATION_WEB_EDIT_TEXT to null,
            AndroidInputType.TYPE_TEXT_VARIATION_FILTER to FieldRejection.SEARCH,
            AndroidInputType.TYPE_TEXT_VARIATION_PHONETIC to FieldRejection.STRUCTURED_PERSONAL_DATA,
            AndroidInputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS to FieldRejection.EMAIL_ADDRESS,
            AndroidInputType.TYPE_TEXT_VARIATION_WEB_PASSWORD to FieldRejection.SECURE,
        )
        assertEquals(15, documented.size)
        for ((variation, expected) in documented) {
            val actual = FieldTraits.from(text(variation)).rejection
            if (expected == null) {
                assertNull(actual, "variation 0x${variation.toString(16)} should be prose")
            } else {
                assertEquals(expected, actual, "variation 0x${variation.toString(16)}")
            }
        }
    }

    /**
     * The constants are transcribed from the platform, not imported. This asserts the internal
     * consistency that a transcription error would break — it CANNOT catch a value that is
     * wrong-but-consistent. Only `:app`'s instrumented `EditorInfoConstantsTest` can do that, and
     * it has never been run. See the note in [AndroidInputType].
     */
    @Test
    fun transcribedConstantsAreInternallyConsistent() {
        assertEquals(0, AndroidInputType.TYPE_MASK_CLASS and AndroidInputType.TYPE_MASK_VARIATION)
        assertEquals(0, AndroidInputType.TYPE_MASK_VARIATION and AndroidInputType.TYPE_MASK_FLAGS)
        val variations = listOf(
            AndroidInputType.TYPE_TEXT_VARIATION_URI,
            AndroidInputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS,
            AndroidInputType.TYPE_TEXT_VARIATION_PASSWORD,
            AndroidInputType.TYPE_TEXT_VARIATION_WEB_PASSWORD,
        )
        for (variation in variations) {
            assertEquals(variation, variation and AndroidInputType.TYPE_MASK_VARIATION)
        }
        assertNotNull(FieldTraits.prose)
    }
}

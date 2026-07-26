package com.jasper.aura.classifier

import android.content.Context
import com.jasper.aura.AuraLog
import com.jasper.aura.core.classifier.EscalationScorer
import com.jasper.aura.core.classifier.NoOpinionScorer
import com.jasper.aura.core.signal.SignalSource
import java.io.IOException

/**
 * Adapts `:classifier`'s `AuraClassifier` to `:core`'s [EscalationScorer] port.
 *
 * ⚠️ NOT COMPILED. NOT RUN. Written against `:classifier`'s API as it stood on 2026-07-26.
 *
 * ## What was reconciled, and what still needs checking
 *
 * `:core`'s [EscalationScorer] was designed against `classifier/models/nb_v0.json`'s documented
 * `scoring` block before `:classifier` existed. Checked against the real module, the two agree:
 *
 * | `:core` expects | `:classifier` provides |
 * |---|---|
 * | a calibrated probability in 0..1 | `ClassificationResult.score` — "score = sigmoid(a·logit(raw)+b)" |
 * | "no opinion" when nothing is in vocabulary | `ClassificationResult.featureCount` |
 * | a model identity for the signal | `EscalationDetecting.ruleId` == `"nb-v0"` |
 *
 * One genuine mismatch, resolved here rather than in either module:
 *
 * **`EscalationDetecting.score(text)` returns `0.5` for "no evidence", not `null`.** Passing that
 * through would be a real defect: 0.5 is a plausible-looking number that flows into
 * `EscalationLevel.of(0.5)` → `CALM`, which is *coincidentally* harmless today but is a coin
 * balanced on its edge — retune a band edge below 0.5 and "the model saw nothing it recognised"
 * silently becomes a positive detection. So this adapter calls `classify()` rather than `score()`
 * and maps a zero feature count to `null`, which `IntentionPipeline` turns into silence.
 *
 * **This adapter re-implements no part of the featurization or the scoring maths.** It is a
 * `Double` in, [EscalationScorer.Score] out. `docs/KNOWN-ISSUES.md` KNOWN-1 is what happens when a
 * port re-derives the arithmetic: the Swift classifier "does not match the Python model schema or
 * featurization" and shipped anyway. The control is `:classifier`'s own parity test against the
 * Python golden vectors — and it only controls anything if there is exactly one implementation
 * for it to test.
 *
 * ## TODO — VERIFY ON A REAL BUILD
 *
 * The two modules have never been compiled together. In particular `AuraNbModel.load(json)`'s
 * failure mode on a truncated asset is unverified — the `catch` below assumes it throws rather
 * than returning a half-built model. Blocker: no Android SDK.
 */
object AuraScorerProvider {

    @Volatile
    private var cached: EscalationScorer? = null

    /**
     * The scorer, loaded once and cached.
     *
     * The IME process is killed and recreated often; parsing a 15 901-feature model on every
     * `onStartInputView` would be visible in typing latency. Double-checked locking rather than
     * `by lazy` because the first call can come from either the input thread or the sampling
     * dispatcher, and `lazy`'s default mode would block the former on the latter.
     */
    fun scorer(context: Context): EscalationScorer {
        cached?.let { return it }
        synchronized(this) {
            cached?.let { return it }
            return load(context).also { cached = it }
        }
    }

    private fun load(context: Context): EscalationScorer = try {
        val json = context.assets.open(MODEL_ASSET).bufferedReader().use { it.readText() }
        AuraNbScorer(AuraClassifier(AuraNbModel.load(json)))
    } catch (e: IOException) {
        // A missing or unreadable model asset makes Aura silent. It must never crash the user's
        // keyboard, and it must never fall back to something that still produces scores.
        AuraLog.w("classifier model unavailable; staying silent")
        NoOpinionScorer
    } catch (e: RuntimeException) {
        // A malformed model. Same answer, and deliberately caught broadly: `AuraNbModel.load`'s
        // exception type for corrupt JSON is not pinned by its API, and a keyboard that crashes
        // mid-message because a JSON key moved is a worse failure than one that says nothing.
        AuraLog.w("classifier model malformed; staying silent")
        NoOpinionScorer
    }

    /**
     * The model JSON.
     *
     * Copied into `assets/` at build time from `classifier/models/nb_v0.json` by the
     * `copyClassifierModel` task in this module's `build.gradle.kts`. **There is no committed
     * copy**, and that is the point: a second copy of the model in the repo is a second model, and
     * it will be the stale one. Same reasoning as `:classifier`'s tests reading the reference
     * artefacts straight out of the repo rather than from `src/test/resources`.
     */
    private const val MODEL_ASSET = "nb_v0.json"
}

/** The adapter itself. Twelve lines, on purpose. */
private class AuraNbScorer(private val classifier: AuraClassifier) : EscalationScorer {

    override val source: SignalSource = SignalSource.NB_V0

    override fun score(text: String): EscalationScorer.Score? {
        val result = classifier.classify(text)

        // "0 in-vocab features => raw 0.5" — the model's own `scoring.note`. That is not a score,
        // it is the absence of one. See the class header of AuraScorerProvider.
        if (result.featureCount == 0) return null

        val probability = result.score
        if (!probability.isFinite() || probability !in 0.0..1.0) {
            // Should be impossible — `score` is a sigmoid's output — but `Score`'s constructor
            // `require`s the range and an IME is not a place to throw.
            return null
        }
        return EscalationScorer.Score(probability)
    }
}

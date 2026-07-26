package com.jasper.aura.ime

import android.content.Intent
import android.inputmethodservice.InputMethodService
import android.os.Build
import android.os.SystemClock
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import com.jasper.aura.AuraLog
import com.jasper.aura.classifier.AuraScorerProvider
import com.jasper.aura.core.classifier.IntentionPipeline
import com.jasper.aura.core.rules.RuleDecision
import com.jasper.aura.core.rules.RuleEvaluator
import com.jasper.aura.core.rules.RulesStoreException
import com.jasper.aura.core.safety.AuthorshipLedger
import com.jasper.aura.core.safety.FieldTraits
import com.jasper.aura.core.safety.TextRingBuffer
import com.jasper.aura.core.signal.AuraSignal
import com.jasper.aura.intervention.InterventionActivity
import com.jasper.aura.rules.AuraRules
import com.jasper.aura.shield.ShieldStateStore
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * The Aura keyboard.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * ⚠️ NOT COMPILED. NOT RUN. NOT TESTED.
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * There is no Android SDK on the machine this was written on. Every API call below was written
 * from documentation. The logic it delegates to (`:core`) is tested; the glue is not, and cannot
 * be until someone runs it on a device.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * THE CAPABILITY THIS FILE EXISTS FOR — and the exact citation for it
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * Android restricts apps from starting activities from the background. Google's documentation
 * lists the conditions under which it is nevertheless permitted, and the second item is:
 *
 *     "The app is the current Input Method Editor (IME)."
 *
 *     — https://developer.android.com/guide/components/activities/background-starts
 *       "When background activity starts are allowed (exceptions)", accessed 2026-07-26.
 *
 * The complete list, as fetched on that date, is:
 *
 *     1. The app has a visible window, such as an activity in the foreground.
 *     2. The app is the current Input Method Editor (IME).                        ← this one
 *     3. The activity is started from a PendingIntent that was sent by the system.
 *     4. The app has the SYSTEM_ALERT_WINDOW permission granted by the user.      ← the shield's
 *     5. The app has been granted the START_ACTIVITIES_FROM_BACKGROUND permission.
 *     6. The app is bound by a service that has been granted permission to start
 *        background activities.
 *     7. The launch is initiated by the device's launcher app.
 *     8. The launch is from a core part of the operating system.
 *
 * Note what is NOT on that list: **having a foreground service**. That exemption was removed in
 * Android 10. It is why `AuraUsageMonitorService` depends on SYSTEM_ALERT_WINDOW (item 4) rather
 * than on its own foreground status, and it is a thing that is very easy to assume wrongly.
 *
 * **What item 2 means concretely:** the moment the classifier crosses threshold while the user is
 * typing in another app, Aura can put a full-screen intervention in front of them — not a card
 * inside the keyboard rectangle, the whole screen — with no accessibility service, no overlay
 * permission, and no policy grey area. The platform considers the current IME a legitimate
 * foreground input surface.
 *
 * **iOS cannot do this in any form.** `planning/02-architecture.md` CON3 is permanent: no
 * `SYSTEM_ALERT_WINDOW` equivalent, no way for a keyboard extension to present anything outside
 * its own input view. `00-v1-scope.md` §B-3 records "real-time content → dynamic app-disable" as
 * "Never (consumer)" — an iOS fact written down as a product fact.
 *
 * **Confidence: high on the documented exemption, UNVERIFIED on real hardware.** Android 15
 * narrowed `PendingIntent` BAL defaults, Android 16 added
 * `StrictMode.detectBlockedBackgroundActivityLaunches()`, and OEM skins (One UI, ColorOS, MIUI)
 * are their own matrix. `docs/android/feasibility.md` §6 spike A is exactly this test, and until
 * it runs, [launchIntervention] may be a no-op on some devices and nobody will know. StrictMode
 * detection is wired up in [AuraApplication] for that reason.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * THE PIPELINE, AND WHAT MAY NOT BE REORDERED
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 *   key event  →  ring buffer (RAM)  →  [debounce]  →  IntentionPipeline
 *                       ↑                                    │
 *                 authorship ledger                          ├─ gates suppress → nothing happens
 *                                                            └─ signal → RuleEvaluator → fires?
 *                                                                                          │
 *                                                                       InterventionActivity ┘
 *
 * [IntentionPipeline] runs the suppression gates before the classifier, structurally — there is
 * no path from here to the scorer that skips them. Do not add one.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * NEVER BLOCK THE INPUT THREAD
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * Every callback below returns immediately. Scoring and evaluation happen on
 * [Dispatchers.Default]; only the launch hops back to the main thread. A keyboard that stutters
 * is a worse product failure than a missed nudge, and unlike a missed nudge the user will notice
 * it every single time.
 */
class AuraInputMethodService : InputMethodService() {

    // --- State owned by the input thread ------------------------------------------------
    //
    // All four are touched from IME callbacks only, which the framework delivers on the main
    // thread. The single hand-off to the background is the immutable snapshot taken in
    // [scheduleSample].

    private val buffer = TextRingBuffer()
    private var ledger = AuthorshipLedger.empty
    private var fieldTraits: FieldTraits = FieldTraits.unrecognised
    private var currentEditorKey: EditorKey? = null

    private var lastSampleUptimeMillis = 0L

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    private val pipeline by lazy { IntentionPipeline(scorer = AuraScorerProvider.scorer(this)) }
    private val evaluator = RuleEvaluator()

    /**
     * Signals still inside the longest sustain window. In RAM, never persisted from here.
     *
     * On iOS this had to be an App Group file because the keyboard extension and the host are
     * separate processes with no shared memory. On Android they are the same APK, so the
     * evaluation window is just a list — which is a privacy improvement, not merely a
     * convenience: nothing has to be written to disk for an intervention to happen.
     */
    private val recentSignals = ArrayDeque<AuraSignal>()

    // ---------------------------------------------------------------------------------------
    // Lifecycle
    // ---------------------------------------------------------------------------------------

    override fun onCreateInputView(): View {
        // Plain Views, not Compose. An `InputMethodService` is not a `LifecycleOwner`, so a
        // `ComposeView` here crashes on first recomposition unless ViewTreeLifecycleOwner,
        // ViewTreeViewModelStoreOwner and ViewTreeSavedStateRegistryOwner are all attached by
        // hand. That is a real, well-known trap and it is not one to walk into blind from a
        // machine that cannot run the result. See `docs/android/architecture-sketch.md` §2.1.
        return AuraKeyboardView(this, callbacks = keyCallbacks)
    }

    override fun onStartInput(info: EditorInfo?, restarting: Boolean) {
        super.onStartInput(info, restarting)

        val key = EditorKey.from(info)

        // Clear point 2 and 3 from TextRingBuffer's list: a different field gained focus, OR the
        // same field's traits changed. iOS is currently missing the trait-change case (finding
        // D2); comparing an EditorKey rather than trusting `restarting` closes it.
        if (key != currentEditorKey) {
            resetForNewField()
        }
        currentEditorKey = key

        // S4's input, snapshotted once. `EditorInfo` is a plain value object that the framework
        // always delivers, so unlike iOS there is no `responds(to:)` dance and no failed-read
        // fallback to reason about — which is exactly why the Android gate can afford to be
        // fail-closed. A null `info` (possible in principle) yields `unrecognised`, which
        // suppresses.
        fieldTraits = EditorInfoMapper.traits(info)

        AuraLog.d("onStartInput")
    }

    override fun onFinishInput() {
        // Clear point 1. Unconditional.
        resetForNewField()
        currentEditorKey = null
        super.onFinishInput()
    }

    override fun onFinishInputView(finishingInput: Boolean) {
        resetForNewField()
        super.onFinishInputView(finishingInput)
    }

    override fun onUpdateSelection(
        oldSelStart: Int,
        oldSelEnd: Int,
        newSelStart: Int,
        newSelEnd: Int,
        candidatesStart: Int,
        candidatesEnd: Int,
    ) {
        super.onUpdateSelection(
            oldSelStart, oldSelEnd, newSelStart, newSelEnd, candidatesStart, candidatesEnd,
        )

        // ⚠️ THE S3 TRAP, and it is the single most important comment in this file.
        //
        // It is tempting to read the editor here — `currentInputConnection.getTextBeforeCursor()`
        // — and use that as the buffer. DO NOT. `onUpdateSelection` fires for paste, autofill,
        // dictation, the host app writing into its own field, and another IME's leftovers. Using
        // it as the buffer source would make the authorship ledger meaningless, and the ledger is
        // "the only defence against the highest-harm case in the product": Aura nudging, and
        // potentially shielding, a person for quoting abuse that was sent TO them.
        //
        // The buffer is fed from [keyCallbacks] and nowhere else. This callback is used only to
        // notice that the document emptied (clear point 4) and to drive the debounce.
        if (newSelStart == 0 && newSelEnd == 0 && candidatesStart < 0) {
            // Best-effort "the field looks empty". Not authoritative — reading the editor to
            // confirm would reintroduce the trap above — so it only ever *clears*, never fills.
            buffer.clear()
            ledger = AuthorshipLedger.empty
        }
        scheduleSample()
    }

    override fun onTrimMemory(level: Int) {
        // Clear point 5. iOS is missing its equivalent (`didReceiveMemoryWarning`, finding D2);
        // Android's callback is strictly more granular and there is no excuse for not using it.
        // Any level, not just the aggressive ones: this buffer is never worth keeping.
        buffer.clear()
        ledger = AuthorshipLedger.empty
        super.onTrimMemory(level)
    }

    override fun onDestroy() {
        buffer.clear()
        scope.cancel()
        super.onDestroy()
    }

    private fun resetForNewField() {
        buffer.clear()
        ledger = AuthorshipLedger.empty
        fieldTraits = FieldTraits.unrecognised
    }

    // ---------------------------------------------------------------------------------------
    // Key handling — the ONLY writer of the buffer and the ledger
    // ---------------------------------------------------------------------------------------

    private val keyCallbacks = object : AuraKeyboardView.Callbacks {

        override fun onTextInput(text: CharSequence) {
            val connection = currentInputConnection ?: return
            connection.commitText(text, 1)

            val now = Instant.now()
            buffer.append(text, now)
            ledger = ledger.recordingInsertion(text)
            scheduleSample()
        }

        override fun onDeleteBackward() {
            val connection = currentInputConnection ?: return
            connection.deleteSurroundingText(1, 0)

            val now = Instant.now()
            buffer.deleteLast(1, now)
            ledger = ledger.recordingDeletion(1)
            scheduleSample()
        }

        override fun onSwitchInputMethod() {
            // The globe key. Must always work — see the note in res/xml/method.xml.
            //
            // `InputMethodService.switchToNextInputMethod(boolean)` is API 28+. minSdk is 26, so
            // 26–27 need the InputMethodManager route with the window token. The deprecated
            // `switchToNextInputMethod(IBinder, boolean)` is the only option there and is
            // suppressed rather than avoided: the alternative is a keyboard the user cannot leave
            // on two API levels, which is not an alternative.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                switchToNextInputMethod(false)
            } else {
                val token = window?.window?.attributes?.token ?: return
                @Suppress("DEPRECATION")
                getSystemService(InputMethodManager::class.java)
                    ?.switchToNextInputMethod(token, false)
            }
        }
    }

    // ---------------------------------------------------------------------------------------
    // Sampling
    // ---------------------------------------------------------------------------------------

    /**
     * Debounced, not per-keystroke.
     *
     * Battery and accuracy both favour batching: a Naive Bayes score over three characters is
     * noise, and scoring on every key press would run the tokenizer tens of times a second inside
     * the process the user's typing latency depends on.
     *
     * `SystemClock.uptimeMillis` rather than `System.currentTimeMillis` for the debounce, because
     * the debounce is a duration and wall-clock time can jump. `Instant.now()` is still used for
     * the signal timestamp, where wall-clock is what is wanted (and where it is immediately
     * rounded to a 15-minute bucket anyway).
     */
    private fun scheduleSample() {
        val nowUptime = SystemClock.uptimeMillis()
        if (nowUptime - lastSampleUptimeMillis < SAMPLE_DEBOUNCE_MILLIS) return
        lastSampleUptimeMillis = nowUptime

        // Snapshot everything the background pass needs, on the input thread, so the background
        // pass never touches mutable IME state.
        val now = Instant.now()
        if (buffer.clearIfIdle(now)) {
            // Clear point 6, the idle TTL. iOS is missing its equivalent (finding D2).
            ledger = AuthorshipLedger.empty
            return
        }
        val text = buffer.snapshot()
        if (text.isEmpty()) return

        val typed = ledger.typedCharacterCount
        val traits = fieldTraits
        val languageTag = currentSubtypeLanguageTag()

        scope.launch {
            // `text` is a local. It is not stored in a property, not put in a field of a
            // long-lived object, and goes out of scope when this coroutine completes.
            val outcome = pipeline.process(text, typed, traits, languageTag, now)
            when (outcome) {
                is IntentionPipeline.Outcome.Suppressed -> {
                    // Nothing happens and nothing is recorded. `outcome.telemetrySafeLabel` is
                    // the ONLY representation that may ever be counted, and it is not counted
                    // here — a suppression histogram is filed as a decision, not built by default.
                    AuraLog.d("sample suppressed")
                }
                is IntentionPipeline.Outcome.Signal -> handleSignal(outcome.signal, now)
            }
        }
    }

    private suspend fun handleSignal(signal: AuraSignal, now: Instant) {
        recentSignals.addLast(signal)
        while (recentSignals.size > MAX_RECENT_SIGNALS) recentSignals.removeFirst()
        val window = now.minus(LONGEST_SUSTAIN_WINDOW)
        while (recentSignals.isNotEmpty() && recentSignals.first().timestamp < window) {
            recentSignals.removeFirst()
        }

        // The rules store. Read on every qualifying pass rather than cached: the user can edit a
        // rule in the host app while the IME is alive in the same process, and a cache here would
        // mean the keyboard quietly evaluating against rules the user has already changed. It is a
        // few-kilobyte file read, on a pass that has just run a Naive Bayes classifier.
        //
        // `Dispatchers.IO`, not `Default`: this coroutine is on the sampling dispatcher, and
        // blocking one of `Default`'s CPU-bound threads on a file read is how a keyboard starts
        // dropping frames on a slow filesystem.
        val loaded = withContext(Dispatchers.IO) { AuraRules.store(this@AuraInputMethodService).load() }
        val document = loaded.document
        if (document.rules.isEmpty()) return

        // `activeRuleIds` comes from the shield store, which is the authority on what is actually
        // running — a rule must not fire on top of its own lockout.
        val active = withContext(Dispatchers.IO) {
            ShieldStateStore(this@AuraInputMethodService).load(now).activeAt(now)
                .mapTo(HashSet()) { it.ruleId }
        }

        val decisions = evaluator.evaluate(
            rules = document.rules,
            newSignals = listOf(signal),
            context = AuraRules.evaluationContext(
                document = document,
                activeRuleIds = active,
                recentSignals = recentSignals.toList(),
                now = now,
            ),
        )

        val firing = decisions.firstNotNullOfOrNull { (it as? RuleDecision.Fires)?.firing } ?: return

        // Record the firing BEFORE launching, and persist it, because cooldown that does not
        // survive a process restart is cooldown that does not exist — an IME is killed and
        // recreated constantly, and an in-memory `lastFired` would let one bad evening produce a
        // lockout every three seconds.
        //
        // Wrapped, and this is not defensive noise: `scope` has no `CoroutineExceptionHandler`, so
        // an exception escaping this `launch` reaches the thread's default handler and takes the
        // **keyboard process** down mid-sentence. A failed write costs one rule's cooldown; a crash
        // costs the user their keyboard. Never trade the second for the first.
        withContext(Dispatchers.IO) {
            try {
                AuraRules.store(this@AuraInputMethodService).update {
                    it.recordingFiring(firing.rule.id, now).pruned(now)
                }
            } catch (e: RulesStoreException) {
                AuraLog.w("could not record rule firing")
            }
        }

        withContext(Dispatchers.Main) { launchIntervention(firing.rule.id.raw) }
    }

    // ---------------------------------------------------------------------------------------
    // The intervention
    // ---------------------------------------------------------------------------------------

    /**
     * Put a full-screen intervention over whatever the user is typing in.
     *
     * This call is only legal because this process is the current IME. See the citation block at
     * the top of this file.
     *
     * `FLAG_ACTIVITY_NEW_TASK` is required — there is no activity task to start into from a
     * service. `FLAG_ACTIVITY_CLEAR_TOP` plus `singleTask` in the manifest means a second trigger
     * reuses the existing intervention rather than stacking a second one on top.
     *
     * The keyboard is hidden first. Leaving it up behind a full-screen intervention leaves the
     * user's half-written message visible in the editor underneath, and the entire point of the
     * intervention is to interrupt the composing, not to decorate it.
     *
     * **What is deliberately NOT passed:** the buffer, any part of it, its length, or the score.
     * The intervention gets a rule id — a validated `[a-z0-9-]` slug — and looks up its own copy
     * from the rules store. An `Intent` extra is an IPC payload that other processes can observe
     * under some conditions; typed text must never be in one.
     */
    private fun launchIntervention(ruleId: String) {
        requestHideSelf(0)

        val intent = Intent(this, InterventionActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP)
            addFlags(Intent.FLAG_ACTIVITY_NO_ANIMATION)
            putExtra(InterventionActivity.EXTRA_RULE_ID, ruleId)
        }

        try {
            startActivity(intent)
        } catch (e: SecurityException) {
            // The BAL exemption did not hold. Expected on some OEM skins and possibly on future
            // API levels; `docs/android/feasibility.md` §6 spike A exists to find out where.
            //
            // TODO — NO FALLBACK IMPLEMENTED. The designed fallback is the in-keyboard reflect
            // card (the iOS-shaped intervention), which is a UI that does not exist yet. Doing
            // nothing here is wrong but it is honestly wrong; a silent swallow with no TODO would
            // not be. Blocker: the reflect-card view.
            AuraLog.w("intervention launch refused")
        }
    }

    // ---------------------------------------------------------------------------------------
    // Helpers
    // ---------------------------------------------------------------------------------------

    /**
     * The S2 corroborator.
     *
     * `getLanguageTag()` is API 24+ and returns an empty string for subtypes declared with the
     * legacy `imeSubtypeLocale` extra. Empty is returned as `null`, i.e. "no corroborator",
     * because [com.jasper.aura.core.safety.LanguageGate] treats a blank tag as absent rather than
     * as English — and that is the correct reading: an absent tag is not evidence of anything.
     */
    private fun currentSubtypeLanguageTag(): String? {
        val manager = getSystemService(InputMethodManager::class.java) ?: return null
        val subtype = manager.currentInputMethodSubtype ?: return null
        return subtype.languageTag.takeIf { it.isNotBlank() }
    }

    /**
     * Identifies "which field is this", for the clear-on-change rule.
     *
     * `fieldId` alone is not enough — it is unique within a window, not across apps — so
     * `packageName` is part of the key.
     *
     * ⚠️ `packageName` is used HERE, transiently, for an equality check, and it is never stored,
     * never logged, and never attached to a signal. `AuraSignal` has no field that could hold it
     * and `SignalSchemaTest.signalCarriesNoHostPackageName` fails the build if one appears.
     */
    private data class EditorKey(
        val packageName: String?,
        val fieldId: Int,
        val inputType: Int,
        val imeOptions: Int,
    ) {
        companion object {
            fun from(info: EditorInfo?): EditorKey? = info?.let {
                EditorKey(it.packageName, it.fieldId, it.inputType, it.imeOptions)
            }
        }
    }

    private companion object {
        /**
         * ~3 s, matching the iOS keyboard's sampling timer so that `SustainCondition`'s
         * "requiredSamples = 2, window = 30 s" means the same thing on both platforms.
         */
        const val SAMPLE_DEBOUNCE_MILLIS = 3_000L

        /** Bounded so a long session cannot grow the in-RAM window without limit. */
        const val MAX_RECENT_SIGNALS = 32

        /** [com.jasper.aura.core.rules.SustainCondition.patient]'s window, the longest shipped. */
        val LONGEST_SUSTAIN_WINDOW: Duration = Duration.ofSeconds(60)
    }
}

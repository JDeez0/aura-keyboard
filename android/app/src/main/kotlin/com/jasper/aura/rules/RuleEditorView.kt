package com.jasper.aura.rules

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ResolveInfo
import android.os.Build
import android.text.InputFilter
import android.text.InputType
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import android.widget.Button
import android.widget.CheckBox
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.RadioGroup
import android.widget.ScrollView
import android.widget.TextView
import com.jasper.aura.core.rules.Rule
import com.jasper.aura.core.rules.Sensitivity
import com.jasper.aura.core.rules.SustainCondition
import com.jasper.aura.core.rules.Trigger
import com.jasper.aura.core.shield.AppSelection
import com.jasper.aura.core.shield.LockoutDuration
import com.jasper.aura.core.shield.ShieldConfig
import com.jasper.aura.core.shield.ShieldStateCodec
import com.jasper.aura.core.signal.LengthBucket
import com.jasper.aura.core.signal.RuleId
import com.jasper.aura.core.signal.UserAuthoredText
import java.time.Instant

/**
 * The rule editor. Trigger, sensitivity, length floor, sustain, apps, duration, and — the point of
 * the whole product — **what Aura says when it fires**.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * ⚠️ NOT COMPILED. NOT RUN. NOT TESTED. No Android SDK on this box.
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * ## What this is and is not
 *
 * It is **real**: every control writes a field of [Rule], the result is persisted through
 * `AuraRules.store`, and `AuraInputMethodService` evaluates against it after a process restart.
 * `planning/00-v1-scope.md` §D calls the rules builder the core differentiator, and until this
 * existed no intervention could fire at all.
 *
 * It is **not designed**. Plain `LinearLayout`s, system widgets, hard-coded English, no theming,
 * no accessibility pass beyond what the platform gives for free, no error states beyond a single
 * red line. `docs/android/architecture-sketch.md` puts Compose in the host app and that is where
 * this belongs eventually; it is not introduced here because writing UI that cannot be run or
 * previewed is how you get a lot of code that looks finished and is not. Two known gaps are called
 * out rather than hidden: **the strings are literals, not resources** (`res/values/strings.xml` is
 * a different file owner in this pass) so nothing here is localisable, and there is no confirmation
 * on discard.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * THE ONE NON-OBVIOUS THING IN THIS FILE
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * Every text field below sets [EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING], and that is not
 * cargo-culted from a settings screen.
 *
 * A user configuring Aura will very often be typing **with the Aura keyboard**. Without this flag,
 * `AuraInputMethodService` would run the classifier over the user's own sentence about their own
 * relationship — "when I'm arguing with my brother" — inside the app whose entire proposition is
 * that it does not do that. The flag is checked by `FieldTraits.from`, above the class switch, and
 * returns `FieldRejection.NO_PERSONALIZED_LEARNING`, so the S4 gate suppresses the pass before the
 * classifier is reached (`IntentionPipeline` runs the gates first, structurally).
 *
 * It is one line per field and it closes a genuinely embarrassing hole. **Do not remove it, and set
 * it on any field added here later.**
 */
class RuleEditorView(
    context: Context,
    private val existing: Rule?,
    private val onSave: (Rule) -> Unit,
    private val onCancel: () -> Unit,
) : ScrollView(context) {

    private val nameField: EditText
    private val descriptionField: EditText
    private val botMessageField: EditText
    private val blockMessageField: EditText
    private val manualPackagesField: EditText

    private val sensitivityGroup: RadioGroup
    private val lengthGroup: RadioGroup
    private val sustainGroup: RadioGroup
    private val cooldownGroup: RadioGroup
    private val durationGroup: RadioGroup

    private val appCheckboxes = mutableListOf<Pair<String, CheckBox>>()
    private val errorLine: TextView

    private val durations: List<LockoutDuration> = LockoutDuration.presets()
    private val sustains: List<Pair<String, SustainCondition>> = listOf(
        "Straight away — one elevated sample is enough" to SustainCondition.immediate,
        "After a few seconds of it (recommended)" to SustainCondition.default,
        "Only if it keeps up for a minute" to SustainCondition.patient,
    )
    private val cooldowns: List<Pair<String, java.time.Duration>> = listOf(
        "No waiting — fire every time (testing)" to java.time.Duration.ZERO,
        "5 minutes" to java.time.Duration.ofMinutes(5),
        "15 minutes (recommended)" to DEFAULT_COOLDOWN,
        "30 minutes" to java.time.Duration.ofMinutes(30),
        "1 hour" to java.time.Duration.ofHours(1),
        "4 hours" to java.time.Duration.ofHours(4),
    )

    init {
        val root = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(PADDING, PADDING, PADDING, PADDING)
        }

        root.addView(heading(if (existing == null) "New rule" else "Edit rule"))

        // --- identity -----------------------------------------------------------------------
        root.addView(label("Name it"))
        nameField = textField(
            hint = "Late-night replies to Sam",
            initial = existing?.name?.raw.orEmpty(),
        )
        root.addView(nameField)

        root.addView(label("When should Aura step in?"))
        root.addView(
            caption(
                "Your own words. Aura shows this back to you and never matches it against what " +
                    "you type.",
            ),
        )
        descriptionField = textField(
            hint = "When I'm arguing with my brother",
            initial = existing?.trigger?.userDescription?.raw.orEmpty(),
            lines = 2,
        )
        root.addView(descriptionField)

        // --- sensitivity ---------------------------------------------------------------------
        root.addView(label("How eager should it be?"))
        sensitivityGroup = radioGroup(
            options = Sensitivity.entries.map { "${it.title} — ${it.subtitle}" },
            selected = Sensitivity.entries.indexOf(
                existing?.trigger?.sensitivity ?: Sensitivity.BALANCED,
            ),
        )
        root.addView(sensitivityGroup)

        // --- length floor ---------------------------------------------------------------------
        root.addView(label("Ignore anything shorter than"))
        lengthGroup = radioGroup(
            options = listOf(
                "Anything at all",
                "A couple of sentences (recommended)",
                "A long message",
            ),
            selected = LengthBucket.entries.indexOf(
                existing?.trigger?.minimumLength ?: LengthBucket.MEDIUM,
            ),
        )
        root.addView(lengthGroup)

        // --- sustain -----------------------------------------------------------------------
        root.addView(label("How quickly?"))
        sustainGroup = radioGroup(
            options = sustains.map { it.first },
            selected = sustains.indexOfFirst { it.second == (existing?.trigger?.sustain ?: SustainCondition.default) }
                .let { if (it < 0) 1 else it },
        )
        root.addView(sustainGroup)

        // --- cooldown -----------------------------------------------------------------------
        root.addView(label("Once it fires, wait how long before it can fire again?"))
        root.addView(
            caption(
                "Stops one bad conversation from producing six lockouts in a row. Set to " +
                    "\"no waiting\" only if you're testing — it means every qualifying moment fires.",
            ),
        )
        cooldownGroup = radioGroup(
            options = cooldowns.map { it.first },
            selected = cooldowns.indexOfFirst { it.second == (existing?.trigger?.cooldown ?: DEFAULT_COOLDOWN) }
                .let { if (it < 0) cooldowns.indexOfFirst { d -> d.second == DEFAULT_COOLDOWN } else it },
        )
        root.addView(cooldownGroup)

        // --- the apps -----------------------------------------------------------------------
        root.addView(label("Which apps should it hold?"))
        root.addView(
            caption(
                "Leave this empty and Aura will only remind you — it won't hold anything. " +
                    "Your phone, messages, maps and settings can never be held.",
            ),
        )
        val alreadyPicked = existing?.shield?.apps?.packageNames.orEmpty()
        val launchable = launchableApps()
        manualPackagesField = textField(
            hint = "com.whatsapp, com.instagram.android",
            initial = if (launchable.isEmpty()) alreadyPicked.sorted().joinToString(", ") else "",
            inputType = InputType.TYPE_CLASS_TEXT,
        )
        if (launchable.isEmpty()) {
            // See [launchableApps]: without a `<queries>` element in the manifest this is what
            // happens on API 30+, and it is the expected path today rather than an error.
            root.addView(
                caption(
                    "Aura can't list your apps on this build, so type package names separated by " +
                        "commas. Anything that isn't a valid package name is ignored.",
                ),
            )
            root.addView(manualPackagesField)
        } else {
            for ((packageName, appLabel) in launchable) {
                val box = CheckBox(context).apply {
                    text = appLabel
                    isChecked = packageName in alreadyPicked
                }
                appCheckboxes += packageName to box
                root.addView(box)
            }
        }

        // --- duration -----------------------------------------------------------------------
        root.addView(label("Hold them for"))
        root.addView(
            caption("Aura never holds anything for more than 24 hours, whatever is set here."),
        )
        durationGroup = radioGroup(
            options = durations.map { it.toString() },
            selected = durations.indexOfFirst { it == (existing?.shield?.duration ?: LockoutDuration.ofMinutes(15)) }
                .let { if (it < 0) durations.indexOfFirst { d -> d == LockoutDuration.ofMinutes(15) } else it },
        )
        root.addView(durationGroup)

        // --- the messages -------------------------------------------------------------------
        root.addView(label("What should Aura say when it steps in?"))
        root.addView(caption("Word for word. Aura doesn't rewrite this."))
        botMessageField = textField(
            hint = Rule.DEFAULT_BOT_MESSAGE,
            initial = existing?.botMessage?.raw ?: Rule.DEFAULT_BOT_MESSAGE,
            lines = 3,
        )
        root.addView(botMessageField)

        root.addView(label("What should the hold screen say?"))
        blockMessageField = textField(
            hint = ShieldConfig.DEFAULT_BLOCK_MESSAGE,
            initial = existing?.shield?.blockMessage ?: ShieldConfig.DEFAULT_BLOCK_MESSAGE,
            lines = 3,
        )
        root.addView(blockMessageField)

        // --- actions -----------------------------------------------------------------------
        errorLine = TextView(context).apply {
            visibility = View.GONE
            setPadding(0, PADDING / 2, 0, 0)
        }
        root.addView(errorLine)

        root.addView(
            Button(context).apply {
                text = "Save rule"
                setOnClickListener { attemptSave() }
            },
        )
        root.addView(
            Button(context).apply {
                text = "Cancel"
                setOnClickListener { onCancel() }
            },
        )

        addView(
            root,
            LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT),
        )
    }

    // ---------------------------------------------------------------------------------------
    // Building the rule
    // ---------------------------------------------------------------------------------------

    private fun attemptSave() {
        val name = nameField.text.toString().trim()
        if (name.isEmpty()) {
            showError("Give the rule a name so you can recognise it later.")
            return
        }
        val botMessage = botMessageField.text.toString().trim()
        if (botMessage.isEmpty()) {
            showError("Aura needs something to say. This is the part that makes the rule yours.")
            return
        }

        val now = Instant.now()
        onSave(
            Rule(
                // A new rule gets a fresh opaque id; an edited one keeps its own, so its snoozes,
                // its cooldown record and any running lockout keep pointing at it.
                id = existing?.id ?: RuleId.generate(),
                name = UserAuthoredText.truncating(name),
                isEnabled = existing?.isEnabled ?: true,
                trigger = Trigger(
                    userDescription = UserAuthoredText.truncating(
                        descriptionField.text.toString().trim(),
                    ),
                    // Not offered in this editor. `Trigger.keywordCues` is stored but not consumed
                    // by the IME (see its KDoc), and a control for a setting that provably does
                    // nothing is worse than no control. Preserved on edit so a rule created by a
                    // future editor is not silently stripped.
                    keywordCues = existing?.trigger?.keywordCues.orEmpty(),
                    sensitivity = Sensitivity.entries[selectedIndex(sensitivityGroup, fallback = 1)],
                    // Also not offered. `levelOverride` is documented as an advanced escape hatch;
                    // surfacing it beside the sensitivity picker would be two controls for one
                    // decision. Preserved on edit for the same reason as above.
                    levelOverride = existing?.trigger?.levelOverride,
                    minimumLength = LengthBucket.entries[selectedIndex(lengthGroup, fallback = 1)],
                    sustain = sustains[selectedIndex(sustainGroup, fallback = 1)].second,
                    cooldown = cooldowns[selectedIndex(cooldownGroup, fallback = 2)].second,
                    activeHours = existing?.trigger?.activeHours,
                ),
                shield = ShieldConfig(
                    apps = AppSelection(selectedPackages()),
                    duration = durations[selectedIndex(durationGroup, fallback = 0)],
                    blockMessage = UserAuthoredText.truncating(
                        blockMessageField.text.toString().trim()
                            .ifEmpty { ShieldConfig.DEFAULT_BLOCK_MESSAGE },
                    ).raw,
                    whenUnavailable = existing?.shield?.whenUnavailable
                        ?: ShieldConfig().whenUnavailable,
                ),
                botMessage = UserAuthoredText.truncating(botMessage),
                createdAt = existing?.createdAt ?: now,
                updatedAt = now,
            ),
        )
    }

    /**
     * Validated here as well as in the codec.
     *
     * Not belt-and-braces for its own sake: validating at the UI lets the user be *told* that
     * "instagram" is not a package name, where validating only in the codec would silently drop it
     * and leave them with a rule that quietly holds nothing.
     */
    private fun selectedPackages(): Set<String> {
        if (appCheckboxes.isNotEmpty()) {
            return appCheckboxes.filter { it.second.isChecked }.mapTo(HashSet()) { it.first }
        }
        val typed = manualPackagesField.text.toString()
            .split(',')
            .map { it.trim() }
            .filter { it.isNotEmpty() }
        val valid = typed.filter(ShieldStateCodec::isValidPackageName)
        if (valid.size != typed.size) {
            showError("Some of those aren't package names and were left out.")
        }
        return valid.toSet()
    }

    private fun selectedIndex(group: RadioGroup, fallback: Int): Int {
        val checked = group.checkedRadioButtonId
        if (checked == View.NO_ID) return fallback
        val index = (0 until group.childCount).firstOrNull { group.getChildAt(it).id == checked }
        return index ?: fallback
    }

    private fun showError(message: String) {
        errorLine.text = message
        errorLine.visibility = View.VISIBLE
    }

    // ---------------------------------------------------------------------------------------
    // The app picker
    // ---------------------------------------------------------------------------------------

    /**
     * Apps with a launcher entry, or an empty list.
     *
     * ⚠️ **This returns almost nothing on Android 11+ (API 30) as the app is currently configured,
     * and that is a manifest gap, not a bug here.**
     *
     * `ShieldState.kt`'s KDoc says the picker "must therefore be built from `queryIntentActivities`
     * with a launcher-intent filter (visible by default, no permission)". The first half is right
     * and the parenthesis is wrong: package visibility filtering (Android 11) means other apps are
     * **not** visible by default. `queryIntentActivities` returns only packages the caller can
     * already see, and to see launchable apps the manifest needs
     *
     * ```xml
     * <queries><intent>
     *   <action android:name="android.intent.action.MAIN" />
     *   <category android:name="android.intent.category.LAUNCHER" />
     * </intent></queries>
     * ```
     *
     * — which is *not* the `QUERY_ALL_PACKAGES` sensitive permission and does not need a Play
     * declaration. `AndroidManifest.xml` is a different file owner in this pass, so the element is
     * not added here; it is filed as an issue, and until it lands the editor falls back to typed
     * package names so the feature is usable rather than broken.
     */
    private fun launchableApps(): List<Pair<String, String>> {
        val manager = context.packageManager ?: return emptyList()
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val resolved: List<ResolveInfo> = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                manager.queryIntentActivities(
                    intent,
                    PackageManager.ResolveInfoFlags.of(0L),
                )
            } else {
                @Suppress("DEPRECATION")
                manager.queryIntentActivities(intent, 0)
            }
        } catch (e: RuntimeException) {
            // A `TransactionTooLargeException` (wrapped) on a device with a very large app list is
            // the documented failure here. Degrading to the typed-package field is better than an
            // editor that crashes.
            return emptyList()
        }

        return resolved
            .mapNotNull { it.activityInfo }
            .filter { it.packageName != context.packageName }
            .map { it.packageName to it.loadLabel(manager).toString() }
            .distinctBy { it.first }
            .sortedBy { it.second.lowercase() }
    }

    // ---------------------------------------------------------------------------------------
    // Widget helpers
    // ---------------------------------------------------------------------------------------

    private fun heading(text: String) = TextView(context).apply {
        this.text = text
        textSize = 22f
        setPadding(0, 0, 0, PADDING)
    }

    private fun label(text: String) = TextView(context).apply {
        this.text = text
        textSize = 16f
        setPadding(0, PADDING, 0, 0)
    }

    private fun caption(text: String) = TextView(context).apply {
        this.text = text
        textSize = 13f
        alpha = 0.7f
    }

    private fun textField(
        hint: String,
        initial: String,
        lines: Int = 1,
        inputType: Int = InputType.TYPE_CLASS_TEXT,
    ) = EditText(context).apply {
        this.hint = hint
        setText(initial)
        this.inputType = if (lines > 1) {
            inputType or InputType.TYPE_TEXT_FLAG_MULTI_LINE
        } else {
            inputType
        }
        setLines(lines)

        // THE LINE THIS FILE'S HEADER IS ABOUT. Aura must not classify the user's own rule text,
        // and this is what stops it — `FieldTraits.from` rejects on this flag before the class
        // switch, so the S4 gate suppresses the pass.
        imeOptions = imeOptions or EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING

        // The cap the store applies anyway. Enforced at input too, so a long paste is refused
        // while the user can still see it rather than being silently truncated on save.
        filters = arrayOf<InputFilter>(InputFilter.LengthFilter(UserAuthoredText.MAX_LENGTH))

        layoutParams = LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT,
        )
    }

    private fun radioGroup(options: List<String>, selected: Int): RadioGroup =
        RadioGroup(context).apply {
            // `LinearLayout.VERTICAL`, not `RadioGroup.VERTICAL`: RadioGroup inherits the constant
            // from LinearLayout, and resolving an inherited Java static through the subclass name
            // is exactly the kind of thing that compiles on one Kotlin version and not the next.
            orientation = LinearLayout.VERTICAL
            options.forEachIndexed { index, option ->
                addView(
                    RadioButton(context).apply {
                        id = View.generateViewId()
                        text = option
                        isChecked = index == selected
                    },
                )
            }
        }

    private companion object {
        const val PADDING = 32

        /**
         * The recommended preset in the cooldown picker, and `Trigger`'s own default for a rule
         * built by any other path. Matches `Rule.kt`'s reasoning ("stops one bad conversation
         * producing six lockouts") — now a choice the user makes per rule, not a fixed value.
         */
        val DEFAULT_COOLDOWN: java.time.Duration = java.time.Duration.ofMinutes(15)
    }
}

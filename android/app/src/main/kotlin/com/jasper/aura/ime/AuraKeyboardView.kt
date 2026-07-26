package com.jasper.aura.ime

import android.content.Context
import android.widget.Button
import android.widget.LinearLayout

/**
 * The keyboard's input view.
 *
 * ⚠️ NOT COMPILED. NOT RUN. **AND THIS IS NOT A KEYBOARD.**
 *
 * It has three buttons. There is no QWERTY layout, no shift state, no long-press, no popup, no
 * suggestion strip, no emoji, no gesture typing. `docs/android/feasibility.md` §3.1 budgets 3–4
 * weeks for the real one and that estimate is not obviously wrong.
 *
 * That is deliberate for this scaffold. What the architecture needed to establish is the
 * **contract** between the key surface and the analysis pipeline — specifically that
 * [Callbacks.onTextInput] is the *only* thing that feeds the ring buffer and the authorship
 * ledger, which is what makes gate S3 mean anything. A full layout would be a lot of code that
 * does not test that contract and cannot be compiled here anyway.
 *
 * ## The one design constraint the real layout must not break
 *
 * Every path that inserts text must go through [Callbacks.onTextInput], and nothing else may call
 * `InputConnection.commitText`. The moment a suggestion strip, an emoji picker or a paste button
 * commits text directly, the authorship ledger over-counts and S3 stops protecting the person who
 * pasted an abusive message they received.
 *
 * A suggestion strip that inserts a word the *user* chose is a genuine judgement call — they did
 * author it, in the sense that matters — and it is not settled here. Filed as a decision.
 *
 * ## No Compose
 *
 * An `InputMethodService` is not a `LifecycleOwner`, so a `ComposeView` returned from
 * `onCreateInputView` crashes on first recomposition unless ViewTreeLifecycleOwner,
 * ViewTreeViewModelStoreOwner and ViewTreeSavedStateRegistryOwner are attached by hand. See
 * `docs/android/architecture-sketch.md` §2.1.
 */
class AuraKeyboardView(
    context: Context,
    private val callbacks: Callbacks,
) : LinearLayout(context) {

    interface Callbacks {
        /**
         * The single entry point for inserted text.
         *
         * The implementation commits to the `InputConnection` **and** records the insertion in
         * the authorship ledger, in that order, in one place. Splitting those two operations
         * across call sites is how S3 silently stops working.
         */
        fun onTextInput(text: CharSequence)

        fun onDeleteBackward()

        /** The globe key. Must always work. */
        fun onSwitchInputMethod()
    }

    init {
        orientation = HORIZONTAL

        // TODO — REPLACE WITH A REAL KEYBOARD. Blocker: 3–4 weeks of layout work, and it needs a
        // device to be worth starting. This placeholder exists so the service compiles and so the
        // input contract above is expressed in code rather than only in prose.
        addView(Button(context).apply { text = "a"; setOnClickListener { callbacks.onTextInput("a") } })
        addView(Button(context).apply { text = "⌫"; setOnClickListener { callbacks.onDeleteBackward() } })
        addView(Button(context).apply { text = "🌐"; setOnClickListener { callbacks.onSwitchInputMethod() } })
    }
}

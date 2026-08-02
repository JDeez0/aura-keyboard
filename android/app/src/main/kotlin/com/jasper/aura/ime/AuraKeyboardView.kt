package com.jasper.aura.ime

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.os.SystemClock
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.widget.LinearLayout
import android.widget.PopupWindow
import android.widget.TextView
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat

/**
 * The keyboard's input view.
 *
 * A real QWERTY layout: two letter rows, a shift/backspace row, a bottom row with a symbols
 * toggle, space, sentence punctuation and enter, plus a symbols layer for digits and the rest of
 * standard punctuation. Canvas-drawn rather than Compose — `InputMethodService` is not a
 * `LifecycleOwner`/`ViewModelStoreOwner`/`SavedStateRegistryOwner`, and a raw `ComposeView` here
 * crashes on first recomposition unless those are shimmed by hand. FlorisBoard has done that shim
 * in production; this is the "cheapest thing that is genuinely functional" version instead, on
 * the same reasoning `docs/android/architecture-sketch.md` §2.1 already gives for plain Views.
 *
 * Real keyboard behaviour beyond bare key-tapping: auto-capitalization (driven by the field's own
 * `EditorInfo` flags, pushed in via [setCapitalizationHint]), one-shot shift with double-tap caps
 * lock, held-backspace repeat-delete, and an enter key whose label reflects the field's actual
 * editor action (see [setEnterLabel] and `AuraInputMethodService.enterLabelFor`).
 *
 * Also real: long-press on a vowel or a handful of consonants (see [ACCENTS]) shows accented
 * variants in a small popup; sliding onto one and lifting commits it, lifting without moving
 * commits the plain letter. The popup is touch-transparent — this view keeps receiving every
 * touch event throughout, and drives the popup's highlight from those coordinates, rather than
 * forwarding events into a second view hierarchy. See [showAccentPopup] / [updateAccentSelection].
 *
 * Not done: long-press on symbol keys, multi-touch (one active pointer at a time), swipe typing,
 * emoji, a key-preview popup, sound feedback. All real gaps, none of them block exercising the
 * actual classifier/rule/intervention pipeline end-to-end, which is what this unblocks.
 *
 * ## The one design constraint this must not break
 *
 * Every path that inserts text goes through [Callbacks.onTextInput], and nothing else may call
 * `InputConnection.commitText`. [Callbacks.onEnter]'s newline fallback calls back into
 * [Callbacks.onTextInput] for exactly this reason rather than committing a newline itself — see
 * the call site in `AuraInputMethodService`.
 */
class AuraKeyboardView(
    context: Context,
    private val callbacks: Callbacks,
) : View(context) {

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

        /**
         * The enter key. Implementations should perform the editor's own action
         * (search/go/send/done) when one exists, and fall back to a newline — routed back through
         * [onTextInput], never committed directly — otherwise.
         */
        fun onEnter()
    }

    // ---------------------------------------------------------------------------------------
    // Layout model
    // ---------------------------------------------------------------------------------------

    private sealed interface KeyContent {
        data class Letter(val lower: String, val upper: String) : KeyContent
        data class Symbol(val char: String) : KeyContent
        data object Shift : KeyContent
        data object Backspace : KeyContent
        data object Space : KeyContent
        data object Enter : KeyContent
        data object Globe : KeyContent
        /** Shows "123" on the letters layer, "ABC" on the symbols layer. */
        data object LayerToggle : KeyContent
        /** Renders nothing, never hit-tests to an action. Keeps row widths aligned across layers. */
        data object Spacer : KeyContent
    }

    private data class KeyDef(val content: KeyContent, val weight: Float = 1f)

    private enum class Layer { LETTERS, SYMBOLS }

    private val lettersRows: List<List<KeyDef>> = run {
        fun letter(c: Char) = KeyDef(KeyContent.Letter(c.toString(), c.uppercaseChar().toString()))
        listOf(
            "qwertyuiop".map(::letter),
            "asdfghjkl".map(::letter),
            listOf(KeyDef(KeyContent.Shift, 1.5f)) +
                "zxcvbnm".map(::letter) +
                listOf(KeyDef(KeyContent.Backspace, 1.5f)),
            listOf(
                KeyDef(KeyContent.LayerToggle),
                KeyDef(KeyContent.Symbol(",")),
                KeyDef(KeyContent.Space, 4f),
                KeyDef(KeyContent.Symbol(".")),
                KeyDef(KeyContent.Enter, 1.5f),
            ),
        )
    }

    private val symbolsRows: List<List<KeyDef>> = run {
        fun symbol(c: Char) = KeyDef(KeyContent.Symbol(c.toString()))
        listOf(
            "1234567890".map(::symbol),
            "@#\$%&-+()".map(::symbol),
            listOf(KeyDef(KeyContent.Spacer, 1.5f)) +
                "*\"':;!?".map(::symbol) +
                listOf(KeyDef(KeyContent.Backspace, 1.5f)),
            listOf(
                KeyDef(KeyContent.LayerToggle),
                KeyDef(KeyContent.Symbol(",")),
                KeyDef(KeyContent.Space, 4f),
                KeyDef(KeyContent.Symbol(".")),
                KeyDef(KeyContent.Enter, 1.5f),
            ),
        )
    }

    private var layer = Layer.LETTERS
    private var shiftOn = false
    private var capsLock = false
    private var lastShiftTapUptime = 0L
    private var enterLabel = "⏎"

    private fun currentRows() = if (layer == Layer.LETTERS) lettersRows else symbolsRows

    /**
     * Pushed by the service after every mutation and on field focus. Ignored while [capsLock] is
     * held — a manual caps lock is a stronger statement than "this looks like a sentence start".
     */
    fun setCapitalizationHint(shouldCapitalize: Boolean) {
        if (capsLock) return
        if (shiftOn != shouldCapitalize) {
            shiftOn = shouldCapitalize
            invalidate()
        }
    }

    fun setEnterLabel(label: String) {
        if (enterLabel != label) {
            enterLabel = label
            invalidate()
        }
    }

    // ---------------------------------------------------------------------------------------
    // Geometry — recomputed whenever size or layer changes, never during touch handling
    // ---------------------------------------------------------------------------------------

    private var rowBounds: List<List<Pair<KeyDef, RectF>>> = emptyList()
    private var pressed: Pair<Int, Int>? = null // (rowIndex, keyIndex)
    private var activePointerId = MotionEvent.INVALID_POINTER_ID

    private val density = context.resources.displayMetrics.density
    private val rowHeightPx = 48f * density

    /**
     * The IME window has excluded the bottom side from inset-fitting since API 30
     * (`InputMethodService.onCreate`'s `setFitInsetsSides(Side.all() &amp; ~Side.BOTTOM)`), not
     * specifically because of Android 15's edge-to-edge enforcement — that comment used to
     * misattribute the cause and imply the problem disappears below targetSdk 35. It doesn't;
     * this has been true on every device back to Android 11.
     *
     * The real obstruction is `captionBar()`: when the framework wants the IME to draw its own
     * back-arrow/IME-switcher row (`ENABLE_HIDE_IME_CAPTION_BAR`), it installs a
     * `NavigationBarFrame` *inside the IME's own window*, `Gravity.BOTTOM`, at
     * `navigation_bar_frame_height` (48dp on AOSP) — and reports that as a `captionBar()` inset
     * source, not `navigationBars()`. `tappableElement()` used to be read here instead; it is
     * documented ("may be smaller than the real obstruction... elements should be aligned with
     * `getSystemWindowInsets()` instead") as a lower bound, not a sizing quantity, and on API
     * 26-28 androidx falls it back to `getSystemWindowInsets()` entirely — it happened to be
     * close enough on the one device this was tested on, not because it is the right inset.
     * `systemBars()` already includes both `navigationBars()` and `captionBar()`, and
     * `displayCutout()` covers the (rarer, but real in landscape) case of a bottom or side
     * notch the IME window also isn't fit against. `tappableElement()` is kept only as a floor.
     */
    private var bottomInsetPx = 0
    private var horizontalInsetPx = 0

    init {
        ViewCompat.setOnApplyWindowInsetsListener(this) { _, insets ->
            val bars = insets.getInsets(
                WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout(),
            )
            val tappable = insets.getInsets(WindowInsetsCompat.Type.tappableElement())
            val resolvedBottom = maxOf(bars.bottom, tappable.bottom)
            val resolvedHorizontal = maxOf(bars.left, bars.right)
            if (resolvedBottom != bottomInsetPx || resolvedHorizontal != horizontalInsetPx) {
                bottomInsetPx = resolvedBottom
                horizontalInsetPx = resolvedHorizontal
                requestLayout()
            }
            insets
        }
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val width = MeasureSpec.getSize(widthMeasureSpec)
        val height = (currentRows().size * rowHeightPx).toInt() + bottomInsetPx
        setMeasuredDimension(width, height)
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        recomputeBounds(w, h)
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        // The real inset (in particular `captionBar()`'s height) isn't known until the IME
        // window's frame is measured, which happens after this view attaches — so the first
        // dispatch this view receives can still be mid-transition. Requesting a fresh dispatch
        // on attach, rather than only reacting to whatever the framework delivers unprompted,
        // shrinks the window in which frame 0 renders with the wrong (usually zero) inset.
        ViewCompat.requestApplyInsets(this)
    }

    /**
     * A key-weight unit is `w / REFERENCE_ROW_WEIGHT` wide, fixed across every row — not each
     * row's own weights stretched to fill `w` independently. That distinction is the whole
     * layout: AOSP's own `rows_qwerty.xml` gives the ASDFGHJKL row the *same* `keyWidth="10%p"`
     * as the QWERTYUIOP row above it (10 keys of weight 1 = `REFERENCE_ROW_WEIGHT`), then offsets
     * it with `keyXPos="5%p"` — a dead half-key margin on each side, because 9 keys at that width
     * only span 90%. Stretching each row to 100% independently, as this file used to, makes the
     * 9-key row's keys *wider* than the 10-key row's and erases the margin entirely — the ASDF
     * row ends up hugging the edges when it should be inset.
     *
     * The bottom row is the deliberate exception: its space bar is meant to absorb whatever width
     * the other keys don't, the same way Gboard's does, so it keeps the old stretch-to-fill-`w`
     * behaviour instead of a fixed unit width.
     */
    private fun recomputeBounds(w: Int, h: Int) {
        val rows = currentRows()
        val keysHeight = h - bottomInsetPx
        val perRowHeight = keysHeight.toFloat() / rows.size
        // Usable width excludes a display cutout on either side (landscape on notched phones);
        // `horizontalInsetPx` is 0 on the overwhelming majority of devices/orientations.
        val usableWidth = w - 2 * horizontalInsetPx
        val unitWidth = usableWidth / REFERENCE_ROW_WEIGHT
        rowBounds = rows.mapIndexed { rowIndex, row ->
            val totalWeight = row.sumOf { it.weight.toDouble() }.toFloat()
            val top = rowIndex * perRowHeight
            val bottom = top + perRowHeight
            val isBottomRow = rowIndex == rows.size - 1
            var x = horizontalInsetPx + if (isBottomRow) 0f else (usableWidth - totalWeight * unitWidth) / 2f
            row.map { key ->
                val keyWidth =
                    if (isBottomRow) (key.weight / totalWeight) * usableWidth else key.weight * unitWidth
                val rect = RectF(x, top, x + keyWidth, bottom)
                x += keyWidth
                key to rect
            }
        }
    }

    // ---------------------------------------------------------------------------------------
    // Drawing
    // ---------------------------------------------------------------------------------------

    private var colors = KeyboardTheme.resolve(context)

    private val keyPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val keyPressedPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val keyActivePaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val backgroundPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER
        textSize = 18f * density
    }
    private val textOnActivePaint = Paint(textPaint)
    /** For word-length labels (the enter key's "Search"/"Done"/etc.) that would overflow at [textPaint]'s size. */
    private val smallTextPaint = Paint(textPaint).apply { textSize = 12f * density }
    private val smallTextOnActivePaint = Paint(smallTextPaint)

    private fun applyColors() {
        keyPaint.color = colors.keyFace
        keyPressedPaint.color = colors.keyPressed
        keyActivePaint.color = colors.keyActive
        backgroundPaint.color = colors.background
        textPaint.color = colors.textOnKey
        textOnActivePaint.color = colors.textOnActive
        smallTextPaint.color = colors.textOnKey
        smallTextOnActivePaint.color = colors.textOnActive
    }

    override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
        super.onConfigurationChanged(newConfig)
        colors = KeyboardTheme.resolve(context)
        applyColors()
        invalidate()
    }

    // Runs after the Paint properties above are constructed — a Kotlin class body's `init`
    // blocks and property initializers run in textual order, and the insets-listener `init`
    // block earlier in this file runs before those properties exist.
    init {
        applyColors()
    }

    private val keyMargin = 3f * density
    private val keyRadius = 8f * density

    override fun onDraw(canvas: Canvas) {
        canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), backgroundPaint)

        rowBounds.forEachIndexed { rowIndex, row ->
            row.forEachIndexed { keyIndex, (key, rect) ->
                if (key.content is KeyContent.Spacer) return@forEachIndexed

                val inset = RectF(
                    rect.left + keyMargin,
                    rect.top + keyMargin,
                    rect.right - keyMargin,
                    rect.bottom - keyMargin,
                )
                val active = isActive(key.content)
                val paint = when {
                    pressed == (rowIndex to keyIndex) -> keyPressedPaint
                    active -> keyActivePaint
                    else -> keyPaint
                }
                canvas.drawRoundRect(inset, keyRadius, keyRadius, paint)

                val label = labelFor(key.content)
                if (label.isNotEmpty()) {
                    val labelPaint = if (label.length > 2) {
                        if (active) smallTextOnActivePaint else smallTextPaint
                    } else {
                        if (active) textOnActivePaint else textPaint
                    }
                    val yCenter = inset.centerY() - (labelPaint.ascent() + labelPaint.descent()) / 2
                    canvas.drawText(label, inset.centerX(), yCenter, labelPaint)
                }
            }
        }
    }

    private fun isActive(content: KeyContent): Boolean = when (content) {
        KeyContent.Shift -> shiftOn
        KeyContent.LayerToggle -> layer == Layer.SYMBOLS
        else -> false
    }

    private fun labelFor(content: KeyContent): String = when (content) {
        is KeyContent.Letter -> if (shiftOn) content.upper else content.lower
        is KeyContent.Symbol -> content.char
        KeyContent.Shift -> if (capsLock) "⇪" else "⇧"
        KeyContent.Backspace -> "⌫"
        KeyContent.Space -> ""
        KeyContent.Enter -> enterLabel
        KeyContent.Globe -> "🌐"
        KeyContent.LayerToggle -> if (layer == Layer.LETTERS) "123" else "ABC"
        KeyContent.Spacer -> ""
    }

    // ---------------------------------------------------------------------------------------
    // Touch
    // ---------------------------------------------------------------------------------------

    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (accentPopup != null) {
            when (event.actionMasked) {
                MotionEvent.ACTION_MOVE -> updateAccentSelection(event.rawX)
                MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> {
                    commitAccentSelection()
                    clearPressed()
                }
                MotionEvent.ACTION_CANCEL -> {
                    dismissAccentPopup()
                    clearPressed()
                }
            }
            return true
        }

        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> {
                if (activePointerId != MotionEvent.INVALID_POINTER_ID) return true
                val index = event.actionIndex
                activePointerId = event.getPointerId(index)
                updatePressed(event.getX(index), event.getY(index))
            }
            MotionEvent.ACTION_MOVE -> {
                val pointerIndex = event.findPointerIndex(activePointerId)
                if (pointerIndex == -1) return true
                updatePressed(event.getX(pointerIndex), event.getY(pointerIndex))
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> {
                val pointerIndex = event.findPointerIndex(activePointerId)
                if (pointerIndex == -1) return true
                val firing = pressed
                val wasRepeating = backspaceRepeating
                clearPressed()
                if (firing != null && !wasRepeating) fire(firing)
            }
            MotionEvent.ACTION_CANCEL -> clearPressed()
        }
        return true
    }

    private fun updatePressed(x: Float, y: Float) {
        val hit = hitTest(x, y)
        if (hit != pressed) {
            cancelPendingLongPress()
            pressed = hit
            if (hit != null) {
                performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                val content = rowBounds.getOrNull(hit.first)?.getOrNull(hit.second)?.first?.content
                if (content is KeyContent.Backspace) {
                    postDelayed(backspaceRepeatStarter, BACKSPACE_INITIAL_DELAY_MS)
                } else if (content is KeyContent.Letter && ACCENTS.containsKey(content.lower.first())) {
                    postDelayed(accentLongPressRunnable, ACCENT_LONG_PRESS_DELAY_MS)
                }
            }
            invalidate()
        }
    }

    private fun clearPressed() {
        activePointerId = MotionEvent.INVALID_POINTER_ID
        cancelPendingLongPress()
        dismissAccentPopup()
        if (pressed != null) {
            pressed = null
            invalidate()
        }
    }

    private fun cancelPendingLongPress() {
        cancelBackspaceRepeat()
        removeCallbacks(accentLongPressRunnable)
    }

    // ---------------------------------------------------------------------------------------
    // Held backspace repeat-deletes, same as any real keyboard
    // ---------------------------------------------------------------------------------------

    private var backspaceRepeating = false

    private val backspaceRepeatTick = object : Runnable {
        override fun run() {
            callbacks.onDeleteBackward()
            postDelayed(this, BACKSPACE_REPEAT_INTERVAL_MS)
        }
    }

    private val backspaceRepeatStarter = Runnable {
        backspaceRepeating = true
        backspaceRepeatTick.run()
    }

    private fun cancelBackspaceRepeat() {
        removeCallbacks(backspaceRepeatStarter)
        removeCallbacks(backspaceRepeatTick)
        backspaceRepeating = false
    }

    // ---------------------------------------------------------------------------------------
    // Long-press accents
    // ---------------------------------------------------------------------------------------

    private var accentPopup: PopupWindow? = null
    private var accentOptions: List<String> = emptyList()
    private var accentTextViews: List<TextView> = emptyList()
    private var accentSelectedIndex = 0
    private var accentSlotLeft = 0f
    private var accentSlotWidth = 0f

    private val accentLongPressRunnable = Runnable { showAccentPopup() }

    private fun showAccentPopup() {
        val location = pressed ?: return
        val (rowIndex, keyIndex) = location
        val row = rowBounds.getOrNull(rowIndex) ?: return
        val (key, rect) = row.getOrNull(keyIndex) ?: return
        val content = key.content as? KeyContent.Letter ?: return
        val variants = ACCENTS[content.lower.first()] ?: return

        val base = if (shiftOn) content.upper else content.lower
        accentOptions = listOf(base) + variants.map { if (shiftOn) it.uppercaseChar().toString() else it.toString() }
        accentSelectedIndex = 0

        val container = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            setBackgroundColor(colors.keyPressed)
        }
        val textViews = accentOptions.map { label ->
            TextView(context).apply {
                text = label
                textSize = 20f
                setTextColor(colors.textOnKey)
                setPadding(
                    (16 * density).toInt(), (10 * density).toInt(),
                    (16 * density).toInt(), (10 * density).toInt(),
                )
            }
        }
        textViews.forEach { container.addView(it) }
        accentTextViews = textViews
        highlightAccentSlot(0)

        val screenLocation = IntArray(2)
        getLocationOnScreen(screenLocation)
        val slotWidthPx = (48 * density) // matches the row's own approximate key width scale
        accentSlotWidth = slotWidthPx
        val popupWidth = (slotWidthPx * accentOptions.size).toInt()
        val centerX = screenLocation[0] + rect.centerX()
        accentSlotLeft = centerX - popupWidth / 2f

        val popup = PopupWindow(container, popupWidth, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
            isTouchable = false
            isFocusable = false
            isClippingEnabled = false
        }
        popup.showAtLocation(
            this,
            Gravity.NO_GRAVITY,
            accentSlotLeft.toInt(),
            screenLocation[1] + rect.top.toInt() - (56 * density).toInt(),
        )
        accentPopup = popup
        performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
    }

    private fun updateAccentSelection(rawX: Float) {
        if (accentOptions.isEmpty() || accentSlotWidth <= 0f) return
        val index = (((rawX - accentSlotLeft) / accentSlotWidth).toInt())
            .coerceIn(0, accentOptions.size - 1)
        if (index != accentSelectedIndex) {
            highlightAccentSlot(index)
        }
    }

    private fun highlightAccentSlot(index: Int) {
        accentSelectedIndex = index
        accentTextViews.forEachIndexed { i, tv ->
            tv.setBackgroundColor(if (i == index) colors.keyActive else Color.TRANSPARENT)
        }
    }

    private fun commitAccentSelection() {
        val selection = accentOptions.getOrNull(accentSelectedIndex)
        dismissAccentPopup()
        if (selection != null) callbacks.onTextInput(selection)
    }

    private fun dismissAccentPopup() {
        accentPopup?.dismiss()
        accentPopup = null
        accentOptions = emptyList()
        accentTextViews = emptyList()
    }

    private fun hitTest(x: Float, y: Float): Pair<Int, Int>? {
        rowBounds.forEachIndexed { rowIndex, row ->
            row.forEachIndexed { keyIndex, (key, rect) ->
                if (key.content !is KeyContent.Spacer && rect.contains(x, y)) {
                    return rowIndex to keyIndex
                }
            }
        }
        return null
    }

    private fun fire(location: Pair<Int, Int>) {
        val (rowIndex, keyIndex) = location
        val row = rowBounds.getOrNull(rowIndex) ?: return
        val (key, _) = row.getOrNull(keyIndex) ?: return

        when (val content = key.content) {
            is KeyContent.Letter -> {
                callbacks.onTextInput(if (shiftOn) content.upper else content.lower)
            }
            is KeyContent.Symbol -> callbacks.onTextInput(content.char)
            KeyContent.Shift -> {
                val now = SystemClock.uptimeMillis()
                when {
                    capsLock -> {
                        capsLock = false
                        shiftOn = false
                    }
                    now - lastShiftTapUptime < DOUBLE_TAP_WINDOW_MILLIS -> {
                        capsLock = true
                        shiftOn = true
                    }
                    else -> shiftOn = !shiftOn
                }
                lastShiftTapUptime = now
                invalidate()
            }
            KeyContent.Backspace -> callbacks.onDeleteBackward()
            KeyContent.Space -> callbacks.onTextInput(" ")
            KeyContent.Enter -> callbacks.onEnter()
            KeyContent.Globe -> callbacks.onSwitchInputMethod()
            KeyContent.LayerToggle -> {
                layer = if (layer == Layer.LETTERS) Layer.SYMBOLS else Layer.LETTERS
                recomputeBounds(width, height)
                requestLayout()
                invalidate()
            }
            KeyContent.Spacer -> Unit
        }
    }

    private companion object {
        const val DOUBLE_TAP_WINDOW_MILLIS = 300L
        const val BACKSPACE_INITIAL_DELAY_MS = 450L
        const val BACKSPACE_REPEAT_INTERVAL_MS = 60L
        const val ACCENT_LONG_PRESS_DELAY_MS = 350L

        /**
         * The top letter row (`qwertyuiop`, 10 keys of weight 1) defines one key-weight unit as
         * `w / 10`. Every non-bottom row is measured against this same fixed unit rather than its
         * own weight total, so a shorter row (ASDFGHJKL, weight 9) comes out narrower and centred
         * instead of stretched to match the row above it. See [recomputeBounds].
         */
        const val REFERENCE_ROW_WEIGHT = 10f

        /** Accented variants offered on long-press, keyed by the base lowercase letter. */
        val ACCENTS: Map<Char, String> = mapOf(
            'a' to "àáâãäå",
            'e' to "èéêë",
            'i' to "ìíîï",
            'o' to "òóôõö",
            'u' to "ùúûü",
            'n' to "ñ",
            'c' to "ç",
            'y' to "ýÿ",
            's' to "śš",
            'z' to "źž",
            'g' to "ğ",
            'l' to "ł",
        )
    }
}

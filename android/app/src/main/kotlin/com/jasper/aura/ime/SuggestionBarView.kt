package com.jasper.aura.ime

import android.content.Context
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Paint
import android.view.MotionEvent
import android.view.View
import com.jasper.aura.core.suggest.Suggestion

/**
 * The suggestion/candidate strip above the keys. Port of the layout role
 * `app-host/keyboards/ios/SuggestionBarView.swift` plays — up to 3 slots, tap to apply, the
 * default slot visually distinguished so autocorrect-on-space has a visible preview.
 *
 * Canvas-drawn for the same reason [AuraKeyboardView] is: no Compose in the IME process.
 */
class SuggestionBarView(
    context: Context,
    private val onSelected: (Suggestion) -> Unit,
) : View(context) {

    private var suggestions: List<Suggestion> = emptyList()
    private var slotBounds: List<android.graphics.RectF> = emptyList()
    private var pressedSlot = -1

    private val density = context.resources.displayMetrics.density
    private val barHeightPx = (40f * density).toInt()

    private var colors = KeyboardTheme.resolve(context)

    private val backgroundPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val dividerPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER
        textSize = 15f * density
    }
    private val defaultTextPaint = Paint(textPaint).apply {
        isFakeBoldText = true
    }

    private fun applyColors() {
        backgroundPaint.color = colors.suggestionBackground
        dividerPaint.color = colors.suggestionDivider
        textPaint.color = colors.suggestionText
        defaultTextPaint.color = colors.suggestionText
    }

    init {
        applyColors()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        colors = KeyboardTheme.resolve(context)
        applyColors()
        invalidate()
    }

    fun setSuggestions(new: List<Suggestion>) {
        suggestions = new
        recomputeSlots(width)
        invalidate()
    }

    fun clearSuggestions() = setSuggestions(emptyList())

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        setMeasuredDimension(MeasureSpec.getSize(widthMeasureSpec), barHeightPx)
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        recomputeSlots(w)
    }

    private fun recomputeSlots(w: Int) {
        if (suggestions.isEmpty() || w == 0) {
            slotBounds = emptyList()
            return
        }
        val slotWidth = w.toFloat() / suggestions.size
        slotBounds = suggestions.indices.map { i ->
            android.graphics.RectF(i * slotWidth, 0f, (i + 1) * slotWidth, height.toFloat())
        }
    }

    override fun onDraw(canvas: Canvas) {
        canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), backgroundPaint)
        if (suggestions.isEmpty()) return

        suggestions.forEachIndexed { index, suggestion ->
            val bounds = slotBounds.getOrNull(index) ?: return@forEachIndexed
            if (index > 0) {
                canvas.drawLine(bounds.left, height * 0.2f, bounds.left, height * 0.8f, dividerPaint)
            }
            val paint = if (suggestion.isDefault) defaultTextPaint else textPaint
            val yCenter = bounds.centerY() - (paint.ascent() + paint.descent()) / 2
            canvas.drawText(suggestion.text, bounds.centerX(), yCenter, paint)
        }
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                pressedSlot = slotBounds.indexOfFirst { it.contains(event.x, event.y) }
                invalidate()
            }
            MotionEvent.ACTION_UP -> {
                val slot = slotBounds.indexOfFirst { it.contains(event.x, event.y) }
                if (slot == pressedSlot && slot in suggestions.indices) {
                    onSelected(suggestions[slot])
                }
                pressedSlot = -1
                invalidate()
            }
            MotionEvent.ACTION_CANCEL -> {
                pressedSlot = -1
                invalidate()
            }
        }
        return true
    }
}

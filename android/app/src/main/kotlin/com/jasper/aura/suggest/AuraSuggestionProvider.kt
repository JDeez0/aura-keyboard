package com.jasper.aura.suggest

import android.content.Context
import com.jasper.aura.AuraLog
import com.jasper.aura.core.suggest.LexiconLoader
import com.jasper.aura.core.suggest.LexiconSuggestionEngine
import java.io.IOException

/**
 * Loads the bundled lexicon and caches the suggestion engine, matching
 * [com.jasper.aura.classifier.AuraScorerProvider]'s pattern: the IME process is killed and
 * recreated often, so this is loaded once and cached rather than per `onCreateInputView`.
 */
object AuraSuggestionProvider {

    @Volatile
    private var cached: LexiconSuggestionEngine? = null

    fun engine(context: Context): LexiconSuggestionEngine {
        cached?.let { return it }
        synchronized(this) {
            cached?.let { return it }
            return load(context).also { cached = it }
        }
    }

    private fun load(context: Context): LexiconSuggestionEngine = try {
        val contents = context.assets.open(LEXICON_ASSET).bufferedReader().use { it.readText() }
        LexiconSuggestionEngine(LexiconLoader.parse(contents))
    } catch (e: IOException) {
        // A missing or unreadable lexicon degrades suggestions; it must never crash the keyboard.
        AuraLog.w("suggestion lexicon unavailable; suggestions disabled")
        LexiconSuggestionEngine(LexiconLoader.parse(""))
    }

    /**
     * Copied into `assets/` at build time from `app-host/keyboards/ios/lexicon-en.txt` by the
     * `copyLexicon` task in this module's `build.gradle.kts` — one canonical word list shared
     * with iOS, not a committed second copy that would drift.
     */
    private const val LEXICON_ASSET = "lexicon-en.txt"
}

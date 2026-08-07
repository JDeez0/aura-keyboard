package com.jasper.aura.ime

import android.content.Context
import android.content.res.Configuration
import android.content.res.Resources
import android.graphics.Color
import android.os.Build

/**
 * Keyboard color scheme: system dark/light mode, plus Material You dynamic color on API 31+
 * (`android.R.color.system_accent1_*`/`system_neutral*_*` — platform resources, not the
 * `com.google.android.material` library, which this module cannot depend on — see
 * `build.gradle.kts`'s "zero third-party dependencies in the keyboard target" rule). Below
 * API 31, or if a specific token is missing on a given OEM build, each color falls back to a
 * fixed value matching this file's own previous flat grey/blue scheme.
 *
 * Resolved once per [onConfigurationChanged] rather than read live per-draw: `Resources
 * .getColor` is not free, and colors only change on a configuration change (dark mode toggle,
 * or — on some OEMs — a wallpaper-driven palette change, which also delivers one).
 */
internal data class KeyboardColors(
    val background: Int,
    val keyFace: Int,
    val keyPressed: Int,
    val keyActive: Int,
    val textOnKey: Int,
    val textOnActive: Int,
    val suggestionBackground: Int,
    val suggestionText: Int,
    val suggestionDivider: Int,
)

internal object KeyboardTheme {

    fun resolve(context: Context): KeyboardColors {
        val isDark = (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES
        val dynamicAvailable = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S

        fun color(resId: Int, fallback: Int): Int {
            if (!dynamicAvailable) return fallback
            return try {
                context.getColor(resId)
            } catch (e: Resources.NotFoundException) {
                // Not every OEM ships every token on every API 31+ build. A missing color is a
                // cosmetic miss, never a reason to fail the keyboard.
                fallback
            }
        }

        return if (isDark) {
            KeyboardColors(
                background = color(android.R.color.system_neutral1_900, Color.rgb(0x2B, 0x2B, 0x2B)),
                keyFace = color(android.R.color.system_neutral1_800, Color.rgb(0x45, 0x45, 0x45)),
                keyPressed = color(android.R.color.system_neutral1_700, Color.rgb(0x58, 0x58, 0x58)),
                keyActive = color(android.R.color.system_accent1_300, Color.rgb(0x9E, 0xCB, 0xFF)),
                textOnKey = color(android.R.color.system_neutral1_50, Color.WHITE),
                textOnActive = color(android.R.color.system_neutral1_900, Color.BLACK),
                suggestionBackground = color(android.R.color.system_neutral1_1000, Color.rgb(0x23, 0x23, 0x23)),
                suggestionText = color(android.R.color.system_neutral1_50, Color.WHITE),
                suggestionDivider = color(android.R.color.system_neutral1_700, Color.rgb(0x3A, 0x3A, 0x3A)),
            )
        } else {
            KeyboardColors(
                background = color(android.R.color.system_neutral2_100, Color.rgb(0xD3, 0xD6, 0xDB)),
                keyFace = color(android.R.color.system_neutral1_0, Color.WHITE),
                keyPressed = color(android.R.color.system_neutral1_100, Color.rgb(0xE0, 0xE0, 0xE0)),
                keyActive = color(android.R.color.system_accent1_600, Color.rgb(0x1A, 0x73, 0xE8)),
                textOnKey = color(android.R.color.system_neutral1_900, Color.rgb(0x1A, 0x1A, 0x1A)),
                textOnActive = color(android.R.color.system_neutral1_50, Color.WHITE),
                suggestionBackground = color(android.R.color.system_neutral2_50, Color.rgb(0xE8, 0xEA, 0xED)),
                suggestionText = color(android.R.color.system_neutral1_900, Color.rgb(0x1A, 0x1A, 0x1A)),
                suggestionDivider = color(android.R.color.system_neutral2_200, Color.rgb(0xC4, 0xC7, 0xCC)),
            )
        }
    }
}

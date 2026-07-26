package com.jasper.aura

import android.app.Application
import android.os.Build
import android.os.StrictMode
import com.jasper.aura.ime.EditorInfoMapper

/**
 * ⚠️ NOT COMPILED. NOT RUN.
 *
 * Does two things, both of which exist to make failures loud on a developer's device rather than
 * silent in production.
 */
class AuraApplication : Application() {

    override fun onCreate() {
        super.onCreate()

        if (BuildConfig.DEBUG) {
            // 1. Pin the transcribed platform constants.
            //
            // `:core` restates `android.text.InputType`'s values as Kotlin literals so the S4
            // matrix can be tested without an SDK. A transcription error there is SILENT — the
            // password gate would simply stop firing. This is the only check that can catch it
            // until an instrumented test exists. See EditorInfoMapper.
            EditorInfoMapper.assertTranscribedConstantsMatchPlatform()

            // 2. Detect blocked background activity launches.
            //
            // The entire Android product thesis rests on the IME's BAL exemption
            // (`docs/android/feasibility.md` §1.2 and the citation block in
            // AuraInputMethodService). When a launch is refused the platform's default behaviour
            // is to DROP IT SILENTLY — no exception, no log, nothing. On a device where the
            // exemption does not hold, Aura would appear to work and simply never intervene.
            //
            // `detectBlockedBackgroundActivityLaunches` is API 35+
            // (`StrictMode.VmPolicy.Builder`), and it is the instrument spike A is specified to
            // use. `penaltyLog` rather than `penaltyDeath`: a crash in the IME process takes the
            // user's keyboard down mid-message, which is not an acceptable debug behaviour even
            // in a debug build.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
                StrictMode.setVmPolicy(
                    StrictMode.VmPolicy.Builder()
                        .detectBlockedBackgroundActivityLaunches()
                        .penaltyLog()
                        .build(),
                )
            }
        }
    }
}

package com.jasper.aura.shield

import android.content.Context
import com.jasper.aura.AuraLog
import com.jasper.aura.core.shield.ShieldState
import com.jasper.aura.core.shield.ShieldStateCodec
import java.io.File
import java.io.IOException
import java.time.Instant

/**
 * Persists [ShieldState] so a lockout survives the service being killed.
 *
 * ⚠️ NOT COMPILED. NOT RUN.
 *
 * The interesting half — the schema, the validation, the clamping, the corrupt-input behaviour —
 * is [ShieldStateCodec] in `:core`, and it has 9 tests. This class is file I/O and a lock.
 *
 * ## Why a file and not DataStore / Room / SharedPreferences
 *
 * `docs/android/architecture-sketch.md` §2.5 originally said Proto DataStore. See the header of
 * [ShieldStateCodec] for why that changed; the short version is that the guarantee has to come
 * from a validating parser, not from a library, and once you have one the wire format is a detail
 * — and a dependency in the module that also contains the IME is a cost with no offsetting
 * benefit (`docs/audits/threat-model.md` T5).
 *
 * ## Where the file lives, and the Android-specific storage question iOS does not have
 *
 * [Context.getFilesDir] is **credential-encrypted (CE)** storage: on a file-based-encryption
 * device it is unreadable until the user has unlocked the device once after boot. That is the
 * Android analogue of iOS's `NSFileProtectionCompleteUntilFirstUserAuthentication`, which is what
 * `docs/audits/threat-model.md` T2 requires for the signal queue.
 *
 * The manifest sets `android:directBootAware="false"` on the service and the receiver for exactly
 * this reason. The consequence is real and correct: **a lockout does not resume until the user
 * unlocks after a reboot.** Making the store device-encrypted (DE) so it could resume during
 * Direct Boot would put a list of the user's shielded apps in storage readable before first
 * unlock. Nothing of Aura's may live in DE storage.
 */
class ShieldStateStore(context: Context) {

    private val appContext = context.applicationContext
    private val file: File get() = File(appContext.filesDir, FILE_NAME)
    private val lock = Any()

    /**
     * Read the current state, dropping anything expired or invalid.
     *
     * A missing file, an unreadable file and a corrupt file all yield [ShieldState.empty] —
     * "nothing is blocked". That is the safe direction: the alternative is a user locked out by a
     * record nobody can parse, with no way to clear it.
     */
    fun load(now: Instant): ShieldState = synchronized(lock) {
        val text = try {
            if (!file.exists()) return@synchronized ShieldState.empty
            file.readText()
        } catch (e: IOException) {
            AuraLog.w("shield store unreadable")
            return@synchronized ShieldState.empty
        }
        ShieldStateCodec.decode(text, now)
    }

    /**
     * Read-modify-write under the lock.
     *
     * Both the IME (starting a lockout) and the monitor service (pruning, and AB-2's release-all)
     * write this file, and on Android they may or may not be in the same process depending on how
     * the IME is launched. `synchronized` covers the same-process case; the atomic rename below
     * covers the cross-process case to the extent a rename can — two processes writing
     * simultaneously will produce one of the two states, never a torn one.
     *
     * **A file lock would be stronger and is not used.** `FileChannel.lock()` on Android has a
     * history of OEM-specific misbehaviour and can block indefinitely, and this call sits on the
     * path that puts a block screen up. A torn write here costs at worst one lockout; a hang costs
     * the block. Noted as a known limitation rather than hidden.
     */
    fun update(transform: (ShieldState) -> ShieldState): ShieldState = synchronized(lock) {
        val now = Instant.now()
        val current = load(now)
        val next = transform(current).pruned(now)
        write(next)
        next
    }

    private fun write(state: ShieldState) {
        val encoded = ShieldStateCodec.encode(state)
        val temporary = File(appContext.filesDir, "$FILE_NAME.tmp")
        try {
            temporary.writeText(encoded)
            // Atomic within a filesystem: a reader sees either the old file or the new one.
            if (!temporary.renameTo(file)) {
                // renameTo can fail without throwing. Fall back to a direct write, which is not
                // atomic but is better than silently keeping stale state — a stale shield store
                // means a lockout that will not end.
                file.writeText(encoded)
                temporary.delete()
            }
        } catch (e: IOException) {
            AuraLog.w("shield store write failed")
        }
    }

    private companion object {
        /**
         * No extension and a boring name. Not obfuscation — AB-7 requires Aura to be conspicuous —
         * but there is no reason to advertise contents in a filename either.
         */
        const val FILE_NAME = "shield_state"
    }
}

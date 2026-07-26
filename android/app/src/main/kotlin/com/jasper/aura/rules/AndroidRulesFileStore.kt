package com.jasper.aura.rules

import android.content.Context
import com.jasper.aura.AuraLog
import com.jasper.aura.core.rules.RulesFileStoring
import com.jasper.aura.core.rules.RulesStoreException
import java.io.File
import java.io.FileOutputStream
import java.io.IOException

/**
 * The bytes. The only part of the rules store that touches Android.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * ⚠️ NOT COMPILED. NOT RUN. NOT TESTED — and this is the *only* file in the rules store of
 * which that is true.
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * There is no Android SDK on the machine this was written on (`echo $ANDROID_HOME` is empty;
 * `gradle auraBuildScope` prints "android sdk : NOT FOUND"), so every API call below was written
 * from documentation. That is the same disclaimer every other file in `:app` carries, and it is
 * why this class is as small as it is: the schema, the validation, the clamping, the migration,
 * the corrupt-input behaviour and the whole load/save state machine live in `:core`'s
 * `RuleStoring.kt` behind the [RulesFileStoring] seam, where 64 tests exercise them on a plain JVM.
 * What remains here is read, write, rename, delete.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * WHERE THE FILE LIVES, AND WHY IT IS NOT NEGOTIABLE
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * [Context.getFilesDir] and nothing else:
 *
 *  * **Not `getExternalFilesDir`.** External storage is world-readable to anything with
 *    `READ_EXTERNAL_STORAGE` on older API levels and is enumerable by the media store on newer
 *    ones. A file listing the apps a user has a difficult relationship with, plus their own
 *    sentences about why, does not go there.
 *  * **Not `createDeviceProtectedStorageContext()`.** `filesDir` is **credential-encrypted (CE)**
 *    storage: on a file-based-encryption device it is unreadable until the user has unlocked
 *    once after boot. That is the Android analogue of iOS's
 *    `NSFileProtectionCompleteUntilFirstUserAuthentication`, which `docs/audits/threat-model.md`
 *    T2 requires. `ShieldStateStore` makes the same choice for the same reason and accepts the
 *    same consequence: **nothing of Aura's works during Direct Boot**, which is correct.
 *  * **Not `SharedPreferences`.** An XML blob in `shared_prefs/` is a file with worse ergonomics
 *    and an in-memory mirror the app cannot control.
 *
 * Backup and device-transfer are excluded at the manifest level
 * (`data_extraction_rules.xml` excludes `domain="file"` for both channels), so this file does not
 * travel to a new phone. `docs/audits/threat-model.md`: "a user who restores to a new phone loses
 * their Aura history. For this product that is the RIGHT default."
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * THE ATOMIC WRITE, AND THE STEP PEOPLE SKIP
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * write-to-temp → **fsync** → rename. The fsync is the step that is usually missing, and without
 * it "atomic rename" guarantees less than people think: `rename(2)` is atomic with respect to
 * *other readers*, not with respect to *power loss*. On ext4 with `data=ordered` a rename can be
 * committed to the journal before the new file's data blocks are, so a crash at the wrong moment
 * leaves a correctly-named, zero-length file — which decodes as "fresh install", i.e. every rule
 * the user made, gone. Syncing the file descriptor before the rename closes that window.
 *
 * `File.renameTo` can fail by returning `false` rather than by throwing. That case is handled
 * explicitly (see [write]) instead of being swallowed by an unchecked boolean.
 */
class AndroidRulesFileStore(context: Context) : RulesFileStoring {

    private val appContext: Context = context.applicationContext

    private val file: File get() = File(appContext.filesDir, FILE_NAME)
    private val temporary: File get() = File(appContext.filesDir, "$FILE_NAME.tmp")
    private val quarantineFile: File get() = File(appContext.filesDir, QUARANTINE_NAME)

    override fun read(): String? {
        val target = file
        // A leftover `.tmp` means the last write died between the sync and the rename. The
        // previous document is intact, which is exactly what the temp-file dance is for, so the
        // orphan is removed rather than promoted — promoting it would mean trusting bytes whose
        // write never completed.
        if (temporary.exists()) temporary.delete()

        if (!target.exists()) return null
        return try {
            target.readText()
        } catch (e: IOException) {
            // A constant. The path is not logged: on a multi-user device it embeds the user id,
            // and `AuraLog`'s header is unambiguous that logcat has no redaction.
            AuraLog.w("rules store unreadable")
            throw RulesStoreException(RulesStoreException.Reason.UNREADABLE)
        } catch (e: OutOfMemoryError) {
            // `readText` on a hand-edited multi-gigabyte file. `:core` caps the *decoded* size but
            // cannot cap the read, so the cap has to exist on this side of the seam too.
            AuraLog.w("rules store oversize")
            throw RulesStoreException(RulesStoreException.Reason.UNREADABLE)
        }
    }

    override fun write(text: String) {
        val target = file
        val staging = temporary
        try {
            FileOutputStream(staging).use { stream ->
                stream.write(text.toByteArray(Charsets.UTF_8))
                stream.flush()
                // THE STEP THAT IS USUALLY MISSING. See the class header.
                stream.fd.sync()
            }
        } catch (e: IOException) {
            staging.delete()
            AuraLog.w("rules store staging write failed")
            throw RulesStoreException(RulesStoreException.Reason.WRITE_FAILED)
        }

        if (!staging.renameTo(target)) {
            // `renameTo` returns false rather than throwing. Deliberately NOT falling back to a
            // direct, non-atomic write over `target` — `ShieldStateStore` does exactly that, and it
            // is the right call there (stale shield state means a lockout that will not end, which
            // is worse than a torn write). Here the trade runs the other way round: a torn rules
            // file costs the user every rule they have made, and the caller can simply be told the
            // save failed and asked to try again.
            staging.delete()
            AuraLog.w("rules store rename failed")
            throw RulesStoreException(RulesStoreException.Reason.WRITE_FAILED)
        }
    }

    /**
     * Preserve bytes that failed to decode.
     *
     * Not atomic and not synced: the quarantine is a best-effort copy taken so a bad load is
     * reversible, and a failure to write it must not fail the load. `:core`'s store swallows the
     * exception for that reason.
     */
    override fun quarantine(text: String) {
        try {
            quarantineFile.writeText(text)
        } catch (e: IOException) {
            AuraLog.w("rules quarantine write failed")
            throw RulesStoreException(RulesStoreException.Reason.QUARANTINE_FAILED)
        }
    }

    /**
     * "Delete all my data."
     *
     * All three files, including the staging file — a `.tmp` left by a crashed write contains a
     * complete previous document, and an erase that leaves it behind is not an erase.
     *
     * ⚠️ **This is `unlink`, not a secure wipe.** On a modern FBE device the file's contents remain
     * on flash until the block is reused, and there is no userspace API that changes that. The
     * meaningful protection is that the whole `/data/user/…/files` directory is encrypted with a
     * key derived from the user's credential, and that Aura's data never leaves it. Stated here
     * rather than implied, because "delete all my data" is a claim the app makes to the user.
     */
    override fun delete() {
        val failed = listOf(file, temporary, quarantineFile)
            .filter { it.exists() && !it.delete() }
        if (failed.isNotEmpty()) {
            AuraLog.w("rules store delete incomplete")
            throw RulesStoreException(RulesStoreException.Reason.DELETE_FAILED)
        }
    }

    override fun hasQuarantine(): Boolean = quarantineFile.exists()

    override fun discardQuarantine() {
        quarantineFile.delete()
    }

    private companion object {
        /**
         * No extension and a boring name, matching `ShieldStateStore`. Not obfuscation — AB-7
         * requires Aura to be conspicuous — but there is no reason to advertise contents in a
         * filename either. The `.json` is omitted for the same reason: a file browser that offers
         * to open it in a viewer is a worse default than one that does not.
         */
        const val FILE_NAME = "rules_document"
        const val QUARANTINE_NAME = "rules_document.corrupt"
    }
}

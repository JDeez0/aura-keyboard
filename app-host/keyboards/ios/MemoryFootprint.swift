//
//  MemoryFootprint.swift
//  AuraKeyboard
//
//  How much memory the keyboard is actually using, and whether an embedding
//  model would fit beside it.
//
//  WHY NOT THE OBVIOUS API. `os_proc_available_memory()` looks like exactly the
//  right tool — it returns how many bytes remain before the process is killed —
//  and it is useless here: Apple documents it as returning 0 when the caller is
//  not an app, which includes every app extension. Calling it in the keyboard
//  returns zero, not a small number, and a probe built on it would have read
//  that as "no memory left" and been believed.
//
//  So this reads `phys_footprint` out of `task_info`, which is the figure the
//  kernel's own accounting is based on. Note that resident size and footprint
//  diverge sharply for memory-mapped files — which matters directly, because a
//  model loaded by mmap shows up in one and not the other, and the question
//  this file exists to answer is exactly "does the model fit".
//
//  WHAT WE ALREADY KNOW, so nobody re-derives it:
//    * the keyboard-extension ceiling is undocumented but sits near 70MB, and
//      it does NOT scale with device RAM — a 12GB iPhone 17 Pro gets the same
//      budget as a 4GB iPhone 11
//    * `com.apple.developer.kernel.increased-memory-limit` applies to the app
//      target only and does nothing for an extension
//    * exceeding it produces a JetsamEvent-*.ips report rather than a crash log
//      (Settings > Privacy & Security > Analytics & Improvements > Analytics
//      Data), where `lifetimeMax * pageSize` gives the peak the process reached
//      and the reason reads `per-process-limit`
//
//  BUCKETS, NOT NUMBERS, in the log. The privacy guard rejects interpolation in
//  a keyboard log message by SHAPE rather than by contents, and it is right to —
//  a check that takes the author's word for what a value holds protects nothing.
//  A 5MB bucket is enough to answer "are we at 30 or at 60", which is the whole
//  question.
//

import Foundation
#if canImport(Darwin)
import Darwin
import os
#endif

enum MemoryFootprint {

    /// The keyboard's current physical footprint in bytes, or nil where the
    /// call is unavailable. This is the number jetsam cares about.
    static func currentBytes() -> Int? {
        #if canImport(Darwin)
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Int(info.phys_footprint)
        #else
        return nil
        #endif
    }

    /// 5MB buckets. The bucket is a fact about Aura's own resource use and says
    /// nothing about what was typed, which is the line the privacy rules draw.
    static func bucketLabel(forBytes bytes: Int) -> String {
        let mb = bytes / 1_048_576
        let lower = (mb / 5) * 5
        return "\(lower)-\(lower + 5)MB"
    }
}

/// Simulates the memory an embedding model would occupy, so the question "does
/// a 23MB model fit beside the keyboard" can be answered WITHOUT converting a
/// model, writing any inference code, or shipping anything to the App Store.
///
/// Dirty pages on purpose: the allocation is written to, because clean or
/// untouched pages are not what the kernel charges a process for, and a ballast
/// that is never written measures nothing. A real model's weights are read on
/// every forward pass, so they are resident in the way this imitates.
///
/// OFF by default. Turning it on risks the keyboard being killed mid-sentence,
/// which is the entire point of the experiment and not something to inflict on
/// somebody who did not ask for it.
enum MemoryBallast {

    /// The measured on-disk size of `all-MiniLM-L6-v2` at int8, which is the
    /// smallest verified-licensed encoder that scored well enough to consider
    /// (90.4MB at fp32, a quarter of that at int8), plus a little for the
    /// tokenizer and runtime.
    static let embeddingModelEstimateMB = 25

    /// Set to a megabyte count to hold that much dirty memory for the lifetime
    /// of the keyboard. Zero means no ballast.
    static var holdMB = 0

    private static var held: UnsafeMutableRawPointer?
    private static var heldMB = 0

    static func apply() {
        guard holdMB != heldMB else { return }
        release()
        guard holdMB > 0 else { return }
        let bytes = holdMB * 1_048_576
        guard let p = malloc(bytes) else { return }
        // Touch every page so the kernel actually charges us for it. 16KB is
        // the page size on the devices this runs on.
        memset(p, 1, bytes)
        held = p
        heldMB = holdMB
    }

    static func release() {
        if let p = held { free(p) }
        held = nil
        heldMB = 0
    }
}

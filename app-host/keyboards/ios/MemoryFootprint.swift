//
//  MemoryFootprint.swift
//  AuraKeyboard
//
//  How much memory the keyboard is actually using.
//
//  Written to answer whether an on-device embedding model could fit beside the
//  keyboard. It answered that — 10-15MB settled, against a ceiling near 70MB —
//  and the model route was dropped for unrelated reasons (see
//  docs/research/embedding-classifier-plan.md). Kept because a keyboard
//  extension lives under a memory limit that is undocumented, unforgiving and
//  invisible until it kills you, so knowing the number is worth two log lines.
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
//  WHAT WE MEASURED AND ALREADY KNOW, so nobody re-derives it:
//    * this keyboard sits at 5-10MB on open and 10-15MB once the lexicon and
//      language model finish loading (founder's iPhone, iOS 26.6, 2026-08-16)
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

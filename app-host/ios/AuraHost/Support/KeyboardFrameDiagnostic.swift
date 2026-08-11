//
//  KeyboardFrameDiagnostic.swift
//  AuraHost (target: com.jasperdeen.aura)
//
//  KNOWN-12 diagnostic (2026-08-11 re-evaluation, finding F2): every measurement in the
//  KNOWN-12 investigation so far was taken from INSIDE the keyboard extension's process.
//  The visible symptom (host content pushed upward, Safari's address bar climbing) is
//  driven by the keyboard frame the SYSTEM REPORTS TO THE HOST APP — a value that has
//  never once been observed. This logs it, numerically and exactly, on every keyboard
//  notification, so a lockup repro typed into AuraHost yields the host-side trajectory
//  to line up against the extension-side capture on the same timeline.
//
//  Privacy: PG008 ("the keyboard target logs constants and nothing else") governs the
//  keyboard target, not this host-app target. This file logs only window/keyboard
//  geometry from system notifications — never text, never identifiers. DEBUG-only.
//

import UIKit
import os

final class KeyboardFrameDiagnostic {

    static let shared = KeyboardFrameDiagnostic()

    private let log = Logger(subsystem: "com.jasperdeen.aura", category: "kbdframe")
    private var installed = false
    private var observers: [NSObjectProtocol] = []

    /// Install once, from app startup. Compiles to a no-op outside DEBUG.
    func install() {
        #if DEBUG
        guard !installed else { return }
        installed = true

        let names: [(Notification.Name, String)] = [
            (UIResponder.keyboardWillShowNotification, "willShow"),
            (UIResponder.keyboardDidShowNotification, "didShow"),
            (UIResponder.keyboardWillChangeFrameNotification, "willChangeFrame"),
            (UIResponder.keyboardDidChangeFrameNotification, "didChangeFrame"),
            (UIResponder.keyboardWillHideNotification, "willHide"),
            (UIResponder.keyboardDidHideNotification, "didHide"),
        ]
        for (name, tag) in names {
            let token = NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: .main
            ) { [log] note in
                let begin = (note.userInfo?[UIResponder.keyboardFrameBeginUserInfoKey]
                             as? NSValue)?.cgRectValue ?? .null
                let end = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey]
                           as? NSValue)?.cgRectValue ?? .null
                let screen = UIScreen.main.bounds
                // .public on purpose: these are geometry values with no content risk,
                // and the whole point is reading exact numbers out of a syslog capture.
                log.info("[kbdframe] \(tag, privacy: .public) begin=\(begin.debugDescription, privacy: .public) end=\(end.debugDescription, privacy: .public) endHeight=\(end.height, format: .fixed(precision: 1), privacy: .public) screenH=\(screen.height, format: .fixed(precision: 1), privacy: .public)")
            }
            observers.append(token)
        }
        log.info("[kbdframe] diagnostic installed")
        #endif
    }
}

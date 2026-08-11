//
//  ProbeHostApp.swift
//  ProbeHost (com.jasperdeen.kbdprobe)
//
//  Trivial host for the KNOWN-12 control probe: one text field to summon the keyboard,
//  plus a live, on-screen display of every keyboard-frame value the system reports to
//  this host — so the repro needs no log capture at all to be read: the numbers are on
//  the screen above the keyboard while it happens. Geometry only, never text content.
//

import SwiftUI
import UIKit
import os

@main
struct ProbeHostApp: App {
    var body: some Scene {
        WindowGroup {
            ProbeView()
        }
    }
}

struct ProbeView: View {
    @State private var text = ""
    @StateObject private var frames = KeyboardFrameObserver()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("KbdProbe — KNOWN-12 control")
                .font(.headline)
            Text(frames.display)
                .font(.system(.footnote, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
            TextField("tap here, switch to the probe keyboard", text: $text)
                .textFieldStyle(.roundedBorder)
            Text("Protocol: focus the field, dismiss and reopen the keyboard 6+ times. Watch endHeight across cycles.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding()
    }
}

final class KeyboardFrameObserver: ObservableObject {
    @Published var display: String = "no keyboard events yet"
    private var history: [String] = []
    private let log = Logger(subsystem: "com.jasperdeen.kbdprobe", category: "kbdframe")
    private var observers: [NSObjectProtocol] = []

    init() {
        let names: [(Notification.Name, String)] = [
            (UIResponder.keyboardWillShowNotification, "willShow"),
            (UIResponder.keyboardDidShowNotification, "didShow"),
            (UIResponder.keyboardWillChangeFrameNotification, "willChange"),
            (UIResponder.keyboardWillHideNotification, "willHide"),
        ]
        for (name, tag) in names {
            observers.append(NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] note in
                guard let self else { return }
                let end = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey]
                           as? NSValue)?.cgRectValue ?? .null
                let line = String(format: "%@ endY=%.0f endH=%.0f", tag, end.origin.y, end.height)
                self.log.info("[kbdframe] \(line, privacy: .public)")
                self.history.append(line)
                if self.history.count > 8 { self.history.removeFirst() }
                self.display = self.history.joined(separator: "\n")
            })
        }
    }
}

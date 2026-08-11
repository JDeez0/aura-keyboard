//
//  KeyboardViewController.swift
//  ProbeKeyboard (com.jasperdeen.kbdprobe.keyboard)
//
//  KNOWN-12 control probe. This is Apple's stock keyboard-extension template shape,
//  kept deliberately inert:
//
//    - NO height constraint of any kind (the system's own sizing is left alone)
//    - NO timers, NO polling, NO private-API access, NO KVC
//    - NO model/lexicon loading, NO app-group access, NO XPC beyond what the
//      extension point itself does
//    - root view untouched (default TAMIC, default background)
//
//  The ONLY addition over the literal template is a passive on-screen label showing
//  the live view/window heights, updated from viewDidLayoutSubviews (an override the
//  template already has a slot for — it installs no layout behavior of its own).
//  Geometry only, never text. If this keyboard's container also grows to full screen
//  and locks up, KNOWN-12 is environmental, not Aura's code.
//

import UIKit
import os

class KeyboardViewController: UIInputViewController {

    private let nextKeyboardButton = UIButton(type: .system)
    private let geometryLabel = UILabel()
    private let log = Logger(subsystem: "com.jasperdeen.kbdprobe", category: "probe")

    override func viewDidLoad() {
        super.viewDidLoad()

        // Stock template: a next-keyboard (globe) button, positioned with the same
        // two constraints the template uses. Nothing else touches layout.
        nextKeyboardButton.setTitle(
            NSLocalizedString("🌐 Next Keyboard", comment: ""), for: [])
        nextKeyboardButton.sizeToFit()
        nextKeyboardButton.translatesAutoresizingMaskIntoConstraints = false
        nextKeyboardButton.addTarget(
            self, action: #selector(handleInputModeList(from:with:)),
            for: .allTouchEvents)
        view.addSubview(nextKeyboardButton)
        NSLayoutConstraint.activate([
            nextKeyboardButton.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 12),
            nextKeyboardButton.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12),
        ])

        geometryLabel.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        geometryLabel.textAlignment = .center
        geometryLabel.numberOfLines = 2
        geometryLabel.text = "probe"
        geometryLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(geometryLabel)
        NSLayoutConstraint.activate([
            geometryLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            geometryLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Passive reads of public geometry only. This is the probe's entire output.
        let vh = view.bounds.height
        let wh = view.window?.bounds.height ?? -1
        let sh = UIScreen.main.bounds.height
        geometryLabel.text = String(format: "view %.0f  win %.0f", vh, wh)
        log.info("[probe] layout view=\(vh, format: .fixed(precision: 1), privacy: .public) window=\(wh, format: .fixed(precision: 1), privacy: .public) screen=\(sh, format: .fixed(precision: 1), privacy: .public)")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        log.info("[probe] viewWillAppear")
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        log.info("[probe] viewWillDisappear")
    }
}

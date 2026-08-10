//
//  AuraKeyboardExerciseUITests.swift
//  AuraHostUITests
//
//  KNOWN-12 (docs/KNOWN-ISSUES.md): unattended, scriptable exercising of the
//  keyboard extension. Not a pass/fail assertion suite -- there is nothing to
//  assert here that isn't already covered by the on-device syslog capture
//  this is meant to feed. Its only job is to open/dismiss/switch the keyboard
//  many times in a row with no human physically tapping the phone, so a long,
//  dense capture can be gathered unattended.
//
//  2026-08-08: merged into a single test method. The previous two-method
//  split (`testEnableAuraKeyboard`, `testExerciseKeyboardRepeatedly`) needed
//  a `simctl uninstall` between builds to re-strip Screen Time extensions,
//  which silently wiped Aura back out of the system's enabled-keyboards list
//  -- undoing the enable step's effect before the exercise step ever ran.
//  Running both in one continuous test, one process, no uninstall in
//  between, removes that failure mode entirely. Whether the keyboard switch
//  actually landed on Aura (as opposed to staying on the system keyboard) is
//  verified externally, from the caller, against the same `AuraKeyboard`
//  process log this whole investigation already relies on -- not from an
//  in-test UI assertion, which would need a bulletproof "this control proves
//  it's Aura, not the system keyboard" signal that this file's own author
//  could not confidently establish from Apple's public accessibility
//  surface alone. `AuraKeyboard` logging `viewDidLoad`/`viewWillAppear`
//  lifecycle markers during the run *is* that proof, and it is exactly what
//  every other diagnostic capture in this project already treats as ground
//  truth.
//
//  Each step is defensive (existence checks with generous timeouts, no force
//  unwraps) because the exact accessibility tree of Settings/Reminders
//  across iOS versions is not something this file can verify without
//  running it -- a missing element should skip that step rather than crash
//  the whole run and lose whatever the capture already gathered.
//

import XCTest

final class AuraKeyboardExerciseUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    /// The whole flow, in one process: enable Aura + Full Access in Settings
    /// (idempotent -- safe even if already enabled from a previous run),
    /// then open Reminders and exercise the keyboard.
    /// `iterationCount`/`pauseSeconds` are the two knobs to change for a
    /// longer or denser unattended run.
    func testEnableAndExerciseKeyboard() throws {
        enableAuraKeyboard()

        let iterationCount = 20
        let pauseSeconds: UInt32 = 2

        let reminders = XCUIApplication(bundleIdentifier: "com.apple.reminders")
        reminders.launch()

        // First launch on a fresh Simulator shows a one-time "Welcome to
        // Reminders" onboarding screen with a "Continue" button -- confirmed
        // via screenshot while writing this. Short timeout: only dismiss it
        // if it's actually there, don't wait on every subsequent run once
        // it's been seen once.
        _ = tapByText(reminders, "Continue", timeout: 5)

        if !tapByText(reminders, "New Reminder", timeout: 8) {
            _ = tapByText(reminders, "Add", timeout: 5)
        }

        let titleField = reminders.textFields.firstMatch
        guard titleField.waitForExistence(timeout: 10) else {
            print("AuraKeyboardExerciseUITests: Reminders hierarchy at failure -->")
            print(reminders.debugDescription)
            XCTFail("Reminders title field never appeared -- cannot drive the keyboard without it")
            return
        }
        tapRobustly(titleField)
        sleep(1)

        // Force exactly one keyboard switch. An earlier version's "stop
        // once any keys exist" pre-check exited before ever tapping,
        // because the *system* keyboard's own keys already satisfy that
        // condition the instant a text field is focused. With exactly two
        // keyboards enabled (system default + Aura, from
        // `enableAuraKeyboard()`), one tap deterministically selects Aura.
        // Broad predicate match (not an exact label) because the exact
        // accessible label for this control wasn't confirmed by any
        // `debugDescription` dump captured while writing this -- the
        // keyboard's own elements didn't show up in the dumped app tree at
        // all, suggesting they may live in a separate window XCUITest
        // doesn't traverse by default, which is exactly why this reaches
        // for `.buttons` (queries against the frontmost app do include
        // cross-window system elements at tap-time even when
        // `debugDescription` doesn't print them).
        let nextKeyboard = reminders.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] 'keyboard' OR identifier CONTAINS[c] 'keyboard' OR label CONTAINS[c] 'globe'")
        ).firstMatch
        if nextKeyboard.waitForExistence(timeout: 5) {
            tapRobustly(nextKeyboard)
            print("AuraKeyboardExerciseUITests: tapped a next-keyboard control")
        } else {
            print("AuraKeyboardExerciseUITests: no next-keyboard control found -- may still be on the system keyboard")
        }
        sleep(2)

        // A fixed point near the top of the screen, well above where the
        // title field or keyboard ever render -- a coordinate tap here
        // can't hit a "not hittable" element the way an `.otherElements`
        // lookup can (an earlier version's failure: it matched a
        // full-screen background container, not an interactive control).
        let safeDismissPoint = reminders.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06))

        for i in 0..<iterationCount {
            // Dismiss: tap "Cancel" if Reminders' chrome happens to show it,
            // otherwise tap the fixed safe point above. Reopen by tapping
            // the title field again. This exercises the exact
            // viewWillDisappear -> viewWillAppear cycle KNOWN-12 is about,
            // the same way manual dismiss/reopen testing did -- and matches
            // the founder's own repro steps (typing in a text field, closing
            // the keyboard, reopening it).
            if !tapByText(reminders, "Cancel", timeout: 3) {
                safeDismissPoint.tap()
            }
            sleep(1)
            tapRobustly(titleField)
            sleep(pauseSeconds)
            print("AuraKeyboardExerciseUITests: iteration \(i + 1)/\(iterationCount) complete")
        }
    }

    /// Add the Aura keyboard in Settings and grant Full Access, if not
    /// already done. Safe to run repeatedly -- every step checks for the
    /// next screen's expected element before acting, so it no-ops past
    /// whatever's already configured instead of erroring.
    private func enableAuraKeyboard() {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        // 2026-08-08: a run immediately following other UI automation in the
        // same process failed to navigate past the Settings root at all --
        // the very first "General" tap silently did nothing (confirmed via
        // a `debugDescription` dump still showing the root screen). Standalone
        // runs earlier the same night, with nothing preceding them in the
        // same process, worked. A fixed settle delay after `launch()` is the
        // cheapest way to rule timing out before chasing anything else.
        sleep(2)

        // Settings' rows are frequently `cell`s whose accessible label lives
        // on the cell itself, not a nested staticText -- `tapByText` below
        // searches broadly (any element type, any depth) instead of
        // guessing the exact element kind up front.
        tapByText(settings, "General", timeout: 10)
        sleep(1)
        tapByText(settings, "Keyboard", timeout: 10)
        sleep(1)
        tapByText(settings, "Keyboards", timeout: 10)
        sleep(1)

        if elementByText(settings, "Add New Keyboard…").waitForExistence(timeout: 5) {
            tapByText(settings, "Add New Keyboard…", timeout: 5)
            tapByText(settings, "Aura", timeout: 10)
        }

        // "Aura" already present in the Keyboards list -- open it directly to
        // check/grant Full Access instead.
        if elementByText(settings, "Aura").waitForExistence(timeout: 3) {
            tapByText(settings, "Aura", timeout: 3)
            if settings.switches["Allow Full Access"].waitForExistence(timeout: 5) {
                let fullAccess = settings.switches["Allow Full Access"]
                if fullAccess.value as? String == "0" {
                    fullAccess.tap()
                    if settings.alerts.buttons["Allow Full Access"].waitForExistence(timeout: 5) {
                        settings.alerts.buttons["Allow Full Access"].tap()
                    }
                }
            }
        }

        print("AuraKeyboardExerciseUITests: final Settings screen -->")
        print(settings.debugDescription)

        settings.terminate()
    }

    /// Settings/Reminders rows are `Button`s whose own `label` is the
    /// visible text (confirmed via `debugDescription` dumps captured while
    /// writing this file -- e.g. `Button, identifier:
    /// 'com.apple.settings.general', label: 'General'`), so `.buttons[text]`
    /// is tried first as the precise, standard query. The broader `.any`
    /// descendant search is a fallback for screens where the tappable
    /// element turns out to be something else (a cell, a static text with
    /// its own gesture recognizer).
    private func elementByText(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        let button = app.buttons[text]
        if button.exists { return button }
        return app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", text)).firstMatch
    }

    /// `element.tap()` tries an AX "scroll to visible" action first, which
    /// this Simulator/iOS combination fails with `kAXErrorCannotComplete`
    /// even for elements already fully on screen (seen across three
    /// unrelated apps/elements while writing this -- a Simulator-side
    /// accessibility quirk, not anything specific to this project's UI). A
    /// coordinate tap synthesizes a raw touch at the element's current
    /// on-screen point directly, bypassing that AX call entirely.
    private func tapRobustly(_ element: XCUIElement) {
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    @discardableResult
    private func tapByText(_ app: XCUIApplication, _ text: String, timeout: TimeInterval) -> Bool {
        let element = elementByText(app, text)
        guard element.waitForExistence(timeout: timeout) else { return false }
        tapRobustly(element)
        return true
    }
}

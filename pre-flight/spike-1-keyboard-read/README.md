# Spike 1 — Keyboard Text-Read + Memory Check (throwaway)

**Goal:** prove the three hardest keyboard facts on the **iPhone 15** before committing to the full build:
1. ✅ A custom keyboard with **Full Access** can read typed text via `UITextDocumentProxy`.
2. ✅ The keyboard is **functional without Full Access** (App Store requirement — hurdle H1).
3. ✅ Total memory footprint stays **<50 MB** under real use (the ~60–70 MB Jetsam cap — hurdle H4).
4. ✅ A trivial in-keyboard "reflect card" view can be shown/hidden on demand.

**Time:** 1–2 hours at a Mac. **Throwaway** — do not build on this; it's a feasibility probe.
**Platform:** iOS (Mac + Xcode + your iPhone 15). Cannot be done in the iOS Simulator for the memory check (simulator allows far more RAM than the cap — it lies).

> This runbook is copy-paste-ready. You'll create a fresh Xcode project, paste the Swift, run on the iPhone 15, and watch the console.

---

## Step 1 — Create the project

1. Xcode → **File → New → Project**.
2. **iOS → App**. Name: `AuraSpike1`. Language: **Swift**, Interface: **SwiftUI** (we'll add the keyboard target next).
3. Save anywhere.

## Step 2 — Add the Keyboard Extension target

1. **File → New → Target**.
2. **iOS → Keyboard Extension**. Name: `AuraKeyboard`.
3. Finish. When Xcode asks "Activate AuraKeyboard scheme?" → **Activate**.

You now have:
- `AuraSpike1/` — the host app (we barely use it).
- `AuraKeyboard/` — the keyboard extension. Its main file is `KeyboardViewController.swift`.

## Step 3 — Configure Full Access capability (info.plist)

In the `AuraKeyboard` target → **Info**:
- Expand `NSExtension` → `NSExtensionAttributes`.
- Set **`RequestsOpenAccess`** = `YES`.

This is what lets us read typed text *when the user enables Full Access*.

## Step 4 — Replace `KeyboardViewController.swift`

Replace the entire contents of `AuraKeyboard/KeyboardViewController.swift` with:

```swift
import UIKit
import OSLog

// SPIKE ONLY — proves text-read + two-mode + memory budget. Throwaway.
class KeyboardViewController: UIInputViewController {

    private let log = OSLog(subsystem: "com.aura.spike1", category: "keyboard")
    private var memoryTimer: Timer?
    private var readCount = 0
    private var peakFootprintMB = 0.0

    // Everything the spike needs to *observe* goes on screen, not into os_log.
    // You are holding the phone while you run this; the console is not the only
    // place a number can appear, and it is the only one that persists.
    private let statusLabel: UILabel = {
        let l = UILabel()
        l.text = "SPIKE: ready"
        l.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        l.textAlignment = .center
        l.numberOfLines = 2
        l.translatesAutoresizingMaskIntoConstraints = false
        return l
    }()

    // A trivial "reflect card" — just a label we toggle.
    private let reflectCard: UILabel = {
        let l = UILabel()
        l.text = "💬 Aura noticed intensity. Pause?"
        l.backgroundColor = UIColor.systemTeal.withAlphaComponent(0.9)
        l.textColor = .white
        l.textAlignment = .center
        l.font = .systemFont(ofSize: 14, weight: .medium)
        l.layer.cornerRadius = 10
        l.clipsToBounds = true
        l.isHidden = true
        l.translatesAutoresizingMaskIntoConstraints = false
        return l
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        // Two literals rather than one format string. `hasFullAccess` is a device
        // setting, not typed text — but the keyboard target's rule is "constants only",
        // with no carve-out for values that happen to be safe today. A rule with an
        // exception is a rule that gets an exception added to it.
        if hasFullAccess {
            os_log("SPIKE: viewDidLoad, full access ON", log: log, type: .info)
        } else {
            os_log("SPIKE: viewDidLoad, full access OFF", log: log, type: .info)
        }
        view.addSubview(reflectCard)
        view.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            reflectCard.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            reflectCard.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            reflectCard.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            reflectCard.heightAnchor.constraint(equalToConstant: 36),

            statusLabel.topAnchor.constraint(equalTo: reflectCard.bottomAnchor, constant: 6),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Sample memory every 2s — proves we stay under the Jetsam cap.
        memoryTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.reportMemory()
        }
        // If no Full Access, show a gentle, non-blocking hint (never hard-block typing).
        if !hasFullAccess {
            reflectCard.text = "ℹ️ Enable Full Access in Settings for Aura's full features."
            reflectCard.isHidden = false
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        memoryTimer?.invalidate()
    }

    // Read text around the cursor on each selection change / input.
    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        guard hasFullAccess else { return }   // no read without Full Access
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let after  = textDocumentProxy.documentContextAfterInput ?? ""
        readCount += 1

        // Nothing derived from the buffer is logged. Nothing derived from the buffer is
        // even COMPUTED here beyond `.count`. The lengths go on screen, where you read
        // them off the phone in your hand and they vanish when the keyboard closes.
        statusLabel.text = "reads \(readCount)   before \(before.count)   after \(after.count)"

        // FAKE escalation trigger: if the buffer is long enough, show the card.
        if before.count > 40 && reflectCard.isHidden {
            reflectCard.text = "💬 Aura noticed intensity. Pause?"
            reflectCard.isHidden = false
        }
    }

    private func reportMemory() {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info>.size / MemoryLayout<integer_t>.size)
        let kerr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        if kerr == KERN_SUCCESS {
            // phys_footprint is the number the Jetsam killer watches.
            let mb = Double(info.phys_footprint) / 1_048_576.0
            peakFootprintMB = max(peakFootprintMB, mb)
            // The exact number goes on screen — that is the number you write down.
            statusLabel.text = String(format: "mem %.1f MB   peak %.1f MB", mb, peakFootprintMB)
            // The console gets a band, not a value: a literal per branch, no format
            // specifier. That is all the console is for here — "did we cross a line".
            if mb >= 60 {
                os_log("SPIKE: footprint over 60 MB — Jetsam range", log: log, type: .fault)
            } else if mb >= 50 {
                os_log("SPIKE: footprint over 50 MB — over budget", log: log, type: .error)
            }
        }
    }
}
```

### Why the previous version of this file was a leak

The code above used to read:

```
let sample = before.suffix(3)
let derivedHash = abs(sample.hashValue % 1000)
os_log("SPIKE: read #%d  beforeLen=%d  afterLen=%d  derivedSig=%d", ..., derivedHash)
```

with the comment *"Log only length + a derived signal (a hash of last 3 chars) — never the
raw text, to honor the privacy posture even in the spike."* That comment is the bug. Three
things were wrong with it, and all three recur in real codebases:

1. **A hash of text is text.** `derivedSig` is a ~10-bit fingerprint of the last three
   characters the user typed, written to the unified log at public visibility, once per
   keystroke, with a timestamp. Given the trigram distribution of English and a sequence of
   these values across a message, recovering what was typed is a dictionary attack against
   1000 buckets — not a theoretical one. Hashing is a lossy *encoding* of a value, not a
   different kind of value. "Derived" is not a synonym for "safe": the classifier score is
   derived too, and it is safe because it is a single scalar that collapses the whole
   buffer, not a per-position function of the characters.
2. **`%d` is not redacted.** A rule that bans `%{public}` and stops there misses this
   entirely, because `os_log`'s automatic redaction applies to `%@` — scalars logged with
   `%d`, `%f`, `%u` are always public. That is why `scripts/privacy_guard.py` PG008 rejects
   *every* format specifier in this target rather than just the obvious one.
3. **It was in a document telling people to copy it.** This file says "copy-paste-ready"
   at the top. Spike code that is wrong here is wrong in the product a fortnight later,
   with the reassuring comment carried along intact.

The replacement takes nothing from the buffer except `.count`, puts every runtime value on
screen instead of in a log, and leaves the console carrying only literals. The lengths are
still visible while you run the spike; they are simply not persisted to a store that
outlives the process and is readable off the device.

> Note on the privacy posture: the discipline this spike is demonstrating is not "log
> carefully" — it is **the keyboard process logs constants and nothing else**. Anything you
> need to see, put on screen. Start that now; it is much harder to retrofit.

## Step 5 — Build & run on the iPhone 15

1. Plug in your iPhone 15. Select the **AuraSpike1** scheme + the device.
2. **Run** (Cmd+R). The host app launches (blank is fine).
3. Open **Settings → General → Keyboard → Keyboards → Add New Keyboard** → enable **AuraKeyboard**.
4. **Enable Full Access:** tap AuraKeyboard in the list → **Allow Full Access**. (Read Apple's warning — that's the friction we're studying.)
5. Open **Notes** (or any text field). Long-press the globe 🌐 → select AuraKeyboard.
6. **Type ~50 characters.**

## Step 6 — Watch the phone, then the console

**The numbers are on the phone.** The status line under the reflect card updates live:

```
reads 14   before 52   after 0
mem 31.4 MB   peak 33.8 MB
```

Watch `before` grow as you type — that is proof the text read works — and watch `peak`
while you type hard for a minute. **Write the peak number down**; it is the deliverable.

**The console is the alarm, not the readout.** Filter by `SPIKE` in Xcode → Window →
Devices and Simulators → your iPhone → Open Console. You should see only:

```
SPIKE: viewDidLoad, full access ON
```

…and, if something is wrong, one of:

```
SPIKE: footprint over 50 MB — over budget
SPIKE: footprint over 60 MB — Jetsam range
```

If you see nothing but the first line, the spike passed. A console that stays quiet is the
point: everything a keyboard logs is written to a device-wide store that outlives the
process and can be read off the phone, so the keyboard logs lifecycle constants and
nothing else. See "Why the previous version of this file was a leak" above.

And the reflect card should appear once you pass ~40 chars.

---

## What "pass" looks like (acceptance criteria)

- [ ] **Two-mode works:** with Full Access OFF, the keyboard still types and shows the gentle hint (no hard block). With Full Access ON, it reads text + shows the reflect card.
- [ ] **Text read works:** the on-screen `reads` counter increments and `before` grows as you type.
- [ ] **Memory under budget:** the on-screen `peak` stays **<50 MB** during sustained typing, and no `over 50 MB` line appears in the console. If it climbs toward 60 MB or the keyboard "disappears" (Jetsam kill), **that's a critical finding** — report it; the production design must be leaner.
- [ ] **Globe button present:** you can switch back to the system keyboard (App Store hard requirement).
- [ ] **No crash** on switching keyboards repeatedly (catches the strong-reference leak — hurdle H4).

---

## If something fails

- **Keyboard doesn't appear in Settings:** the target's `Info.plist` `NSExtensionPointIdentifier` must be `com.apple.keyboard-service`; Xcode's Keyboard Extension template sets this — verify.
- **`hasFullAccess` always false:** Full Access wasn't granted (Step 4) or the build wasn't re-installed after enabling.
- **Memory unexpectedly high:** the spike should be near-noop; if the on-screen `mem` reading is already >40 MB at idle, something else (a framework) is heavy — note it.
- **Jetsam kill (keyboard vanishes mid-typing):** capture the Jetsam event from Console (`ReportCrash` / `kernel` subsystem) — that's the real cap on this device and informs the production memory budget.

---

## After the spike

- **Do not** build the product on top of this code. It's a probe.
- **Do** record the actual peak `phys_footprint` number (read off the status line) in `notes/spike-1-results.md` — it becomes the concrete memory budget for Phase 1.
- **Do** file anything surprising as a new risk in `04-risk-register.md`.

When this spike passes, the next pre-flight spike (Screen Time shield apply/lift) becomes possible **once the Family Controls entitlement is granted** (`01`). Submit that entitlement now so it's ready.

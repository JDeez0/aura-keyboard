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
        os_log("SPIKE: viewDidLoad, hasFullAccess=%{public}@", log: log,
               type: .info, String(hasFullAccess))
        view.addSubview(reflectCard)
        NSLayoutConstraint.activate([
            reflectCard.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            reflectCard.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            reflectCard.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            reflectCard.heightAnchor.constraint(equalToConstant: 36),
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
        // Log only length + a derived signal (a hash of last 3 chars) — never the raw text,
        // to honor the privacy posture even in the spike.
        let sample = before.suffix(3)
        let derivedHash = abs(sample.hashValue % 1000)
        os_log("SPIKE: read #%d  beforeLen=%d  afterLen=%d  derivedSig=%d",
               log: log, type: .info, readCount, before.count, after.count, derivedHash)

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
            os_log("SPIKE: phys_footprint = %.1f MB", log: log, type: .info, mb)
        }
    }
}
```

> Note on the privacy posture: even in this throwaway spike we log **only lengths + a derived signal**, never raw text. Start the discipline now.

## Step 5 — Build & run on the iPhone 15

1. Plug in your iPhone 15. Select the **AuraSpike1** scheme + the device.
2. **Run** (Cmd+R). The host app launches (blank is fine).
3. Open **Settings → General → Keyboard → Keyboards → Add New Keyboard** → enable **AuraKeyboard**.
4. **Enable Full Access:** tap AuraKeyboard in the list → **Allow Full Access**. (Read Apple's warning — that's the friction we're studying.)
5. Open **Notes** (or any text field). Long-press the globe 🌐 → select AuraKeyboard.
6. **Type ~50 characters.**

## Step 6 — Watch the console (Xcode → Window → Devices and Simulators → your iPhone → Open Console)

Filter by `SPIKE`. You should see:
```
SPIKE: viewDidLoad, hasFullAccess=true
SPIKE: phys_footprint = ~X MB        ← confirm this stays under 50
SPIKE: read #1  beforeLen=... afterLen=... derivedSig=...
SPIKE: read #2  ...
```
And the reflect card should appear once you pass ~40 chars.

---

## What "pass" looks like (acceptance criteria)

- [ ] **Two-mode works:** with Full Access OFF, the keyboard still types and shows the gentle hint (no hard block). With Full Access ON, it reads text + shows the reflect card.
- [ ] **Text read works:** `read #N` logs appear and `beforeLen` grows as you type.
- [ ] **Memory under budget:** `phys_footprint` stays **<50 MB** during sustained typing. If it climbs toward 60 MB or the keyboard "disappears" (Jetsam kill), **that's a critical finding** — report it; the production design must be leaner.
- [ ] **Globe button present:** you can switch back to the system keyboard (App Store hard requirement).
- [ ] **No crash** on switching keyboards repeatedly (catches the strong-reference leak — hurdle H4).

---

## If something fails

- **Keyboard doesn't appear in Settings:** the target's `Info.plist` `NSExtensionPointIdentifier` must be `com.apple.keyboard-service`; Xcode's Keyboard Extension template sets this — verify.
- **`hasFullAccess` always false:** Full Access wasn't granted (Step 4) or the build wasn't re-installed after enabling.
- **Memory unexpectedly high:** the spike should be near-noop; if phys_footprint is already >40 MB at idle, something else (a framework) is heavy — note it.
- **Jetsam kill (keyboard vanishes mid-typing):** capture the Jetsam event from Console (`ReportCrash` / `kernel` subsystem) — that's the real cap on this device and informs the production memory budget.

---

## After the spike

- **Do not** build the product on top of this code. It's a probe.
- **Do** record the actual `phys_footprint` number in `notes/spike-1-results.md` — it becomes the concrete memory budget for Phase 1.
- **Do** file anything surprising as a new risk in `04-risk-register.md`.

When this spike passes, the next pre-flight spike (Screen Time shield apply/lift) becomes possible **once the Family Controls entitlement is granted** (`01`). Submit that entitlement now so it's ready.

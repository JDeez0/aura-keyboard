# Aura iOS Keyboard (extension target)

**Bundle ID:** `com.jasper.aura.keyboard` · **App Group:** `group.com.jasper.aura`
**Status:** Phase-1 skeleton. Plumbing complete. Classifier loads real model (`nb_v0.json`) with stub fallback.

This is the **real foundation**, not the throwaway spike (`pre-flight/spike-1-*`). It implements:
- Two-mode (Full Access / offline) — App Store requirement (hurdle H1)
- In-memory ring buffer, never persisted (privacy posture)
- Event-triggered sampling (battery, H5)
- Derived-signal emission to App Group (text-free `AuraSignal` struct)
- Reflect-card UI (the one real-time surface we own on iOS)

## How to wire into Xcode (when you create the project)

1. **Host app target:** `Aura` (`com.jasper.aura`), Swift/SwiftUI (host app is Flutter later; for the keyboard-only Phase-1 start, a native shell is fine).
2. **Add Keyboard Extension target:** File → New → Target → **Keyboard Extension**, name `AuraKeyboard`, bundle ID `com.jasper.aura.keyboard`.
3. **Replace** the template's `KeyboardViewController.swift` with `AuraKeyboardController.swift` (this folder). Set the class in the target's Info.plist `NSExtensionPrincipalClass` if not using `@main`.
4. **App Group:** Signing & Capabilities → App Groups → add `group.com.jasper.aura` to BOTH the host app and the keyboard target.
5. **Info.plist (keyboard target):**
   ```xml
   <key>NSExtension</key>
   <dict>
     <key>NSExtensionAttributes</key>
   <dict>
     <key>IsASCIICapable</key><false/>
     <key>RequestsOpenAccess</key><true/>     <!-- enables text read + shared container -->
   </dict>
     <key>NSExtensionPointIdentifier</key>
     <string>com.apple.keyboard-service</string>
     <key>NSExtensionPrincipalClass</key>
     <string>$(PRODUCT_MODULE_NAME).AuraKeyboardController</string>
   </dict>
   ```
6. **Run on iPhone 15**, enable AuraKeyboard in Settings, **enable Full Access**, type in Notes.

## What's stubbed (Phase-1 work)

| Hook | Now | Phase-1 task |
|---|---|---|
| `classifier.score(text:)` | Real NB model + stub fallback | C2/C4 — Upgrade to FastText/char-CNN, ONNX/LiteRT |
| Reflect card copy | static | K3 — breath timer, dismiss/snooze |
| `textDidChange` delta tracking | appends last char only | K2 — track last-seen length for clean delta |
| App bundle ID | nil | K2 — note iOS restricts this; document |
| Memory profiling | none | K5 — confirm <50 MB sustained |
| Bias audit | harness exists (C3) | C3 — ship-blocker: dialect-balanced data + subgroup eval |

## File map
- `AuraKeyboardController.swift` — the controller, ring buffer, signal emitter, reflect card
- `AuraClassifier.swift` — Real NB classifier (`AuraClassifier`) + stub fallback (`StubClassifier`)
- `nb_v0.json` — Trained Naive Bayes model (copy from `../../classifier/models/nb_v0.json`)
- (coming) `Info.plist` — when we commit a full Xcode project

### Classifier integration

The keyboard loads `nb_v0.json` at startup:
1. On `viewDidLoad()`, attempts to load `AuraClassifier` from bundle
2. If model file is missing or invalid, falls back to `StubClassifier` (rule-based patterns)
3. Classifier runs every 3 seconds on buffered text (event-triggered sampling)
4. Score is combined with length context and thresholded to trigger reflect card
5. Signal is emitted to shared UserDefaults for host app to read

To update the model:
1. Train a new model in `../../classifier/` (see `classifier/README.md`)
2. Copy the resulting `models/nb_v0.json` to this directory
3. In Xcode, ensure `nb_v0.json` is added to keyboard extension target's Bundle Resources
4. Rebuild and test on device
5. Verify memory footprint stays <50 MB (Instruments → Memory Graph)

## Privacy enforcement (read before editing)
- `AuraSignal` has NO text field — adding one is a review-rejection.
- `TextRingBuffer` is in-memory only; `clear()` on dismiss.
- The classifier receives a snapshot; the snapshot is local and discarded after scoring.
- `AuraClassifier.swift` logs only scores, never raw text.
- See `pre-flight/03-privacy-posture.md` — the enforcement checklist must pass before launch.

### Enforcement checklist
- [x] Ring buffer is memory-only, never persisted
- [x] Ring buffer overwrites oldest on overflow
- [x] Ring buffer cleared on keyboard dismiss
- [x] AuraSignal struct contains no text fields
- [x] SignalEmitter only writes derived signals to UserDefaults
- [x] Classifier receives text but emits only scores
- [ ] Verify no `print()` or `NSLog()` with raw text in production builds
- [ ] Verify keyboard process cannot access Keychain (by default, it can't)
- [ ] Verify network requests are made only from host app, not keyboard extension
- [ ] Add `os_signpost` for performance metrics (instead of text logging)

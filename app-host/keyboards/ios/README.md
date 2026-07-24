# Aura iOS Keyboard (extension target)

**Bundle ID:** `com.jasper.aura.keyboard` · **App Group:** `group.com.jasper.aura`
**Status:** Phase-1 skeleton. Plumbing complete; classifier is a stub (`StubClassifier` returns 0).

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
| `classifier.score(text:)` | returns 0 (stub) | C2/C4 — FastText/char-CNN, ONNX/LiteRT |
| Reflect card copy | static | K3 — breath timer, dismiss/snooze |
| `textDidChange` delta tracking | appends last char only | K2 — track last-seen length for clean delta |
| App bundle ID | nil | K2 — note iOS restricts this; document |
| Memory profiling | none | K5 — confirm <50 MB sustained |
| Bias audit | n/a (no classifier) | C3 — ship-blocker before launch |

## File map
- `AuraKeyboardController.swift` — the controller, ring buffer, signal emitter, reflect card
- (coming) `EscalationClassifier.swift` — the FastText/char-CNN impl (C2–C4)
- (coming) `Info.plist` — when we commit a full Xcode project

## Privacy enforcement (read before editing)
- `AuraSignal` has NO text field — adding one is a review-rejection.
- `TextRingBuffer` is in-memory only; `clear()` on dismiss.
- The classifier receives a snapshot; the snapshot is local and discarded after scoring.
- See `pre-flight/03-privacy-posture.md` — the enforcement checklist must pass before launch.

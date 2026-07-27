# Aura iOS Keyboard (extension target)

**Bundle ID:** `com.jasperdeen.aura.keyboard` · **App Group:** `group.com.jasper.aura`

A real, self-contained UIKit keyboard. No third-party dependencies. It types with
`Allow Full Access` **off**, and layers content analysis on when it is **on**.

> **Nothing in this directory has been compiled.** The dev environment is Linux with no
> Swift toolchain, no Xcode and no simulator. Every file here was written and reviewed by
> hand. Treat "it compiles" as unverified until someone builds it on a Mac. The
> [Needs a Mac](#what-needs-a-mac) section lists what specifically has to be checked.

---

## The two modes (App Store requirement H1, `planning/00-v1-scope.md` §A.0)

| | Full Access OFF | Full Access ON |
|---|---|---|
| Keys, shift, caps lock, numbers, symbols | ✅ | ✅ |
| Globe / next-keyboard key (tap + long-press) | ✅ | ✅ |
| Autocorrect + suggestion bar (bundled lexicon) | ✅ | ✅ |
| OS supplementary lexicon (contacts, text replacements) | ✅ | ✅ |
| Light / dark, `.dark`/`.light` keyboard appearance | ✅ | ✅ |
| VoiceOver, Dynamic Type | ✅ | ✅ |
| Ring buffer holds typed text | **never filled** | in RAM, bounded |
| Content scoring, reflect card | ❌ | ✅ |
| Signals to the host app | ❌ | ✅ |
| Haptics, key click sounds | ❌ (OS-blocked) | ✅ |

With Full Access off the keyboard holds **no typed text at any moment** — `syncFromDocument`
skips the buffer entirely. Typing never depends on Full Access, and the reflect card never
covers a key.

---

## File map

### Pure Swift (no UIKit — unit-testable off-device)

| File | What it is | Resident |
|---|---|---|
| `KeyboardMode.swift` | letters / shifted / caps-lock / numbers / symbols state machine, autocapitalization rules | < 1 KB |
| `KeyboardLayout.swift` | QWERTY layout model (`KeySpec`/`KeyboardRow`), `KeyboardMetrics`, `KeyboardLayoutSolver`. Geometry uses `LayoutRect` (plain `Double`), not `CGRect`, so the solver runs on Linux | ~3 KB per layout, transient |
| `TextRingBuffer.swift` | the only structure that holds typed text. Bounded, lock-protected, zeroised on clear | 8 KB |
| `SignalEmitter.swift` | `AuraSignal` + App-Group emitter. Text-free by construction, with a runtime key allowlist | ~10 KB |
| `FullAccessGate.swift` | `KeyboardCapabilities` — the whole two-mode matrix as one value type | < 1 KB |
| `Autocorrect.swift` | `Lexicon`, Damerau-Levenshtein, QWERTY adjacency, `LexiconSuggestionEngine`, `TextEditing` | ~450 KB (lexicon) |

### UIKit

| File | What it is | Resident |
|---|---|---|
| `AuraKeyboardController.swift` | `UIInputViewController`: lifecycle, mode detection, wiring | ~5 KB |
| `KeyboardView.swift` | the key grid, view reuse, manual layout pass. Also `AuraInputView` | ~80 KB with keys |
| `KeyView.swift` | one key: hit target, touch-down highlight, repeat-on-hold | ~2 KB each |
| `KeyboardTheme.swift` | light/dark palettes, `ProxyTraits` (defensive host-trait reads) | ~1 KB |
| `SuggestionBarView.swift` | 3-slot suggestion strip + Full-Access upsell | ~20 KB |
| `ReflectCard.swift` | the nudge: breath ring, user prompt, dismiss. Plus `ReflectPromptStore` | ~30 KB, lazy |
| `KeyFeedback.swift` | haptics + key clicks, both gated on Full Access | ~4 KB |

### Data / other

| File | What it is |
|---|---|
| `lexicon-en.txt` | **stub** word list (~300 words). See [Generating the real lexicon](#generating-the-real-lexicon) |
| `nb_v0.json` | trained Naive Bayes model (copy from `../../classifier/models/`). **⚠️ Currently STALE** — this copy is the v0 schema (no `schema_version`, no `feature_config`, no `scoring`) with hyphenated class labels, while the source is schema v2 with underscored labels. `AuraClassifier` validates `feature_config` at load and will reject it. See `docs/KNOWN-ISSUES.md` KNOWN-1b. **Copy it in the build with a SHA-256 check; never by hand** — a hand-copied artifact is the same class of defect as the hand-copied featurizer that caused KNOWN-1 |
| `AuraClassifier.swift` | NB classifier + `StubClassifier` fallback — owned by the classifier workstream |
| `KeyboardTests/` | XCTest for the pure-logic pieces |
| `Tests/` | classifier tests — owned by the classifier workstream |

---

## Memory budget

**There is no published Apple figure for the keyboard-extension memory limit.** Apple
documents that extension memory limits exist and are set per extension point, but does not
state the number. Community measurements cluster around:

| Source | Reported limit |
|---|---|
| [facebook/react-native#31910](https://github.com/facebook/react-native/issues/31910) — "iOS allows only 48 MB RAM for Keyboard" | **48 MB** |
| Apple Developer Forums / keyboard vendors, various | jetsam kills observed anywhere from ~40 MB to ~70 MB depending on device and iOS version |
| [Apple — increased-memory-limit entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.kernel.increased-memory-limit) (retrieved 2026-07-26) `[apple]` | **no figure** — but it names the supported way to ask: *"Call the `os_proc_available_memory` function to determine the amount of memory available."* |
| [KeyboardKit — memory management](https://docs.keyboardkit.com/documentation/keyboardkit/developer-memory-management/) (retrieved 2026-07-26) `[vendor]` | *"not allowed to allocate more than ~60-70 MB"* — **self-hedged in the same sentence**: *"Based on the device and iOS version"* |
| [SO 25354192](https://stackoverflow.com/questions/25354192/) (2014-10-30), [SO 44275990](https://stackoverflow.com/questions/44275990/) (2017-08-13) `[anecdote]` | 30 MB; *"about 40M — depends on the actual device. There is no definite documentation"*. iOS 8–11 era |
| `planning/05-stack.md` and `planning/02-architecture.md` | previously claimed "~60–70 MB" as a hard constraint. **Corrected 2026-07-26** — they now state the spread and plan against 48 MB |

**Planning ceiling: 48 MB.** Design target: **stay under 30 MB resident**, which is safe against every
reported figure.

**Do the one thing the repo was not doing: ask.** Call `os_proc_available_memory()` in
`viewDidLoad` and log the value as a constant-only line. It is the only authoritative answer, it is
per-device and per-iOS-version, and it costs one call. Every other number on this page is somebody's
recollection. Ticket K5 should *produce* the number, not check against one.

| Component | Budget | Notes |
|---|---|---|
| UIKit + extension baseline | ~12–18 MB | not ours to control; measure it first |
| Lexicon (10 000 words) | 0.45 MB | sorted `[String]` + `[Int32]`, not a trie |
| `nb_v0.json` parsed | see classifier workstream | the single biggest variable |
| Key views (36 × ~2 KB) | 0.08 MB | `CALayer` caps, not `UIView` caps |
| Ring buffer | 0.008 MB | 512 × 16-byte `Character` |
| Signal buffer | 0.01 MB | 64 signals, flushed in batches of 8 |
| Reflect card | 0.03 MB | allocated on first nudge only |
| **Aura's own total** | **< 1 MB + model** | |

Deliberate choices made for the budget:

* **No SwiftUI, no KeyboardKit.** `planning/05-stack.md` specifies both. They are not used
  here — see [Divergence from 05-stack.md](#divergence-from-05-stackmd).
* **`UITextChecker` is not the autocorrect backend.** It lazily maps the system
  dictionaries and has been measured adding 10–20 MB to an extension. The 450 KB word list
  covers the same ground.
* **Key caps are `CALayer`, not `UIView`.** 36 fewer views with gesture and accessibility
  machinery.
* **Manual layout, not Auto Layout.** ~150 constraints re-solved on every rotation is real
  memory and real CPU inside a jetsam-limited process.
* **Feedback generators are released on dismissal**, never held across appearances.

None of these numbers are measured. `K5` (Instruments → Allocations on a physical device)
is still open.

---

## Verified Apple behaviour this code depends on

| Claim | Source |
|---|---|
| Open access grants: network, shared container, `UIPasteboard`, audio/keyboard clicks, Location, Address Book, Camera Roll, iCloud. It does **not** gate the document proxy or the common-words lexicon. | [App Extension Programming Guide — Custom Keyboard](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/CustomKeyboard.html) |
| Every custom keyboard **must** provide a way to switch keyboards; check `needsInputModeSwitchKey`, call `advanceToNextInputMode`. | same |
| Custom keyboards cannot type into secure fields or phone-pad fields (the system swaps in its own keyboard), cannot select text, have no microphone, and cannot draw key artwork above their primary view. | same |
| `needsInputModeSwitchKey` returns an inaccurate result and logs a warning if read "before a connection was established to the host application". | [Apple Forums 766242](https://developer.apple.com/forums/thread/766242) |
| `handleInputModeList(from:with:)` on `.allTouchEvents` gives tap-to-advance **and** long-press-to-choose. | [Kodeco — Custom Keyboard Extensions](https://www.kodeco.com/49-custom-keyboard-extensions-getting-started/page/3) |
| `UIFeedbackGenerator` haptics do nothing in a keyboard extension without Full Access. | [Apple Forums 63493](https://developer.apple.com/forums/thread/63493) |
| `UIDevice.playInputClick()` **blocks for seconds** without Full Access. Call it only when `hasFullAccess`. | [Developing Keyboards for iOS](https://lontar.eu/en/notes/developing-keyboards-for-ios/index.html) |
| Reading `keyboardAppearance` off `UITextDocumentProxy` crashes in `-[_UITextDocumentInterface _controllerState]` on iOS 26. Unresolved. | [Apple Forums 804509](https://developer.apple.com/forums/thread/804509), [808049](https://developer.apple.com/forums/thread/808049) |
| Without Full Access the extension has no write access to the shared App Group. `UserDefaults(suiteName:)` still returns non-nil; the writes just go nowhere. | [Securing — third-party keyboards](https://www.securing.pl/en/third-party-iphone-keyboards-vs-your-ios-application-security/), and the capability table above |
| `documentContextBeforeInput` returns only text near the cursor and stops at paragraph boundaries; ~300 characters in practice. | [KeyboardKit — full proxy context](https://keyboardkit.com/blog/2022/10/05/uitextdocumentproxy-full-context) |

**`needsInputModeSwitchKey` is not deprecated** as of the July 2026 documentation. Searches
for a deprecation in iOS 26 turned up nothing; the property is current.

---

## Privacy enforcement

`pre-flight/03-privacy-posture.md` §1 is the invariant: **no raw-text persistence anywhere.**
How it is enforced structurally rather than by policy:

- `TextRingBuffer` is the only structure holding typed text. It is in RAM, bounded at 512
  characters, and `clear()` overwrites every element with U+0000 **synchronously** before
  releasing the array.
  - *Guaranteed:* ASCII and short-grapheme text — the overwhelming majority of typed
    input — is stored inline in the array and is genuinely overwritten.
  - *Not guaranteed:* grapheme clusters longer than 15 UTF-8 bytes are heap-allocated
    out-of-line; overwriting the element frees that allocation without scrubbing it. Swift
    offers no way to scrub it. Same for any `String` handed out by `snapshot()`. Both are
    documented in the source.
- The buffer is cleared in `viewWillDisappear`, `viewDidDisappear`, `deinit`, and whenever
  the host document empties (message sent).
- With Full Access **off** the buffer is never written to at all.
- `AuraSignal` has no text field. `SignalEmitter.allowedSignalKeys` is a runtime allowlist
  and `KeyboardTests/SignalPrivacyTests.swift` asserts the encoder produces nothing outside
  it — including a check that no allowlisted key *name* looks like it could carry text.
- `SignalEmitter` writes only `AuraSignal` values, only with Full Access, capped at 64.
- Logging uses `Logger`, whose non-literal string interpolations are `private` (redacted)
  by default. Nothing logs text; the default is a backstop, not the mechanism.
- `KeyboardCapabilities.canUseNetwork` is hardcoded `false` in both modes.
- `UILexicon` brings contact names into memory. They are held by
  `LexiconSuggestionEngine.supplementary`, never written anywhere, and dropped by
  `clearSessionState()` on dismissal.

### Checklist

- [x] Ring buffer is memory-only, bounded, and zeroised on clear
- [x] Clear is synchronous (the previous `queue.async` clear could be skipped on suspension)
- [x] `AuraSignal` has no text fields, asserted by test
- [x] Signals gated on Full Access — the shared container is closed without it
- [x] No network code path exists in the extension
- [x] No text in any log statement
- [ ] Instruments memory profile on a physical device (K5)
- [ ] Network-egress audit on a test build
- [ ] Confirm nothing reaches the keychain from this process

---

## Adding the targets in Xcode

1. **Host app target** `Aura` (`com.jasperdeen.aura`).
2. **File → New → Target → Keyboard Extension**, name `AuraKeyboard`, bundle ID
   `com.jasperdeen.aura.keyboard`.
3. **Delete** the template's `KeyboardViewController.swift`. Add every `.swift` file in this
   directory to the `AuraKeyboard` target.
4. Add `lexicon-en.txt` and `nb_v0.json` to **Copy Bundle Resources** for `AuraKeyboard`
   (not the host app).
5. **Signing & Capabilities → App Groups → `group.com.jasper.aura`** on *both* targets.
6. **Info.plist** (keyboard target):
   ```xml
   <key>NSExtension</key>
   <dict>
     <key>NSExtensionAttributes</key>
     <dict>
       <key>IsASCIICapable</key><false/>
       <key>PrefersRightToLeft</key><false/>
       <key>PrimaryLanguage</key><string>en-US</string>
       <key>RequestsOpenAccess</key><true/>
     </dict>
     <key>NSExtensionPointIdentifier</key>
     <string>com.apple.keyboard-service</string>
     <key>NSExtensionPrincipalClass</key>
     <string>$(PRODUCT_MODULE_NAME).AuraKeyboardController</string>
   </dict>
   ```
7. **Test target:** File → New → Target → Unit Testing Bundle, name `KeyboardTests`, host
   application `Aura`. Add `KeyboardTests/*.swift` to it, and add the pure-Swift sources
   (`KeyboardMode`, `KeyboardLayout`, `TextRingBuffer`, `SignalEmitter`, `FullAccessGate`,
   `Autocorrect`) to the test target's compile sources as well.
   The test files say `@testable import AuraKeyboard` — change the module name if the target
   is named differently, or extract the pure files into an `AuraKeyboardCore` framework
   shared by both targets (cleaner, and the prerequisite for Linux CI below).
8. Run on a **physical iPhone** — the simulator lies about extension memory. Enable
   AuraKeyboard in Settings, test with Full Access **off first**, then on.

### Getting these tests onto CI

`KeyboardTests/` deliberately imports no UIKit, so it can run under
swift-corelibs-XCTest on Linux. What is missing is a `Package.swift`. The shape:

```swift
// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "AuraKeyboardCore",
    targets: [
        .target(name: "AuraKeyboardCore", path: ".", sources: [
            "KeyboardMode.swift", "KeyboardLayout.swift", "TextRingBuffer.swift",
            "SignalEmitter.swift", "FullAccessGate.swift", "Autocorrect.swift",
        ]),
        .testTarget(name: "KeyboardTests", dependencies: ["AuraKeyboardCore"],
                    path: "KeyboardTests"),
    ]
)
```

It is not committed because (a) it would need the test files' `@testable import` renamed to
`AuraKeyboardCore`, and (b) the SwiftPM layout and the Xcode target layout would then both
need maintaining. Decide before wiring CI. Tracked as an issue.

---

## Generating the real lexicon

`lexicon-en.txt` currently holds ~300 words — enough to exercise the suggestion bar, not
enough to ship. Requirements for the real list:

1. **Source:** a permissively licensed frequency list. Candidates: [SUBTLEXus]
   (film-subtitle frequencies, closest to conversational text — CC BY-NC-SA, check the
   commercial clause), Google Books Ngrams (CC BY), or wordfreq's `en` list (MIT-ish, but
   check attribution).
2. **Size:** top 10 000 by frequency. That is ~450 KB resident and covers >95 % of tokens in
   conversational English. 20 000 roughly doubles the memory for a few points of coverage.
3. **Filtering** — this matters more than the source:
   - lowercase, letters/apostrophes/hyphens only
   - strip proper nouns (they belong to `UILexicon`, which pulls the user's actual contacts)
   - **strip slurs and profanity from the *autocorrect* list.** Autocorrecting a user *into*
     a slur is a shipping-blocker-grade failure. Aura is a de-escalation product; suggesting
     an escalating word is directly counter-purpose.
   - keep common contractions without apostrophes (`dont`, `im`, `youre`) so they correct to
     the right thing
4. **Bias:** a frequency list trained on formal corpora will flag AAVE and other dialect
   spellings as typos and "correct" them. That is the same `H2` bias failure the classifier
   has, in a more visible place. The list must include common non-SAE spellings, and the
   correction thresholds in `LexiconSuggestionEngine` must be evaluated against dialect text
   before launch. **This is not done.**
5. **Format:** `word` per line, most frequent first, or `word<TAB>rank`. `#` comments
   allowed. See the header of the current file.
6. **Where the script lives:** it does not exist yet. It should go in `classifier/tools/` and
   run with stdlib Python 3.13 only (no `pip` in this environment).

---

## Divergence from `05-stack.md`

`planning/05-stack.md` specifies **SwiftUI + KeyboardKit** for the keyboard surface. This
implementation is **UIKit with no dependencies**. Reasons:

* **Memory.** SwiftUI in a keyboard extension has a documented retain-cycle failure mode
  (self captured inside a `[weak self]` closure, requiring "weak self within weak self"),
  and KeyboardKit users report memory climbing 6–7 MB per keyboard switch until jetsam.
  In a ~48 MB budget that is not a detail.
* **Auditability.** `pre-flight/03` §5 wants the keyboard inference path open-sourceable and
  externally auditable. A dependency-free UIKit keyboard is auditable in an afternoon.
* **Nothing was lost.** Everything KeyboardKit was listed for — `UIInputViewController`
  handling, Full Access detection, next-keyboard switching — is 20 lines each and is here.

This is a real contradiction with a "locked" planning doc and needs a decision, not a
silent divergence. Filed as an issue.

---

## Known gaps

| Gap | Impact | Fix |
|---|---|---|
| Key-click sounds are wired but produce nothing | cosmetic, Full-Access-only anyway | `UIInputViewAudioFeedback` must be adopted by the *input view*. `AuraInputView` exists; assigning it to `UIInputViewController.inputView` needs device verification before it is enabled |
| No key pop-up preview above the top row | minor | Apple's own guide says key artwork cannot be drawn above the primary view. Modern keyboards do it anyway; needs investigation |
| No emoji key / emoji keyboard | the globe key reaches the system emoji keyboard | out of §A scope |
| No long-press accent menu (`é`, `ü`) | real usability gap for non-English users | v1 is `en-US`; needs a design |
| No drag-across-keys or swipe typing | matches most third-party keyboards | out of scope |
| Landscape/iPad metrics are eyeballed | keys may be the wrong height | measure against the system keyboard on device |
| Lexicon is a 300-word stub | suggestions are thin | see above |

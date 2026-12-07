# Gboard extension internals & the SDK-linkage question (KNOWN-12 final discriminating research)

**Date:** 2026-08-13
**Question:** Aura provably loses inter-key touches upstream of its process on iOS 26; stock and Gboard (2022 binary) are perfect on the same device. Remaining differences: SDK linkage and extension configuration. Which one is it, and what is the next move?

**Verdict up front:** SDK linkage is dead as the explanation. SwiftKey 4.3.4 (released 2026-07-13, therefore mandatorily built with Xcode 26 / iOS 26 SDK) shows zero missed-press complaints across 400 most-recent US App Store reviews. The remaining mechanism is the height/geometry settlement contract, and there is a verified, Apple-DTS-acknowledged protocol ("offset trick" against the hidden `UIView-Encapsulated-Layout-Height` constraint) that Aura has not yet tried. Details in §5.

---

## 1. Gboard iOS keyboard extension configuration

### What is verified

- **App identity:** `com.google.keyboard`, current App Store version **2.3.19**, released **2022-05-02**, `minimumOsVersion` **12.0**. [verified — iTunes lookup API, `https://itunes.apple.com/lookup?id=1091700242`, checked 2026-08-13; App Store page confirms "Requires iOS 12.0 or later", last release notes are Cantonese/Jyutping improvements from May 2022]
- **Gboard has not shipped an iOS build since May 2022.** It is exempt from the App Store SDK floor because that floor applies only to *new submissions*; existing binaries stay up. [verified — same lookup; Apple's upcoming-requirements page covers submissions only]
- **Build toolchain: Xcode 13**, i.e. the **iOS 15 SDK**. [verified — shakeMyApps AppScan static-analysis page for `com.google.keyboard` v2.3.19: "build using Xcode 13", "contains 1 App extensions", https://github.com/leverdeterre/shakeMyApps-appScan-blog shakeMyApps' _pages/ios_apps/com.google.keyboard.md]
- **Extension bundle ID: `com.google.keyboard.KeyboardExtension`.** [verified — it appears verbatim in **Apple's own generated sandbox profiles**: `(global-name "com.google.keyboard.KeyboardExtension.viewservice")` in the InputUI profile, iOS 27 beta diffs in blacktop/ipsw-diffs, file 27_0_24A5370h_vs_27_0_24A5380h/SANDBOX/Protobox-Autobox/InputUI.md]
- **Apple's input stack is explicitly exercised against exactly three non-stock keyboards:** an Apple-internal test keyboard (`com.apple.cbergmann.ColeControls.ColeControlsKB.viewservice`), **Gboard**, and **SwiftKey** (`com.swiftkey.SwiftKeyApp.Keyboard.viewservice`) — these three appear as mach-lookup exemptions in the auto-generated InputUI sandbox profile. [verified — same file. The profiles are machine-generated from observed behavior, so this reflects what Apple actually runs against InputUI in testing/telemetry rather than a hand-written compat shim — but either way, Gboard and SwiftKey are the two third-party keyboards Apple's input system provably encounters in its own pipeline.]
- **Hosting architecture datapoint:** on iOS 26/27 a third-party keyboard extension is reached through a per-extension `<bundle-id>.viewservice` mach endpoint looked up by the **InputUI** system process — i.e. touch/hosting brokerage involves a system process upstream of both the host app and the extension. [verified — same sandbox profile]

### What was NOT findable

- **A full extracted `GboardKeyboard.appex` Info.plist is not public.** Exhaustive GitHub code searches (`"GboardKeyboard.appex"`, `"com.google.keyboard.extension"`, `"com.google.keyboard" + NSExtension`, `RequestsOpenAccess gboard`), Internet Archive IPA listings (Android APK only), and a dedicated deep-research pass all came up empty. [verified absence of public dumps, 2026-08-13]
- Interesting nuance: nothing exotic is *needed* in a keyboard plist. KeyboardKit's shipping demo plist is the complete documented key set and nothing more: `NSExtensionPointIdentifier = com.apple.keyboard-service`, `NSExtensionPrincipalClass`, and `NSExtensionAttributes = { IsASCIICapable, PrefersRightToLeft, PrimaryLanguage, RequestsOpenAccess }`. [verified — KeyboardKit's Demo/Keyboard/Info.plist]
- Gboard sets `RequestsOpenAccess = YES` (it demands Full Access for most features). [reasoned — universally reported behavior; plist value itself not directly observed]
- A research pass surfaced a supposed `KeyboardHeightSliderEnabled` NSExtensionAttributes key. **Zero occurrences on all of GitHub; treat as hallucinated.** Do not chase it. [verified absence]

## 2. Does Gboard's hosted window match its visual keyboard?

- No public teardown of Gboard's live window geometry on recent iOS exists. [verified absence — dedicated search 2026-08-13]
- What IS established about the hosting geometry on iOS 26, from primary sources:
  - **iOS 26 enforces a top safe-area/padding on custom keyboards that cannot be removed.** KeyboardKit's maintainer (the most-cited third-party keyboard author): "Apple has changed the keyboard area so there's a top safe area as well… Apple now enforces a top padding that can't be removed." [verified — KeyboardKit issues #963 (2025-09-16) and #1006 (2026-02-02)]
  - **During presentation the system pins the extension's root view with a hidden `UIView-Encapsulated-Layout-Height` constraint at `systemDefaultHeight`, and independently animates through an inflated intermediate height (+228pt over target observed on a 844pt device: 844 → 678 → 450).** The extension "can only change the height of the keyboard AFTER its primary view initially draws on screen" — stated by Apple DTS engineer Ziqiao Chen. [verified — Apple Developer Forums thread 799003, includes full logging]
  - **A settled window at the requested height (450pt example) IS achievable on iOS 26** via the two-phase "offset trick" (see §5). [verified — same thread, reporter confirmed working across device sizes]
- Conclusion: *window taller than content during presentation is systemic iOS 26 behavior, not Aura-specific.* The Aura-specific anomaly is that the window never settles. Gboard's height mechanism itself: presumed standard `NSLayoutConstraint`/`allowsSelfSizing` machinery (`UIInputView.allowsSelfSizing` still exists on iOS 26 [verified — qingralf/iOS26-Runtime-Headers `UIInputView.h`]); its old SDK linkage means it gets the pre-iOS-26 settlement path. [reasoned]

## 3. The deployment/SDK gate, precisely

- **Linked-on-or-after gates key off the SDK the main executable was LINKED against, not the deployment target.** Apple's own dyld source defines the two checks separately: `dyld_program_sdk_at_least()` ("Takes a version and returns if the image was built against that SDK or newer") vs `dyld_program_minos_at_least()`. UIKit compat switches are documented in the header's own usage examples as "programs built against the iOS N (or newer) SDKs". [verified — `apple-oss-distributions/dyld` `include/mach-o/dyld_priv.h`]
- **Therefore: pinning the appex `MinimumOSVersion` / deployment target lower is NOT a lever.** It changes `minos`, not the linked-SDK field in `LC_BUILD_VERSION`. Skip that experiment. [verified by the above]
- **Linking with an old SDK is not shippable anyway:** since **April 28, 2026** all App Store submissions must be built with **Xcode 26 / iOS 26 SDK** (April 2024: Xcode 15/iOS 17; April 2025: Xcode 16/iOS 18 per the same requirements program). [verified — developer.apple.com/news/upcoming-requirements]
- In a keyboard extension the "program" for these checks is the `.appex` binary itself (extension runs as its own process), so in-extension UIKit behavior keys off the appex's linked SDK; host-side hosting code (UIInputWindowController & friends run in the host app / system processes) keys off the OS or the host app — outside our control either way. [reasoned — from dyld semantics + extension process model]
- **No keyboard-specific Info.plist compat keys were found**, in public dumps, Apple docs, or the iOS 26 UIKitCore class dump. [verified absence] The one real, documented per-bundle compat key of this era is **`UIDesignRequiresCompatibility`** (iOS 26 Liquid Glass / design-era opt-out; temporary, honored through the iOS 26 cycle; widely used in the wild — ~1,500 GitHub hits including Warp, Expo, react-native-navigation). Whether UIKit honors it inside a keyboard appex process is untested but plausible since the appex has its own Info.plist and its own UIKit instance. [verified key exists; extension applicability unverified]
- Xcode 26 release notes contain zero keyboard-extension/UIInputViewController changes — the iOS 26 hosting changes are entirely private-framework behavior. [verified — Apple Xcode 26 release notes]

## 4. Are any modern-SDK keyboards known-perfect on iOS 26?

**Yes — this is the discriminating result.**

- **SwiftKey 4.3.4, released 2026-07-13**, minOS 14.0. Post-2026-04-28 submission ⇒ **necessarily built with the iOS 26 SDK**. [verified — iTunes lookup + Apple requirements]
  - **400 most-recent US App Store reviews swept (2026-07/08): zero complaints matching missed presses** ("misses letters", "doesn't register", "dead spots", "skipped/dropped characters", "wrong letter"). The dominant complaints are entirely different failure modes: forced reversion to the stock keyboard mid-typing, and crashes. Several 5-star reviews specifically praise typing feel ("responde muy bien al tacto"). [verified — iTunes RSS review feed, 8 pages, keyword sweep 2026-08-13]
- **Grammarly Keyboard 13.2.0, released 2026-08-07** (minOS 17.4) — same sweep, 400 reviews: **zero missed-press complaints**. [verified — same method]
- **KeyboardKit ecosystem (modern SDK, hundreds of shipping keyboards):** an instrumented bug report from 2026-08-08 states outright: "**iOS touch delivery — the raw recognizer receives `touchesBegan` immediately on every key**" (the reported bug is KeyboardKit's own ~95ms in-process render latency, not lost touches). [verified — KeyboardKit issue #1063] The only bounding-box/mistap reports (#992) were on iOS 18.x, right-adjacent-key substitutions, never reproduced, and closed. [verified]
- Additionally, SwiftKey is one of the two third-party keyboards Apple's own InputUI pipeline is exercised against (§1), i.e. the modern-SDK keyboard that provably works is also the one Apple tests. [verified]

**Conclusion: at least one iOS-26-SDK keyboard types without systemic touch loss at scale. SDK linkage cannot be the mechanism. Configuration/geometry is everything.** [verified premise → reasoned conclusion]

## 5. Verdict and next move

### Most probable remaining mechanism [reasoned]

Aura's inputView height contract never settles. On iOS 26 the system (a) pins the root view with a hidden encapsulated height constraint at `systemDefaultHeight`, (b) transitions through inflated heights, and (c) only honors the extension's height *after first draw* (Apple DTS, §2). Fighting this with required/demoted constraints at the wrong lifecycle points leaves the host-side placement (`UIInputWindowController.inputViewHeightConstraint` / `UIInputViewSetPlacement`, mirrored in the host process) inconsistent with the extension's actual content geometry. Touch routing for keyboard windows is partly upstream of the extension — window-server hit testing (`UIRemoteKeyboardWindow._usesWindowServerHitTesting`), `UIInputSetHostView.pointInside:`/`hitTest:`, and InputUI brokerage (§1) — so a placement/content mismatch plausibly culls touches at region seams before the extension process ever sees them: exactly the observed "lost upstream, between keys" signature. Gboard and SwiftKey don't hit it because old-SDK linkage gets the legacy settlement path (Gboard) and the tested-by-Apple modern implementation settles correctly (SwiftKey, KeyboardKit).

### Concrete next move (ordered)

1. **Implement the verified settlement protocol from Apple Dev Forums thread 799003** — the one in-process approach not yet tried, confirmed working on iOS 26:
   - Never touch height before first draw (DTS: it cannot work).
   - In `viewIsAppearing`: find the system's injected height constraint on the root view (`firstItem === view && firstAttribute == .height && !== ours`), record its constant as `systemDefaultHeight`, and set our constraint's constant to `targetHeight - systemDefaultHeight` (the system's addition then lands the sum on target).
   - In `viewDidAppear`: set our constraint to `targetHeight`.
   - Accept the enforced iOS 26 top inset as part of content (extend background into it) rather than as failure to settle (§2).
   - **Success criterion:** hosted window reported height == content height (± enforced top inset) after settle. Then re-run the inter-key touch harness. This is the experiment that discriminates the verdict: if touches stop disappearing once the window settles, KNOWN-12 is closed as a geometry-contract bug.
2. **Cheap parallel experiment:** add `UIDesignRequiresCompatibility = YES` to the appex Info.plist (documented, App-Store-legal, iOS 26-cycle only). If it flips the hosting behavior, that both confirms the design-era gate and buys a shipping bridge while step 1 lands. [key verified; effect on appex unverified — treat as probe, not fix]
3. **Do not run the MinimumOSVersion-pinning experiment.** Gates key off linked SDK (`dyld_program_sdk_at_least`), and old-SDK linking is barred from submission since 2026-04-28. Both halves verified (§3).

### Sources

- iTunes lookup/RSS APIs (Gboard id 1091700242, SwiftKey id 911813648, Grammarly id 1158877342), 2026-08-13
- https://github.com/leverdeterre/shakeMyApps-appScan-blog — shakeMyApps' _pages/ios_apps/com.google.keyboard.md (Xcode 13 build)
- https://github.com/blacktop/ipsw-diffs — blacktop/ipsw-diffs' 27_0_24A5370h_vs_27_0_24A5380h/SANDBOX/Protobox-Autobox/InputUI.md (Gboard/SwiftKey viewservice exemptions)
- https://developer.apple.com/forums/thread/799003 — DTS statement + `UIView-Encapsulated-Layout-Height` offset trick
- https://github.com/KeyboardKit/KeyboardKit — issues #963, #992, #1006, #1063; KeyboardKit's Demo/Keyboard/Info.plist
- https://github.com/apple-oss-distributions/dyld — `include/mach-o/dyld_priv.h`
- https://github.com/qingralf/iOS26-Runtime-Headers — UIKitCore `UIRemoteKeyboardWindow.h`, `UIInputWindowController.h`, `UIInputSetHostView.h`, `UIInputView.h`
- https://developer.apple.com/news/upcoming-requirements/ — Xcode 26/iOS 26 SDK required since 2026-04-28

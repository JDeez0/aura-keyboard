# SDK-gated keyboard touch forwarding — `UIDesignRequiresCompatibility` and the iOS 26 hosting path

**Date:** 2026-08-13
**Predecessors:** `hosted-touch-consumption.md` (evidence ledger L1–L8; within-stock-frame
forwarding refinement), `zero-dead-area.md`, `touch-delivery-loss.md`, KNOWN-12
(`apple-feedback-known12.md`).
**Method:** knowledge-only — three pi-research passes (flag semantics / ecosystem
complaints / hosting architecture + SDK diff), direct fetch of Apple's documentation
JSON, GitHub code search. No device tests. Every claim tagged [verified] or [reasoned];
research-run synthesis that overreached its sources is discounted and noted.

---

## 0. The hypothesis this document tests

Established facts feeding it:

- Stock keyboard registers every press on the founder's iOS 26 device.
  [verified: `hosted-touch-consumption.md` L4]
- Gboard — binary last built 2022, linked against a pre-iOS-17 SDK — shows no dead
  spots on the same device. [verified: founder report]
- Aura — built with the iOS 26 SDK — provably loses gutter touches before they enter
  the extension process (`UIWindow.sendEvent` depth, 38/38/38 instrumented session).
  [verified: L1–L3]

**Hypothesis:** iOS 26's keyboard-hosting layer applies its new touch processing
(glass wrapper / stock-frame-based forwarding / touch classification) only to
keyboards linked against the iOS 26 SDK, while old-SDK binaries get the legacy
raw-forwarding path — a standard linked-on-or-after check. If true, the documented
compatibility opt-out `UIDesignRequiresCompatibility` may restore the legacy path for
new binaries. [reasoned — tested below against everything public]

Status after this pass: the gating *mechanism* is now verified to exist in iOS 26
(release-note 157208725 documents an internal layout-constraint removal applied only
"after building with the new SDK" — §4), and the keyboard's visual hosting is
verified to branch on the compat flag per host app (§1.5). What remains unproven is
whether the gate keys off the *extension's* linkage and whether it governs *touch
forwarding*, not just visuals — §5's experiment tests both.

---

## 1. `UIDesignRequiresCompatibility` — exact semantics, scope, expiry

### 1.1 Documented semantics [verified: Apple documentation JSON, fetched 2026-08-13]

From `developer.apple.com/documentation/BundleResources/Information-Property-List/UIDesignRequiresCompatibility`
(fetched via the docs JSON endpoint; the HTML page is JS-rendered):

> "A Boolean value that indicates whether the system runs the app using a
> compatibility mode for UI." … "Temporarily use this key while reviewing and
> refining your app's UI for the design in the latest SDKs." … If true, "the system
> runs the app using a compatibility mode for UI elements. The compatibility mode
> displays the app as it looks when built against previous versions of the SDKs." …
> "The system ignores this key when you build for iOS 27 or later, iPadOS 27 or
> later, Mac Catalyst 27 or later, macOS 27 or later, or tvOS 27 or later."

Availability: iOS 26.0+, iPadOS 26.0+, macOS 26.0+, tvOS 26.0+. [verified: same JSON]

The load-bearing phrase for our hypothesis: the mode's contract is literally
**"as it looks when built against previous versions of the SDKs"** — i.e., it flips
the same linked-on-or-after design checks that our hypothesis says gate the new
hosting path. Note the contract says *looks*; nothing in the documentation promises
anything about touch handling. [verified wording; the touch implication is unproven]

### 1.2 Scope — app-level documented; per-extension honoring is UNDOCUMENTED

- The documentation speaks only of "the app". No Apple material addresses placement
  in an app extension's Info.plist, and no developer report anywhere (forums, Stack
  Overflow, GitHub) documents trying it in a keyboard appex — positive or negative.
  [verified absence: pi-research flag pass, 2026-08-13; GitHub code search
  `UIDesignRequiresCompatibility` (~500 plist hits, none a keyboard extension appex)]
- Structural argument it *could* be honored per-extension [reasoned]: an appex is its
  own binary with its own Info.plist and its own linked-SDK stamp; UIKit
  linked-on-or-after checks are evaluated per-process against `Bundle.main`, which in
  the extension process IS the appex. That is exactly the mechanism that would give
  Gboard's 2022 binary the legacy path today. But the consumer we care about runs in
  the HOST-side processes (keyboard service / host app), whose `Bundle.main` is not
  our appex — so the flag only helps if the hosting machinery consults the *hosted
  extension's* bundle/linkage when configuring the surface, the way it demonstrably
  consults appex keys like `RequestsOpenAccess` and `PrimaryLanguage`. Unknown either
  way; this is precisely what the experiment in §5 tests.

### 1.3 Expiry [verified]

- The system ignores the key **when built with the iOS 27 SDK** — deactivation is
  keyed to build SDK, not the device's runtime OS. An iOS-26-SDK build keeps its
  compat mode even running on iOS 27. [verified: Apple doc wording above]
- Xcode 27 (WWDC June 2026) removes the flag; industry reporting (citing the standard
  annual mandate pattern) expects App Store submissions to require Xcode 27 around
  **April 2027**. [verified: byteiota 2026-06-03 and 2026-06-08 articles; the April
  2027 date is the reported/pattern-based projection, not yet an Apple announcement]
- Precedent for the mandate pattern: the iOS 26 SDK became mandatory for App Store
  submissions on April 28, 2026. [verified: dev.to/arshtechpro 2026-04-27]

**Runway if the flag works: roughly 8 months of shippable updates (now → ~April 2027).**

### 1.4 Reliability caveats [verified]

The flag is buggy even at its documented job:

- dotnet/maui #32814 (Nov 2025, open): flag set correctly app-level, Liquid Glass
  tabs render anyway — the flag simply not honored in that configuration.
- TomaszLizer/iOS-PDFKit-with-UI-compatibility-mode-crash: flag=YES + SwiftUI
  hosting + PDFKit deadlocks/crashes on iOS 26.1 (Observation feedback loop).
- Orange-OpenSource/ouds-ios #1557 (June 2026): flag=YES on iOS 27 beta 1 produces
  garbled tab bars.
- Stack Overflow 79847470: UIToolbar spacing regressions in legacy mode.

Implication: treat flag=YES as an experiment arm, verify visually, and expect
possible side effects — though Aura's appex is plain UIKit with fully custom views,
which minimizes the surface the compat mode can disturb. [reasoned]

### 1.5 Reports of the flag changing KEYBOARD behavior — the closest evidence found

No report exists of the flag in a keyboard **extension**. But two independent
community sources show the flag (in the HOST app's Info.plist) changes how the
**system keyboard is rendered for that app** on iOS 26:

- `kirillzyusko/react-native-keyboard-controller`
  (its ios/views/KeyboardExtenderContainerView.swift): reads
  `UIDesignRequiresCompatibility` from `Bundle.main` and branches its entire
  keyboard-companion geometry on it — `keyboardBorderRadius()` returns **30 pt when
  the flag is absent (modern glass keyboard) and 0 pt when the flag is set (legacy
  square keyboard)**. A maintained keyboard-focused library treating the flag as the
  authoritative predictor of which keyboard chrome iOS 26 will draw. [verified:
  source fetched 2026-08-13]
- CarGuo/gsy_flutter_book, "iOS 26 keyboard rebuild" (June 2026): iOS 26's keyboard
  became translucent + rounded for new-SDK apps, breaking Flutter's
  keyboard-avoidance rendering; the documented temporary fix is
  `UIDesignRequiresCompatibility = YES`, which reverts the keyboard to the opaque,
  square legacy rendering — significant enough that Flutter is rebuilding its
  keyboard-region logic around it. [verified: doc fetched 2026-08-13]

**What this establishes:** the iOS 26 keyboard-hosting/rendering layer demonstrably
consults design-compatibility state and swaps between a legacy keyboard presentation
and the new glass presentation per app. The gate exists and the flag flips it — at
least keyed to the host app, at least for visuals. [verified] Whether the same gate
(a) also keys off the hosted extension's binary/flag and (b) also controls the touch
path is exactly the open pair of questions. [reasoned]

Consistent with this: the glass wrapper around hosted third-party keyboards appears
only in glass-adopting native host apps (Apple forums 793686, 800838 — per
`hosted-touch-consumption.md` §3). Wrapper visuals are host-app-gated. [verified]

---

## 2. Ecosystem evidence — do new-SDK keyboards miss taps on iOS 26?

### 2.1 Verdict: no wave of missed-tap complaints attributable to new-SDK keyboards was found

- App Store review streams / Reddit / Apple communities (SwiftKey, Fleksy, Grammarly,
  Typewise, Kika, Facemoji, since June 2026): the research pass surfaced **no**
  cluster of "iOS 26 + missed/dropped/dead keys" complaints against third-party
  keyboards. [verified absence — with the standard caveat that review-stream mining
  via search is lossy; a manual per-app review read was not possible from here]
- KeyboardKit tracker: nothing about iOS 26 touch loss. The only iOS-26-era issues
  are support-window/lifecycle discussions (#1027 "Drop support for iOS 16") and the
  latency thread already known from prior passes. This is the *fourth* sweep of this
  tracker across the KNOWN-12 investigation to come back negative on touch delivery.
  [verified absence]
- No radar/FB number, no named OS-level regression for keyboard-extension touch loss
  exists in public. [verified absence]

What the ecosystem pass DID find, for honesty about the noise floor: iOS 26.0/26.1
had a widely-reported **stock**-keyboard wrong-character bug (press U get J, press M
get N; correct key highlights, wrong character output — MacObserver, 2025-10-21).
That is downstream of touch delivery (the tap arrived and highlighted) and is about
the stock decoder, not extensions — but it confirms iOS 26 shipped with real bugs in
system-side touch→key interpretation, and it is the complaint wave into which any
third-party gutter losses would disappear. [verified: article; the "disappear into
noise" point is reasoned] (The ecosystem run's broader synthesis — "systemic
architectural regressions disrupting all third-party keyboards" — overran its
sources and is discounted; only the concrete cited items above are carried forward.)

### 2.2 What the absence means — and why it only WEAKENS, not kills, the SDK theory

If the iOS 26 hosting path ate gutter touches for every new-SDK keyboard, six
maintained keyboards with millions of users would likely show *some* complaint
signal. None found → a universal, unconditional new-SDK regression is unlikely.
[reasoned]

But the specific symptom is nearly invisible in the wild: deliberate slow presses
centered in a ~6 pt gutter are outside normal typing and every vendor's test
protocol; ordinary gutter hits read as generic typos; and `hosted-touch-consumption.md`
§2 already documents why this class of loss hides. Moreover the big commercial
keyboards may simply not present gutters to the system at all if their visual grids
differ from stock alignment. The absence is weak evidence. [reasoned]

**Consequence: something Aura-specific (or Aura-configuration-specific) probably
conditions the loss.** Candidates, ranked:

1. **The KNOWN-12 window geometry — the standout.** Aura's hosted window is 486 pt
   tall with content bottom-anchored at 258 pt and a 228 pt empty strip above
   [verified: KNOWN-12 instrumentation; `AuraKeyboardController.swift` height-lever
   history]. Since iOS 17 the system keyboard process "will await any touch events
   that occur within the bounds of the keyboard" (WWDC23 10281) [verified:
   transcript, prior fetch]. The system's notion of "bounds of the keyboard" for a
   hosted keyboard is derived host-side — the keyboard service is the authoritative
   source of keyboard geometry, published to apps via `UIKeyboardLayoutGuide`
   [verified: Apple docs; WWDC23 10281]. If the interception/forwarding band is
   derived from the *declared* 486 pt frame while any stock-frame-model hit-testing
   inside it is laid out relative to that frame rather than to our visual content,
   the system's model and our keys can disagree about where keys are. No public
   source documents the derivation in enough detail to verify the misalignment
   mechanism [verified absence]; but of everything that differs between Aura and
   every working keyboard, a 228 pt disagreement between declared frame and visual
   content is the largest and most Aura-unique. Observed dead spots DO sit where
   stock gutters fall in a bottom-anchored stock layout (`hosted-touch-consumption.md`
   §4), so the operative model appears bottom-anchored — which keeps this candidate
   compatible with the evidence. [reasoned]
2. Stock-aligned key grid: Aura's grid matches stock frames almost exactly (L8), so
   Aura maximally exposes stock-gutter consumption; keyboards whose grids do not
   align would rarely lose an aimed tap even under the same mechanism. [reasoned]
3. Host-app/wrapper conditioning: glass wrapper only in glass-adopting hosts
   (§1.5) — if consumption lives in the wrapper, keyboards mostly used in non-glass
   hosts (or tested there) would not show it. [reasoned]

### 2.3 The Gboard datapoint, sharpened

Under host-app-only gating (§1.5), Gboard in the same host app should lose the same
gutter touches — it doesn't. So either (a) the hosting layer *also* branches on the
extension binary's SDK linkage (the hypothesis, still live), or (b) Gboard's
immunity is a protocol artifact — `zero-dead-area.md` E8's caveat stands: Gboard has
not been tested with deliberate slow taps at the exact dead coordinates, and Gboard
draws full-pitch hitboxes (no aimable gutters), so normal use would not reveal the
loss. Distinguishing (a) from (b) is a two-minute device test and belongs at the top
of the next device batch. [reasoned]

A free observational discriminator, same session: **does the iOS 26 glass
wrapper/rounded chrome render around Gboard the same as around Aura in the same host
app?** If Gboard gets legacy square chrome while Aura gets glass, the hosting layer
provably branches on extension linkage → the flag-in-appex experiment inherits a
plausible mechanism. If both get glass and Gboard still never drops, the SDK-linkage
theory is dead and candidate #1 (window geometry) becomes primary. [reasoned]

---

## 3. What open-source keyboards changed for iOS 26

KeyboardKit (the only major open-source iOS keyboard framework with a public iOS 26
migration trail), releases 10.5.0 → 10.7.3, May–July 2026 [verified: releases page]:

- 10.5.0 (May): extra edge insets for Liquid-Glass iPads (visual), iOS 26.4 emojis,
  autocomplete dedup.
- 10.6.0 (June): `hostApplicationBundleId` deprecated — returns nil on iOS 26.4+
  (sandbox tightening); on-launch redraw/flicker optimization.
- 10.6.1/10.7.x (July): soft-deprecation revert, namespace flattening, undo manager,
  pickers.

**Zero touch-handling changes. Zero hit-testing workarounds. Zero gutter/dead-tap
fixes.** [verified] The ecosystem's most-watched keyboard framework needed only
visual-inset and sandbox adaptations for iOS 26 — consistent with §2.1: there is no
universal new-SDK touch regression to work around, and nobody has shipped (or
needed) a touch-reliability fix of our class. [reasoned]

---

## 4. Durable path — is there a new API for keyboards in the iOS 26 SDK?

**No.** The Xcode 26 / 26.3 release notes list no `UIInputViewController`,
`UIInputView`, or `UIKeyboard*` additions, and no API for a keyboard extension to
declare its interactive regions or otherwise participate in the new hosting exists
anywhere in the iOS 26 SDK's public surface. [verified absence: official release
notes; pi-research SDK-diff pass, 2026-08-13]

Two adjacent, sourced notes from the same pass:

- iOS 26 release notes contain stock-keyboard hit-testing fixes (radars 152375527,
  154158767, 154163977 — missing/blank keys, unresponsive Return after rotation):
  Apple actively tunes system-side keyboard hit-testing in this release. [verified:
  release notes via research pass]
- **[verified: iOS 26 release notes JSON, fetched 2026-08-13]** Release-note entry
  157208725: layout "might change when presenting … directly … **after building
  with the new SDK. This is due to removal of internal constraints with the
  identifier** `UIView-Encapsulated-Layout-Width` and
  `UIView-Encapsulated-Layout-Height`." Two consequences:
  1. **Verified precedent for exactly the gating mechanism our hypothesis assumes:**
     Apple documents iOS 26 removing internal layout machinery *only for binaries
     built with the new SDK*. SDK-linkage-gated internal-behavior swaps in the
     iOS 26 view/layout system are real and admitted, not speculative. [verified]
  2. **KNOWN-12 relevance:** `UIView-Encapsulated-Layout-Height` is the classic
     channel by which a host imposes size on hosted/child root views, and KNOWN-12's
     `useSystemHeightOffsetTrick` found **no system height constraint present (5/5
     appearances)** on the iOS 26 device — consistent with the constraint having
     been removed for new-SDK builds. If the host's size-imposition path changed
     only for new-SDK extensions, that is a candidate root mechanism for the height
     ratchet AND it predicts old-SDK binaries (Gboard) get the legacy sizing path —
     tying KNOWN-12 and the touch loss to the same linked-on-or-after gate.
     [reasoned from verified pieces; the tie is unproven]

So Apple's intended durable path for new-SDK keyboards is: no new contract. When the
flag dies with Xcode 27, the only durable fixes are (a) Apple fixing the forwarding
(the Feedback report, `hosted-touch-consumption.md` §6 — now strengthened by
whatever the flag experiment shows) and (b) geometry that keeps aimed touches inside
the delivered region (§5b there: stock-frame-aligned caps, hairline visual gaps).
[reasoned from verified absence]

---

## 5. Decision tree

**Step 0 — the experiment (one build, no code changes):** add
`UIDesignRequiresCompatibility = YES` to the **appex** Info.plist. Two free
observables before any touch counting: (i) did the keyboard's iOS 26 glass chrome
(rounded wrapper) revert to legacy square chrome? (ii) do the known dead spots
(G–H, T–Y, space-bottom) still swallow slow deliberate presses? Then, single-variable,
the same key in the **containing app's** Info.plist (in case the hosting layer reads
the host bundle of the extension's containing app rather than the appex). Same
session, run §2.3's Gboard chrome + exact-coordinate checks.

```
Flag in appex → chrome reverts AND dead spots gone
├─ SHIP IT (flag=YES in appex; visual-regression pass per §1.4 caveats)
│   ├─ Runway: until Xcode 27 becomes mandatory (~April 2027) — the flag is
│   │   build-SDK-keyed, so runtime iOS 27 does NOT kill shipped builds [§1.3]
│   └─ Durable path, started NOW (no replacement API exists, §4):
│       1. File the FB report (hosted-touch-consumption.md §6) UPGRADED with the
│       │  flag result — "legacy compat mode restores delivery" is the strongest
│       │  possible signature that the new hosting path drops these touches, and
│       │  gives Apple a regression bisect for free.
│       2. Land §5b geometry (stock-frame-aligned caps, hairline gaps) anyway —
│       │  it is the only extension-side mitigation that survives Xcode 27.
│       3. Re-test every iOS 27 beta; watch iOS 27 SDK diffs for a keyboard
│          hosting contract (none exists today, §4).
│
├─ Chrome reverts BUT dead spots remain
│   → The design gate is real but the touch consumer is NOT behind it.
│   → SDK-linkage theory dead for touch; pivot to candidate #1: the KNOWN-12
│     486/258 window geometry as the misalignment source. Next lever: the
│     height-shift/misalignment probe (hosted-touch-consumption.md §5a) plus a
│     KNOWN-12-fix arm (any build where declared height == visual content height)
│     — if a 258 pt-clean window has no dead spots, KNOWN-12 and the touch loss
│     are the same bug, which transforms both FB reports.
│
└─ Flag ignored in appex (chrome unchanged) — and containing-app arm also fails
    → Undocumented-scope answer is "app-level only" [§1.2]. Next-best
      knowledge-derived levers, in order:
      1. OLD-SDK LOCAL BUILD — build Aura with the iOS 18 SDK (older Xcode,
         deployment target 17 unchanged) and test the dead spots on-device. Not
         shippable (iOS 26 SDK mandatory for App Store since 2026-04-28
         [verified]), but it tests the ENTIRE hypothesis in one build: old-SDK
         Aura clean → SDK-linkage gating confirmed → FB report gains its
         smoking gun; old-SDK Aura still drops → SDK theory fully dead, the
         loss is geometry/config-conditioned (candidate #1) → §5a probe next.
      2. Height-shift/misalignment probe (§5a) + KNOWN-12-clean-height arm, as
         above.
      3. §5b hairline-gap alignment as the shippable mitigation regardless.
      4. FB report with whichever discriminator evidence steps 1–2 produced.
```

Ordering note: every branch converges on §5b geometry + the FB filing; the branches
only change how strong the FB evidence is and whether the flag buys the interim.
[reasoned]

---

## 6. Sources

Verified primary:
- Apple documentation JSON, `UIDesignRequiresCompatibility` (fetched 2026-08-13):
  https://developer.apple.com/documentation/BundleResources/Information-Property-List/UIDesignRequiresCompatibility
- WWDC23 session 10281 "Keep up with the keyboard" (via `hosted-touch-consumption.md`)
- Apple docs: UIKeyboardLayoutGuide, UIInputViewController, inputAccessoryView
- Xcode 26 release notes:
  https://developer.apple.com/documentation/xcode-release-notes/xcode-26-release-notes
- iOS & iPadOS 26 release notes (fetched via docs JSON 2026-08-13; entries
  157208725, 152375527, 154158767, 154163977):
  https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-26-release-notes
- KeyboardKit releases: https://github.com/KeyboardKit/KeyboardKit/releases ;
  issue #1027
- react-native-keyboard-controller `KeyboardExtenderContainerView.swift` (flag →
  keyboard chrome branch):
  https://github.com/kirillzyusko/react-native-keyboard-controller/blob/main/ios/views/KeyboardExtenderContainerView.swift
- CarGuo/gsy_flutter_book `Flutter-iOS26-Keyboard-Rebuild.md` (flag reverts iOS 26
  keyboard translucency/rounding; Flutter keyboard-region rebuild):
  https://github.com/CarGuo/gsy_flutter_book/blob/master/Flutter-iOS26-Keyboard-Rebuild.md
- dotnet/maui #32814 (flag not honored):
  https://github.com/dotnet/maui/issues/32814
- TomaszLizer/iOS-PDFKit-with-UI-compatibility-mode-crash (flag side-effect crash):
  https://github.com/TomaszLizer/iOS-PDFKit-with-UI-compatibility-mode-crash
- Orange-OpenSource/ouds-ios #1557 (flag on iOS 27 beta):
  https://github.com/Orange-OpenSource/ouds-ios/issues/1557
- iOS 26 SDK App Store mandate (2026-04-28):
  https://dev.to/arshtechpro/ios-26-sdk-is-now-mandatory-here-is-what-actually-changes-for-your-app-39m4

Verified secondary / reporting:
- byteiota: Xcode 27 removes the flag / Liquid Glass mandatory, ~April 2027:
  https://byteiota.com/liquid-glass-ios27-mandatory/ ,
  https://byteiota.com/ios-27-makes-liquid-glass-mandatory-act-before-april-2027/
- Donny Wals (2025-06-10): flag usage + temporary intent:
  https://www.donnywals.com/opting-your-app-out-of-the-liquid-glass-redesign-with-xcode-26/
- Jesse Squires WWDC25 notes (session 219 "Meet Liquid Glass"):
  https://jessesquires.github.io/wwdc-notes/2025/liquid_glass.html
- MacObserver (2025-10-21), iOS 26 stock-keyboard wrong-character bug:
  https://www.macobserver.com/news/youre-not-imagining-it-the-ios-26-keyboard-is-broken/
- Stack Overflow 79786469, 79847470, 79724594 (flag/tab-bar/toolbar issues)

Research passes (scratchpad, this session): `research-flag.md`,
`research-ecosystem.md`, `research-arch.md` — pi-research, 2026-08-13. The
ecosystem pass's synthesis paragraphs overreached its citations and are discounted
per §2.1; only its concretely-sourced items are used.

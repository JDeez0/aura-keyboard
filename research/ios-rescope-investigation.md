> **VERIFICATION NOTE (2026-07-26):** **the central claim in Path 1 is half wrong, and the wrong half
> is load-bearing.** Line 45 concludes Screen Time is "threshold/schedule-driven, not
> real-time-content-driven". Applying a shield is in fact an **ordinary imperative runtime write**:
> `ManagedSettingsStore` is a plain class, iOS 15+, with nothing in
> [its documentation](https://developer.apple.com/documentation/managedsettings/managedsettingsstore)
> (retrieved 2026-07-26) restricting it to extensions or schedules. A shipping open-source module does
> exactly this — "`setBlockConfiguration()` applies shields via `ManagedSettingsStore`", removed by
> `temporaryUnlock()`, with `DeviceActivityMonitor` used only to **re-apply** after an unlock window
> expires ([expo-app-blocker](https://github.com/eylonshm/expo-app-blocker), updated 2026-07-18).
> What *is* true is the **pre-selection** constraint: the shieldable set must come from
> `FamilyActivityPicker`, tokens are opaque, and there is no API to enumerate installed apps.
> **So the real blocker was never the Screen Time API — it is that the keyboard extension cannot get a
> process running to make the call.** That reframing matters: nothing in Apple's docs says a *keyboard*
> extension may not hold `com.apple.developer.family-controls` and write a shield directly, and
> `DeviceActivityMonitor`/`ShieldAction` extensions do write to the store. **Untested hypothesis, not
> fact** — but if it holds, the real-time loop is possible and this document's bottom line changes.
> A one-day device spike settles it.
> Also: line 84's Path 5 is stronger than stated — Guideline **4.4.1** independently forbids keyboard
> extensions from launching any app besides Settings
> ([App Store Guidelines](https://developer.apple.com/app-store/review/guidelines/), 2026-06-08), so this
> is policy as well as a technical regression. Guidelines 4.10, 5.5 and 2.5.1 as quoted here are verified.
> Full analysis: [`../docs/audits/claims-verification.md`](../docs/audits/claims-verification.md).

# Aura on iOS — Can We Build the Original Vision? (Exhaustive Investigation)

**Question:** Can a custom keyboard on iOS detect content in real-time and **disable/restrict the user's other apps in real-time** (e.g., user types angry text → Aura immediately blocks Twitter/Snapchat)?

**Method:** Depth-2 multi-agent research (6 specialists: iOS system APIs, network/MDM security, competitive intelligence, private frameworks, automation/keyboard, jailbreak/App Store forensics) + targeted follow-ups on how Opal, one sec, and Freedom actually ship. Raw research: `ios-rescope-raw-research.md`.

**Date:** July 2026. Covers iOS 18 → iOS 27.

---

## Bottom line up front

**The original vision is not buildable on iOS for a consumer App Store app.** This is now confirmed exhaustively, not just inferred. There is exactly **one production-legal path that gets close** — and it requires accepting a **1–3 minute delay** instead of real-time, exactly as the competitor **one sec** already does. Every other path is either App-Store-banned, MDM-only, jailbreak-only, or impossible.

But "close" is genuinely good enough to ship a great product. The recommendation at the end is a **hybrid: real-time in-keyboard intervention + delayed (1–3 min) app shielding + network-layer blocking as a complement.** That is the realistic Aura on iOS.

---

## Why it's impossible — the three walls

The original vision requires chaining three capabilities. iOS blocks each one independently, so the chain fails at every link:

| Link needed | iOS reality | Verdict |
|---|---|---|
| **(A) Keyboard infers intent in real-time** | Keyboard extension is memory-capped and jetsam-killed; **Apple publishes no figure** and evidence spans 40–70 MB (see the note at the top of this file). An LLM is orders of magnitude over any of them; the process is killed on dismiss. | Must use a tiny classifier, not an LLM — *solvable* |
| **(B) Signal leaves the keyboard to something that can act** | Keyboard can't wake the host app; iOS 18 broke selector-based URL opening; `BGProcessingTask` runs **only when device idle** and is killed when the user returns. | **Broken** for real-time |
| **(C) That "something" disables another app instantly** | No `SYSTEM_ALERT_WINDOW` equivalent. `ManagedSettings` shields exist and **are applied by an ordinary imperative runtime write** — see the correction at the top of this file. Two real limits remain: the shieldable set must be **user-pre-selected** (opaque tokens, no enumeration), so a *newly opened* app can never be shielded; and per (B) nothing is running to make the call. | **Broken for "whatever they opened".** For the pre-selected set the wall is (B), not (C) — and (B) has an untested branch |

iOS 27 (250 new features, Screen Time upgrades, Core AI) **changes none of this.** Core AI is on-device ML only; it provides no app-control or lifecycle APIs to extensions. [9to5mac — iOS 27 Screen Time](https://9to5mac.com/2026/06/10/apple-is-giving-screen-time-and-parental-controls-a-long-overdue-upgrade-in-ios-27/) · [Apple — Core AI](https://developer.apple.com/documentation/coreai)

---

## Every path investigated, with a verdict

Legend: ✅ production-viable · ⚠️ viable-with-major-caveats · ❌ App-Store-banned · 🔒 MDM/supervised-only · 💀 jailbreak-only · 🚫 impossible

### Path 1 — Screen Time API (FamilyControls + DeviceActivity + ManagedSettings) ✅ (the real path, but not real-time)

**How it works:** User grants Screen Time Access. `FamilyActivityPicker` selects target apps (as opaque tokens). A **`DeviceActivityMonitor` extension** receives callbacks (`intervalDidStart`, `intervalDidEnd`, `eventDidReachThreshold`) and writes to a **`ManagedSettingsStore`** to apply/clear **shields**. `ShieldConfiguration`/`ShieldAction` extensions customize the blocking UI. [Apple — Screen Time API](https://developer.apple.com/documentation/screentimeapidocumentation) · [DeviceActivityMonitor](https://developer.apple.com/documentation/deviceactivity/deviceactivitymonitor) · [ManagedSettingsStore](https://developer.apple.com/documentation/managedsettings/managedsettingsstore)

**What it CAN do:** shield pre-selected apps; fire on schedules; fire on usage-duration thresholds ("after 5 min in Twitter, shield it"). This is exactly how **Opal** and **one sec** work. [Opal engineering blog](https://www.opal.so/blog/opals-screen-time-framework) · [one sec Delayed Interventions](https://tutorials.one-sec.app/en/articles/3973762)

**What it CANNOT do:** be triggered **sub-second by content typed in another app**. The monitor fires on time/usage thresholds, not on arbitrary programmatic signals from a keyboard. And the user can always toggle off "Apps with Screen Time Access" in Settings (by design — it's user-overridable, unlike MDM).

**Verdict:** ✅ This is the production-legal app-blocking primitive on iOS. But it is **threshold/schedule-driven, not real-time-content-driven.**

### Path 2 — "Delayed Intervention" pattern (the one sec model) ✅ — **this is the realistic Aura**

**The insight that makes Aura shippable:** **one sec** turned the latency limit into a *feature*. Their "Delayed Interventions" (v4.1, iOS 16+) apply a block **1–3 minutes after** a trigger rather than instantly — and it's *more* effective behaviorally than instant blocking. [one sec docs](https://tutorials.one-sec.app/en/articles/3973762)

**Applied to Aura:** keyboard detects escalation → writes a derived signal to the App Group → a `DeviceActivityMonitor` (or the host app on next foreground) applies a **shield to the user's pre-selected danger apps for the next N minutes.** Not instant, but within 1–3 minutes — and the user has already been nudged in-keyboard in real-time (Path 1's in-keyboard card, which you own).

**Verdict:** ✅ The single best answer. Real-time nudge (in your keyboard view) + delayed enforcement (via Screen Time). This is the loop in `02-architecture.md`, now rigorously justified.

### Path 3 — Network-layer blocking via NetworkExtension ⚠️ (complement, not replacement)

**How it works:** A **local VPN profile** (`NETunnelProviderManager` / `NEAppProxyProvider`) or **`NEFilterProvider`** drops network traffic for specific domains/sockets — effectively "disabling" an app by cutting its connectivity without killing the process. This is how **Freedom** filters web content alongside Screen Time for app blocking. [Freedom — how it blocks on iOS](https://support.freedom.to/en/articles/14596751-how-freedom-blocks-apps-and-websites-on-ios) · [Apple — NetworkExtension](https://developer.apple.com/documentation/networkextension)

**Hard constraints:**
- **`NEFilterProvider` is sandboxed** — no IPC, no disk, no network egress from the filter extension. So the keyboard **cannot signal it in real-time.** Same wall as Path 1.
- **Per-App VPN requires MDM** — consumer apps cannot self-serve per-app routing rules. [NETunnelProviderManager docs](https://developer.apple.com/documentation/networkextension/netunnelprovidermanager)
- **Guideline 5.4** strictly regulates VPN apps; Apple explicitly rejects apps that "use a VPN profile or root certificate to block ads or other content in a third-party app." [App Store Guidelines](https://developer.apple.com/app-store/review/guidelines/) · [IVPN on Apple's VPN rules](https://www.ivpn.net/blog/insights-apple-app-store-rules-vpn-apps/)
- **New in iOS 26 (WWDC 2025):** a **URL Filter** type that makes decisions on the *full URL*, not just hostname — more granular, but still network-layer, still not keyboard-triggerable in real-time. [WWDC25 — Filter and tunnel network traffic](https://developer.apple.com/videos/play/wwdc2025/234/)

**Verdict:** ⚠️ Useful as a **complement** (block the danger app's domains when a session is active, like Freedom does), but it cannot deliver the keyboard→block real-time loop, and it carries App Review risk. Not the primary mechanism.

### Path 4 — App Intents + Focus modes ❌ (dead end for blocking)

**How it works:** `FocusFilterAppContext` / `SetFocusFilterIntent` let your app respond to the *currently active Focus mode*. [Apple — App Intents](https://developer.apple.com/documentation/appintents/) · [App Intents Focus](https://developer.apple.com/documentation/appintents/focus/)

**Why it fails:** Focus filters change **your own app's** behavior when a Focus is active. They **cannot block other apps.** And a keyboard can't reliably invoke a Shortcut to switch Focus modes (see Path 5).

**Verdict:** ❌ Does not solve the problem.

### Path 5 — Shortcuts / Automation ❌ (unreliable + iOS 18 broke the trigger)

**How it works:** `shortcuts://run-shortcut?name=...` URL scheme can run a saved Shortcut. [Apple — run a shortcut from a URL](https://support.apple.com/guide/shortcuts/run-a-shortcut-from-a-url-apd624386f42/ios)

**Why it fails:**
- **iOS 18 broke selector-based URL opening from keyboard extensions** — the mechanism a keyboard would use to fire the shortcut URL. [KeyboardKit — iOS18 breaks URL opening](https://keyboardkit.com/blog/2024/09/11/ios18-breaks-selector-based-url-opening)
- Even if it worked, Shortcut execution latency + background limits make it unreliable for real-time blocking.
- Shortcuts can't block arbitrary apps anyway (no such action exists).

**Verdict:** ❌ Fragile, blocked by iOS 18 changes, and doesn't have a "block app" action regardless.

### Path 6 — XPC / launchd daemon ❌ (sandbox blocks the use case)

**How it works:** `NSXPCConnection` (iOS 17.4+) for IPC; launchd-managed services. [Apple — XPC](https://developer.apple.com/documentation/xpc)

**Why it fails:** XPC exists on iOS, but launchd daemons with the privileges needed to manage other apps are **not available to third-party apps.** XPC services are bound to the client's lifetime and sandbox. A keyboard could theoretically signal a host-app XPC service, but that service has no more app-control power than the host app does — it's still sandboxed out of `ManagedSettings`-triggering-from-background.

**Verdict:** ❌ Doesn't escape the sandbox; no privilege gain.

### Path 7 — MDM / supervised-device distribution 🔒 (works, but not consumer)

**How it works:** Supervised devices (via Apple Configurator / ABM / ASM) support **180+ restriction keys** including `blockedAppBundleIDs`, `allowAppInstallation`, `allowAppRemoval`. Enforced at the OS level, not user-overridable. [Apple — Restrictions payload](https://developer.apple.com/documentation/devicemanagement/restrictions) · [Apple — supervised device restrictions](https://support.apple.com/guide/deployment/restrictions-for-supervised-devices-dep6b5ae23e9/web) · [Intune supervised config](https://learn.microsoft.com/en-us/intune/device-security/security-configurations/ios-ipados-supervised)

**Why it fails for consumer Aura:** **Guideline 5.5** limits MDM apps to enterprises, schools, or government; parental control is a narrow exception. A consumer App Store app cannot ship MDM features. [App Store Guidelines](https://developer.apple.com/app-store/review/guidelines/)

**Verdict:** 🔒 Viable **only as a B2B/parental/SaaS wedge** distributed via supervised enrollment — a genuine alternative business model (see "Strategic implication" below), but not the consumer C2C product.

### Path 8 — Private APIs (SpringBoardServices / BackBoardServices / FrontBoardServices, SBSRelaunchFromBackplane) 💀

**Why it fails:** **Guideline 2.5.1** mandates public APIs only; violations → rejection + possible developer-program termination. No confirmed reachability of these in iOS 27, and using them relegates the product to jailbreak. [App Store Guidelines](https://developer.apple.com/app-store/review/guidelines/)

**Verdict:** 💀 Jailbreak-only. Not a path for a real product.

### Path 9 — Jailbreak 💀

Would bypass all sandbox restrictions, but is not a mass-market distribution channel.

**Verdict:** 💀 Out of scope for a real business.

---

## New business-model risk discovered (Guideline 4.10)

Worth flagging separately: **App Store Guideline 4.10** prohibits monetizing built-in capabilities like the Screen Time APIs. Since Aura's app-blocking leans entirely on free system frameworks, there's a real risk that *charging for the blocking feature itself* runs afoul of 4.10. The workaround the competitors use: charge for the **AI/reflection/accountability layer on top**, not for the blocking primitive. Aura's business model must be priced around the **insights + deep-LLM reflection + accountability partner**, with blocking as the free substrate. [App Store Guidelines](https://developer.apple.com/app-store/review/guidelines/)

---

## Competitive confirmation (this is how the shipped apps actually do it)

| App | App-blocking method | Real-time from keyboard? |
|---|---|---|
| **Opal** | Screen Time (DeviceActivityMonitor + ManagedSettings) + local VPN for web | No — schedule/threshold |
| **one sec** | Screen Time + **Delayed Interventions (1–3 min)** | No — delayed by design |
| **Freedom** | Screen Time for apps + local VPN for web | No — session-based |
| **ScreenZen** | Screen Time friction (pause-before-open) | No |

**None of them do real-time keyboard→app blocking.** That confirms it's not a gap in their engineering — it's a platform limit. Aura's differentiation is the **content-awareness at the keyboard**, which they all lack — not the blocking mechanism (which is commoditized on Screen Time).

---

## Strategic implication — two viable iOS products, pick one (or sequence)

**Product A — Consumer wellness keyboard (the `02-architecture.md` plan).**
Real-time in-keyboard nudge + delayed (1–3 min) Screen Time shield on pre-selected apps + network-layer (VPN) complement. This is buildable, App-Store-legal, and differentiated by content-awareness. **Recommended v1.**

**Product B — Supervised-device / parental B2B.**
Distribute via MDM/ABM to families, schools, clinics. Gets the OS-level, non-bypassable app control (`blockedAppBundleIDs`) that consumer Aura can't have. Different go-to-market (not App Store C2C), but the *strongest* technical blocking. **Possible v2 or parallel vertical** — and the only way to get true "disable apps" on iOS.

---

## Revised loop for iOS (replaces the deck's loop)

```
USER TYPES (escalation detected by fast classifier in keyboard)
        │
        ├──► (REAL-TIME, 0s)  In-keyboard reflect/pause card  ← you own this view
        ├──► (REAL-TIME, 0s)  Local notification (Time Sensitive)
        │
        └──► (DELAYED, 1–3 min) Derived signal → DeviceActivityMonitor
                              → ManagedSettings shield on PRE-SELECTED apps
                              → shield lifted after cooldown
                              (+ optional VPN-domain block while shielded)
```

This is the realistic, shippable Aura on iOS. It is **not** what the deck describes, but it preserves the spirit (content-aware, in-the-moment self-regulation with real enforcement) and is the same conclusion `02-architecture.md` reached — now backed by exhaustive evidence rather than inference.

---

## Sources

- [Apple — Screen Time API frameworks](https://developer.apple.com/documentation/screentimeapidocumentation)
- [Apple — DeviceActivityMonitor](https://developer.apple.com/documentation/deviceactivity/deviceactivitymonitor)
- [Apple — ManagedSettingsStore](https://developer.apple.com/documentation/managedsettings/managedsettingsstore)
- [Apple — FamilyControls](https://developer.apple.com/documentation/familycontrols)
- [Apple — Core AI (iOS 27)](https://developer.apple.com/documentation/coreai)
- [Apple — NetworkExtension](https://developer.apple.com/documentation/networkextension) · [NETunnelProviderManager](https://developer.apple.com/documentation/networkextension/netunnelprovidermanager) · [WWDC25 Filter/tunnel](https://developer.apple.com/videos/play/wwdc2025/234/)
- [Apple — XPC](https://developer.apple.com/documentation/xpc) · [App Intents](https://developer.apple.com/documentation/appintents/) · [App Intents Focus](https://developer.apple.com/documentation/appintents/focus/) · [Shortcuts URL scheme](https://support.apple.com/guide/shortcuts/run-a-shortcut-from-a-url-apd624386f42/ios)
- [Apple — MDM Restrictions payload](https://developer.apple.com/documentation/devicemanagement/restrictions) · [supervised device restrictions](https://support.apple.com/guide/deployment/restrictions-for-supervised-devices-dep6b5ae23e9/web) · [Intune supervised configs](https://learn.microsoft.com/en-us/intune/device-security/security-configurations/ios-ipados-supervised)
- [Apple — BGProcessingTask](https://developer.apple.com/documentation/backgroundtasks/bgprocessingtask)
- [Apple — App Store Review Guidelines (June 2026)](https://developer.apple.com/app-store/review/guidelines/)
- [9to5mac — iOS 27 Screen Time upgrades](https://9to5mac.com/2026/06/10/apple-is-giving-screen-time-and-parental-controls-a-long-overdue-upgrade-in-ios-27/)
- [KeyboardKit — iOS18 breaks selector URL opening](https://keyboardkit.com/blog/2024/09/11/ios18-breaks-selector-based-url-opening)
- [Freedom — how it blocks on iOS](https://support.freedom.to/en/articles/14596751-how-freedom-blocks-apps-and-websites-on-ios)
- [one sec — Delayed Interventions](https://tutorials.one-sec.app/en/articles/3973762)
- [Opal — Building Opal's Screen Time Framework](https://www.opal.so/blog/opals-screen-time-framework)
- [IVPN — Apple App Store rules for VPN apps](https://www.ivpn.net/blog/insights-apple-app-store-rules-vpn-apps/)

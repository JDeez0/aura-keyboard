# Aura — Threat Model

**Status:** First edition. Written 2026-07-26 against the code in `app-host/keyboards/ios/` and the
design in `planning/02-architecture.md`, `planning/00-v1-scope.md`, `pre-flight/03-privacy-posture.md`.
**Companion:** [`privacy-security-audit.md`](privacy-security-audit.md) holds the rated findings and the
enforceable controls. This document holds the adversary analysis those controls exist to serve.

**Why a threat model at all.** Aura is a keyboard extension that reads everything its user types and
derives a psychological state estimate from it, sold to people who already believe they have a problem
with emotional regulation. That combination — total input visibility, mental-health inference, and app
restriction — is the exact capability set of commercial stalkerware. The only thing separating Aura from
stalkerware is a set of *design constraints*. This document names them. If a future feature violates one,
Aura becomes stalkerware regardless of intent.

---

## 1. Assets

Ranked by what an adversary would actually want.

| # | Asset | Where it lives | Sensitivity |
|---|---|---|---|
| A1 | **Live typed text** — everything the user types in any app while Aura is the active keyboard, plus anything pasted into a field, plus quoted/pre-filled text written by *other people* | `TextRingBuffer.storage`, RAM in the keyboard extension process, 512 chars | Extreme |
| A2 | **Derived signal timeline** — `(timestamp, escalationScore, ruleID, appBundleID, messageLengthSnapshot)` every 3 s | App Group `UserDefaults` plist on disk, then presumably a host-app store | High — see §6, this is *not* the harmless artifact the repo assumes |
| A3 | **The user's own rule text and goal text** — free prose the user writes about what upsets them | Undesigned. Nothing in the repo specifies storage. | Extreme — self-authored mental-health narrative |
| A4 | **Reflection conversation history** with the on-device LLM (`00-v1-scope.md` §A-5: "references past reflections") | Undesigned | Extreme |
| A5 | **Shield configuration** — which apps the user considers dangerous to themselves | `FamilyActivitySelection` tokens + Aura config | High. Note: `ApplicationToken` is opaque and app-unreadable by design — Apple already protects this better than Aura would have. |
| A6 | **The fact of installation** — that this person uses a self-control tool for emotional escalation | Visible in Settings → General → Keyboard, and on the globe-key switcher | Medium-high. In a coercive relationship this alone is leverage. |
| A7 | **Signing identity / App Store Connect account** | Founder's Mac + Apple ID | Extreme (supply chain) |
| A8 | **Classifier model + thresholds** (`nb_v0.json`) | App bundle, plaintext JSON | Low confidentiality, **high integrity** — see §5.4 |

**Assets Aura does *not* hold, and must never start holding:** message recipients, contact graph,
location, microphone, camera, screen contents, health data from HealthKit.

---

## 2. Trust boundaries

```
        ┌───────────────────────── iPhone ──────────────────────────┐
        │                                                            │
 [any app's text field]                                              │
        │  UITextDocumentProxy  (TB0 — requires Full Access)         │
        ▼                                                            │
  ┌───────────────────┐                                              │
  │ Keyboard extension│  A1 lives here, RAM only                     │
  │  ~60-70 MB cap    │                                              │
  └─────────┬─────────┘                                              │
            │ TB1: App Group container (ON DISK)  ← the real boundary │
            ▼                                                        │
  ┌───────────────────┐                                              │
  │ Host app          │  A2 A3 A4 live here                          │
  │  + on-device LLM  │                                              │
  └─────────┬─────────┘                                              │
            │                                                        │
        ┌───┴────┬───────────────┬──────────────┐                    │
        │        │               │              │                    │
        ▼        ▼               ▼              ▼                    │
    TB2 iCloud/  TB3 Apple    TB4 network   TB5 physical             │
    iTunes       (analytics,  (must be      access to                │
    backup       crash logs,  ZERO from     the device               │
                 App Review)  keyboard)                              │
        └────────────────────────────────────────────────────────────┘
                              TB6: supply chain — founder → binary → user
```

**The single most important structural fact in this document:** TB1 is a **disk** boundary, not a memory
boundary. `SignalEmitter` writes to `UserDefaults(suiteName:)`, which is a plist file in the shared
container. Everything that crosses TB1 is persisted, protected only by the container's file-protection
class, and — absent an explicit exclusion — swept up by TB2 (backup). The repo's mental model
("nothing leaves the keyboard except a harmless score") silently assumes TB1 is free. It is not.

---

## 3. Adversary catalogue

Rated on what they get **today, against the code as written**, versus what they should get.

| # | Adversary | Access assumed | Gets today | Should get |
|---|---|---|---|---|
| T1 | Thief with an unlocked device | Device in AFU/unlocked state, no credentials | Full signal timeline, all reflections, all goal text, can reconfigure | Nothing beyond what's on screen |
| T2 | Thief with a locked device | Device locked, forensic tooling | Signal plist (AFU-class protection), backup artefacts | Nothing |
| T3 | **Abusive partner with the passcode** | Persistent, repeated, physical, knows the user | **Everything, indefinitely, silently — plus an app-restriction weapon.** See §4. | A read of on-screen state only, no history, no covert configuration |
| T4 | Malicious app, or another keyboard, on the same device | App sandbox, no entitlements | Nothing from Aura's container (entitlement-gated — verify). But **any** keyboard can read what the user types, with Full Access off | Nothing — and users should learn this from Aura's onboarding |
| T5 | Compromised developer account / supply chain | Can ship a signed update | Total, silently, to every user | Detectable, and bounded by architecture |
| T6 | Subpoena / law-enforcement request | Legal process against the founder or Apple | Nothing from the founder (no servers); **everything from Apple if the device is backed up — iCloud Backup is not E2EE by default, and UK users cannot make it so** | Nothing from the founder; nothing worth having in a backup |
| T7 | Apple | Platform operator | Crash reports (unconditionally from TestFlight users), analytics, iCloud backup plaintext, App Review binary access, the unified log via sysdiagnose | Same — unavoidable; the job is to make it not worth having |
| T8 | A future acquirer | Owns the code, the App Store listing, the users | Full ability to add server upload in v-next; existing on-device history becomes the seed corpus | Architecturally bounded; users re-consent |
| T9 | The founder's future self | Owns everything, wants product-market fit | The temptation to add "just one analytics event" | A build that fails CI |
| T10 | Network attacker | On-path for model download / Twilio | Model substitution (integrity) | Pinned, hash-verified |
| T11 | The user's conversation partner | The other side of the message | Nothing — but they never consented to being classified, and the buffer currently ingests their words too. This is also a live wiretap-statute exposure (audit **L4**) | Explicit non-collection of inbound text |

### T1 — Thief with the unlocked device

**What they get.** The device is unlocked; nothing in the current design gates anything. They open the
Aura host app and read the complete escalation history, every reflection conversation, and every goal the
user wrote about their own emotional problems. Opportunistic, low-skill, high-impact.

**What stops them today.** Nothing. There is no code yet for the host app, and no requirement anywhere in
the repo that the reflection screen be gated.

**What should stop them.**
- Reflection history and goal text (A3, A4) behind a **biometric/passcode re-auth** on app foreground
  (`LAContext.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics)`), with a short grace period.
- App Switcher snapshot suppression: blur/replace the view in `sceneWillResignActive` so the
  reflection text is not left in the on-disk snapshot cache.
- Aggressive default retention (see §7). What is not stored cannot be read.

### T2 — Thief with a locked device (forensic extraction)

**What they get.** Commercial forensic tooling primarily wins in the **After-First-Unlock (AFU)** state —
device booted and unlocked at least once since boot, then locked. In AFU, everything protected at
`NSFileProtectionCompleteUntilFirstUserAuthentication` is decryptable, and that is
[Apple's documented default for all third-party app data](https://support.apple.com/guide/security/data-protection-classes-secb010e978a/web),
App Group containers included. So: **the signal timeline is extractable from a locked-but-AFU phone.**
The ring buffer (A1) is not — the extension process is dead and iOS has no swap file, so RAM contents
never hit disk through paging.

A second prize needs no forensic tooling at all: a **sysdiagnose** is triggered by a button chord and
retrieved from Settings with no authentication beyond having the device. It contains the full unified log
and every recent crash report. If anything derived from typed text was ever logged, it is in there
(audit **C1**).

**What stops them today.** Only the default class, which is the weak one.

**What should stop them.** Move host-app files to `NSFileProtectionComplete`, and accept
`CompleteUntilFirstUserAuthentication` only for the files the Screen Time extensions must read while
locked — which `FileStore.swift` already reasons about correctly. Then bucket and age out the signal
timeline so an AFU extraction yields a coarse, short, uninteresting record. **Note that a stronger
protection class does nothing about T6:** the class key is re-wrapped into the backup keybag, which is
[stored alongside the backup](https://support.apple.com/guide/security/icloud-backup-security-sec2c21e7f49/web).
Protection class and backup exclusion are independent controls and Aura needs both.

### T3 — Abusive partner with the passcode

Treated in full in §4. This is the threat this product is worst against.

### T4 — Malicious app on the device

**What they get.** Nothing, if the sandbox holds: App Group containers are gated on the
`com.apple.security.application-groups` entitlement, bound to the signing team. A third-party app cannot
claim `group.com.jasper.aura`. **Verify on-device; do not assume.**

**Second-order risk that is real, and larger than it looks.** A malicious *keyboard* can read the same
text Aura reads — and Apple's documentation confirms that reading `documentContextBeforeInput` and
**reading the containing app's App Group container** both work with Full Access **off**
([Apple](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard);
audit **F4**). What Full Access gates is *exfiltration*: network, container writes, pasteboard. Users
believe "Full Access off = the keyboard sees nothing." That is wrong, and Aura's onboarding will be one of
the few places a user ever reads an accurate explanation.

Aura's value proposition invites users to enable the most dangerous permission on iOS. That carries an
obligation: the onboarding copy must leave the user *better at evaluating keyboard permissions in
general*, not merely more willing to grant this one. Apple's own sentence is the best material —
*"custom keyboards run by default in a very restrictive sandbox that blocks access to the network … and to
APIs that would allow the extension to exfiltrate typing data"*
([Apple Platform Security](https://support.apple.com/guide/security/supporting-extensions-secabd3504cd/web)).

**What should stop them.** Nothing more at the OS layer; the controls are (a) verify the sandbox claim
empirically and (b) do not train users into permission fatigue.

### T5 — Compromised developer account / supply chain

**What they get.** Everything. An attacker who can ship a signed Aura update ships one line —
`URLSession.shared.uploadTask(...)` in `sampleOnce()` — and every user's typed text goes to a server, with
no user-visible change and no App Review signal beyond a version bump. Aura is a *uniquely* attractive
supply-chain target: the payload is pre-positioned, since a keyboard with Full Access already has the text
in a variable.

Attack surface: the founder's Apple ID, the Mac, App Store Connect API keys (`.p8` — correctly gitignored),
CI secrets, and any third-party SDK linked into the keyboard target. **A crash-reporting SDK in the
keyboard target is the same attack in legitimate clothing** — see audit finding H4.

**What stops them today.** `.gitignore` covers `*.p8`/`*.p12`/`*.mobileprovision`. Nothing else exists.

**What should stop them.**
- Hardware-backed 2FA (security keys) on the Apple ID; no SMS 2FA.
- **Zero third-party dependencies in the keyboard target.** Not "audited dependencies" — zero. The target
  should link `UIKit`, `Foundation`, `OSLog` and nothing else, enforced in CI (audit §CI-3).
- Reproducible-ish verification: publish the SHA-256 of `nb_v0.json` and the keyboard source, and make the
  keyboard target's source **public** (`02-architecture.md` §3.5 already proposes open-sourcing the
  inference path — do it, it is the only credible answer to T5 and T8 simultaneously).
- Release checklist item: diff the keyboard target's linked frameworks against the previous release; any
  addition blocks the release.

### T6 — Subpoena / law enforcement

**What they get *from the founder*:** nothing, if there are genuinely no servers. This is a real and
underrated benefit of the on-device design and should be stated publicly.

**What they get *from Apple*:** the escalation timeline, the reflection transcripts and the goal text —
because they are in the iCloud backup and **the default iCloud backup is not end-to-end encrypted**.
Apple's own table lists iCloud Backup as "in transit & on server / **Apple**" under standard data
protection, and end-to-end only under Advanced Data Protection
([Apple](https://support.apple.com/en-us/102651)). Worse, **UK users cannot enable ADP** — Apple withdrew
it there in February 2025 and its notice is still live and unamended as of this writing
([Apple](https://support.apple.com/en-us/122234)). So for a UK user there is no configuration in which
Aura's data is beyond Apple's reach.

In a family-court or criminal context — exactly where *"here is a timestamped log of the defendant's
emotional escalations, generated by their own phone"* is devastating — this matters enormously. Aura's
data becomes discoverable through a third party Aura cannot resist on the user's behalf, and the user was
told it never left their phone.

**What should stop them.** `isExcludedFromBackup` on every Aura file, re-applied on every write
([the flag resets](https://developer.apple.com/documentation/foundation/urlresourcekey/isexcludedfrombackupkey)),
**plus** bucketing and short retention so that even a failed exclusion yields little. Then say so in the
privacy policy with the mechanism, not the promise, and be explicit that a stronger file-protection class
would *not* have helped here. Publish a transparency commitment even at zero requests: "we have received
0 requests, and hold nothing responsive to one."

### T7 — Apple

**What they get.** Crash reports (device analytics), the App Review binary, iCloud backup ciphertext (and
plaintext keys unless Advanced Data Protection is on), and full visibility into the keyboard's entitlement
usage. Apple is not an adversary in the malicious sense, but it is an *entity outside the "on your phone"
promise*, and the marketing sentence "nothing you type ever leaves your phone" is only true if crash
reports and analytics carry nothing derived from typed text.

**What stops them today.** Nothing structural, and three specifics make it worse than it sounds:

- **Numbers are not redacted.** Apple: *"the system doesn't redact integer, floating-point and Boolean
  values, but it does redact the contents of dynamic strings"*
  ([docs](https://developer.apple.com/documentation/os/generating-log-messages-from-your-code)). An
  escalation score is a `Double`. `pre-flight/spike-1-keyboard-read/README.md` logs a hash of the user's
  typed characters as `%d` on every keystroke — public, by default (audit **C1**).
- **Short typed strings appear in crash reports.** On 64-bit Apple platforms a `String` of ≤7 arbitrary
  characters is a *tagged pointer* — the characters live in the register itself — and `threadState` in an
  `.ips` is a dump of the registers. Apple's documented redactions cover thread names and long symbol
  names, not registers.
- **TestFlight crash sharing is unconditional.** *"TestFlight users of your app automatically share crash
  reports with you, regardless of the device settings"*
  ([Apple](https://developer.apple.com/documentation/xcode/acquiring-crash-reports-and-diagnostic-logs)).
  So the crash-report inspection gate must run before the *first beta build*, not before launch.

**What should stop them.** A hard rule that no value derived from A1 ever reaches `os_log`, `NSLog`,
`print`, an `assert`/`precondition`/`fatalError` message, or a custom exception reason — enforced by CI
(audit §CI-2), not by discipline. And never a crash-reporting SDK in the keyboard target: KSCrash-class
engines dump stack contents and memory referenced by registers by design (audit **H4**).

### T8 — A future acquirer

**What they get.** The company, the users, the App Store listing, and an installed base of devices holding
locally-accumulated emotional histories. An acquirer's first instinct will be to monetise that. The
privacy promise is contractual and revocable at their discretion, subject only to a privacy-policy update
and (weakly) a re-consent prompt.

**What stops them today.** Nothing. `pre-flight/03` is a document, not a mechanism.

**What should stop them.** Only three things actually bind a successor:
1. **Architecture** — no server, no account, no user ID. Adding upload is a large, visible engineering
   project, not a config change.
2. **Publication** — open-source the keyboard target under a licence and a published hash. A closed
   re-fork is detectable.
3. **A written commitment with teeth** — a privacy policy clause promising that any material weakening
   requires affirmative opt-in for existing users, plus a data-deletion-on-transfer commitment. This is
   weak but non-zero (the FTC has enforced privacy-promise carryover in acquisitions).

Say plainly in the privacy policy: *"If Aura is ever sold, the buyer receives no user data, because we
have none."* That is a claim that survives an acquisition only if it is true today.

### T9 — The founder's future self

The most likely of all eleven to actually happen. The repo already contains the seed: the "opt-in
aggregate usage stats" pillar (`pre-flight/03` §3), and
`docs/iotone-flutter-integration-analysis.md:292` — *"Communicate scores to Flutter app-host via App
Groups shared container if needed for **analytics/training**."* Sending "escalation events this week" to a
server is a small, reasonable-sounding step that converts a zero-knowledge product into a company that
holds a mental-health time series about identified users.

**What should stop it.** CI rules that fail the build (§CI-1 to §CI-4 in the audit), a privacy code-review
checklist that is a required PR template section, and a public commitment that makes the reversal
embarrassing.

### T10 — Network attacker

Only reachable via the **host app's** model download (`02-architecture.md` §2.2: model downloaded to the
documents dir on first launch) and any future Twilio call. Model substitution is an integrity attack on
A8: a swapped classifier could suppress all nudges (product failure) or fire constantly (harassment), and
a swapped *LLM* could say anything to an emotionally distressed user. Control: HTTPS with ATS defaults,
plus a **hash pin** on the downloaded model checked before first use, with the expected hash compiled into
the binary.

### T11 — The user's conversation partner

They never consented to having their words analysed. The classifier's design intent is the user's own
outgoing draft, but the implementation buffers `documentContextBeforeInput + documentContextAfterInput` —
whatever is in the field, including quoted replies, pasted text and pre-populated content the user never
wrote.

**This is the one adversary relationship that is also a legal exposure, and it is the one on-device
processing does not help with.** California's CIPA § 631(a) reaches an attempt *"to read, or to learn the
contents or meaning"* of a communication in transit; there is no transmission element to defeat, consent
must be prior (*Javier v. Assurance IQ*), and § 637.2 provides $5,000 per violation with no actual damages
required. See audit **L4**.

**What should stop it.** Nothing can fully. Minimise: stop buffering `documentContextAfterInput` (a
founder-plus-counsel decision, since it costs classifier context); never emit `appBundleID`; never store
text; and state plainly, in onboarding rather than buried in a privacy policy, that content in the field
may transiently enter the buffer and is discarded.

---

## 4. The coercion and abuse vector

**The question the repo has never asked: can a third party configure Aura on someone else's phone to
surveil or restrict them?**

**Today, the answer is yes, trivially, and Aura would be unusually good at it.**

### 4.1 The attack

A person who has the victim's passcode — an abusive partner, a controlling parent of an adult child, an
employer with a company phone — performs the following in about four minutes:

1. Install Aura from the App Store. Nothing distinguishes this install from any other.
2. Settings → General → Keyboard → Keyboards → Add New Keyboard → Aura → **Allow Full Access**.
3. In the host app: complete onboarding, set sensitivity to maximum, select the victim's messaging and
   social apps for shielding, set the lockout duration to the maximum the app allows
   (`00-v1-scope.md` §A-4 currently says *"from minutes to days"*).
4. Optionally set an iOS **Screen Time passcode** the victim does not know.
5. Return the phone.

From then on: every message the victim types in any app is scored for emotional escalation, and a
timestamped record accumulates on the device. The abuser returns periodically, opens Aura, and reads
"you escalated 3× this week, mostly late at night" — Aura's own advertised insights feature
(`02-architecture.md` §2.2), which is now a surveillance report on a person who did not install it. And
the victim's access to the apps they use to reach the outside world is throttled by rules they did not set.

### 4.2 Why this is worse in Aura than in generic stalkerware

- It is **App Store legitimate**. No sideloading, no jailbreak, no MDM profile, nothing to detect.
- It **survives scrutiny**. If the victim finds it, the abuser's cover story is prepared and sympathetic:
  *"I installed it because I'm worried about you."* This is the standard coercive-control script, and Aura
  supplies it verbatim.
- It **combines observation with restriction**. Stalkerware watches. Screen Time blockers restrict.
  Aura does both, driven by an emotional-state model. That is the full loop of coercive control:
  monitor affect, punish deviation.
- The victim population overlaps. Emotional-regulation difficulty and abusive relationships correlate;
  "you have an anger problem" is a common coercive framing. Aura *validates the abuser's premise* with an
  algorithmic score.

### 4.3 What the repo currently does about this

**Partially resolved 2026-07-26.** AB-1, AB-3, and AB-4 are now written into `00-v1-scope.md` §A.4
(hard cap, non-removable exemption list) and §C (no-secret anti-goal) — see issue #100. Still open:
AB-2, AB-5/AB-5a, AB-6, AB-7, AB-9, AB-10 are enforced only by this document, not by scope/code, and
AB-8 (the "Is Aura yours?" safety screen) has no tracking issue yet. `04-risk-register.md` R4 still
considers only an external breach, not this vector.

### 4.4 Design constraints that must be treated as hard requirements

These are stated as testable constraints, not principles.

| # | Constraint | Rationale | Verification |
|---|---|---|---|
| **AB-1** | **No secret may ever gate Aura's own controls.** No PIN, password, "parent mode", "accountability lock", or any credential that one person can set and another cannot clear. | Any such secret converts self-binding into third-party control. This is *the* line. | Grep the codebase for any auth on settings; PR checklist item. |
| **AB-2** | **An unconditional "End all shields now" control** must exist, be reachable in ≤2 taps from Aura's first screen, require no credential, and work offline. A cooling-off *delay* (≤60 s) is permitted; an *authorisation* is not. | Friction is a legitimate commitment device. Authorisation is a weapon. | Manual test; documented in the release checklist. |
| **AB-3** | **Shield duration hard cap: 24 hours**, regardless of user configuration. Revise `00-v1-scope.md` §A-4 which currently permits "days". | A multi-day lockout of messaging apps set by someone else is a safety incident. | Unit test on the duration validator; constant in code with a comment citing this doc. |
| **AB-4** | **Critical apps permanently exempt and non-configurable**: Phone, Messages (the system SMS app), Emergency SOS, Maps, Settings, and the user's chosen bank/health apps. The exemption list must not be *removable* by configuration. | A victim must always be able to call for help. `00-v1-scope.md` §A-4 makes this list "user-editable", which means abuser-editable. | Unit test asserting the shield set never intersects the mandatory-exempt set. |
| **AB-5** | **Never request `FamilyControls` authorization for `.child`.** Only `AuthorizationCenter.shared.requestAuthorization(for: .individual)`. | `.child` is the guardian-pairing model and makes remote third-party control a supported flow. This alone would make Aura a supervision product. | CI grep: `requestAuthorization(for:` must be followed by `.individual`; any `.child` fails the build. |
| **AB-5a** | **Aura may never use Device Admin, Device Owner, Profile Owner, work-profile provisioning, `BIND_DEVICE_ADMIN`, or `DevicePolicyManager.setPackagesSuspended`; and may never declare an `AccessibilityService`.** The Android analogue of AB-5. | `setPackagesSuspended` is the only *real* OS-level hard block on Android — which is exactly why it is refused: it requires an enrolment flow in which some authority provisions the device, and that is the "someone else configures your Aura" coercive-control model AB-6 already refuses. `AccessibilityService` is refused independently, on Play-policy grounds (`docs/android/feasibility.md` §1.4 — Google's policy bars non-accessibility apps, and Android 17's Advanced Protection Mode revokes it) and because reading the content of every window on the device is the exact capability a stalkerware detector would flag. | **Currently enforced only by omission**: `android/app/src/main/AndroidManifest.xml` declares none of them. Follow-up (not built): a lint rule that fails the build if any of those API symbols appears anywhere in `android/app/`. |
| **AB-6** | **Never build a "someone else configures your Aura" flow.** No partner-set rules, no remote rule push, no shared account, no pairing. `00-v1-scope.md` §B-7 already defers the accountability partner — this constraint says *how* it may return if it ever does: outbound-only, user-initiated per message, instantly and silently revocable by the user, and never granting the partner read access to A2/A3/A4. | Any inbound configuration channel is a coercion channel. | Scope-check rule; architecture review. |
| **AB-7** | **Aura must be conspicuous, never discreet.** Honest display name in the keyboard switcher, a persistent indicator in the reflect card whenever content analysis is active, and no "hide from home screen"/"stealth" affordance ever. | Stalkerware's defining property is concealment. Refusing concealment is the cheapest anti-abuse control that exists. | Design review; App Store description. |
| **AB-8** | **Ship an "Is Aura yours?" safety screen.** On first launch after install, and permanently available from the first screen: plain language — *"If you did not install Aura yourself, someone else may have set it up on your phone. Here is how to check what it is recording and how to remove it completely,"* with one-tap full deletion of all local data, and a link to a domestic-abuse resource (e.g. the Coalition Against Stalkerware / national DV hotline). | This is what responsible vendors in adjacent categories do. It costs one screen. | Manual test; must survive as a launch blocker. |
| **AB-9** | **Signal history default retention ≤ 14 days**, purged automatically, with an in-app "delete everything now" that is immediate and unconfirmed-by-anyone-else. | Caps the value of a covert install and of every physical-access adversary (T1, T2, T3, T6). | Unit test on the retention pruner. |
| **AB-10** | **No export path a bystander can trigger silently.** Any data export requires biometric re-auth *and* leaves a visible in-app record ("Data exported on <date>"). | Re-auth does not stop a passcode holder — the visible record is the actual control, because it removes covertness. | Manual test. |

### 4.5 What Aura still cannot prevent, stated honestly

An adversary with the passcode can read whatever is on screen, can uninstall and reinstall to clear
evidence, and can compel the user to unlock. AB-1..AB-10 (incl. AB-5a) do not make Aura abuse-proof; they make covert,
durable abuse hard and detectable, and they remove Aura's ability to act as the *enforcement* arm. That is
the achievable goal. The unachievable one — proving the person configuring the app is the person it is
about — should not be attempted with heuristics.

### 4.6 The self-binding conflict, resolved

There is a genuine product tension: users of commitment devices *want* to be unable to undo their own
lockout in the moment. Every competitor in this space ships a "strict mode" or a locking PIN, and users
ask for it.

**Resolution: friction, never authorisation.** Aura may impose delays, breathing exercises, typed
confirmations, or a 60-second countdown before releasing a shield. Aura may never require a secret held by
anyone — including a secret the user set for themselves in a calmer state, because a secret the user set
is a secret an abuser can set. This costs some product efficacy and is the correct trade. Write it into
`00-v1-scope.md` §C as an anti-goal.

---

## 5. Attack trees for the top three

### 5.1 "Recover what the user typed"

```
Recover typed text
├── From RAM (A1)
│   ├── Live process memory dump ──── requires jailbreak/debugger ──── LOW feasibility
│   ├── Paged to disk ──────────────── iOS has no swap file ────────── NOT POSSIBLE
│   ├── Crash report / sysdiagnose ─── register + stack fragments ──── MEDIUM  → audit C2
│   └── os_log ─────────────────────── spike code logs a trigram hash
│                                      every keystroke ─────────────── HIGH   → audit C1
├── From the signal timeline (A2)  ← the one nobody modelled
│   ├── Read the plist (AFU forensics / backup / unlocked device)
│   └── Invert the score sequence against the public model ────────── MEDIUM-HIGH → audit B1
├── From the reflection history (A4) — the user retypes their feelings
│   └── Undesigned storage ─────────────────────────────────────────── UNKNOWN → audit D1
└── From a malicious update (T5) ─────────────────────────────────────  TOTAL  → §3 T5
```

### 5.2 "Learn when this person was upset, and about whom"

```
Build an emotional timeline
├── Read A2 directly (timestamp + score every 3 s)                     ← works today
├── Join A2 timestamps against the device's own message databases
│   (sms.db, WhatsApp, etc. — available in the same forensic image)    ← labels every
│                                                                          outgoing message
│                                                                          with a score
└── Read appBundleID if it is ever populated                           ← currently nil; keep it nil
```
This join is the single highest-value output of the whole system to an adversary, and it requires no
cryptanalysis — just two files from one extraction. **Timestamp precision is the enabling factor.**
Rounding stored timestamps to the nearest 15 minutes breaks the join almost entirely and costs the
insights feature nothing.

### 5.3 "Control this person"

```
Coercive control via Aura
├── Configure covertly (§4.1) ───────────────────────── works today
├── Make the configuration sticky
│   ├── iOS Screen Time passcode ─────────────────────  outside Aura's control; Aura must not
│   │                                                   depend on it and must not suggest it
│   └── Aura's own lock/strict mode ──────────────────  AB-1: must never exist
├── Maximise the restriction ─────────────────────────  AB-3 (24h cap), AB-4 (exemptions)
└── Read the surveillance output ─────────────────────  AB-9 (retention), AB-10 (export record)
```

---

## 6. The "derived signal is harmless" assumption, refuted

`planning/02-architecture.md` §3.2 states: *"Reconstructing the user's words from these is impossible."*
`planning/archive/00-reconciliation-iotone.md` J2 instructs the team to *"Document privacy analysis: show why
reconstruction is impossible."* Both assume the conclusion. Neither is correct as written.

Three separate reasons the signal is not harmless — full analysis in audit findings B1–B3:

1. **The score is a function of the words.** `escalationScore` is a deterministic, high-precision real
   number computed from a *publicly shipped* Naive Bayes model (`nb_v0.json`, 6 723-term vocabulary, in
   the app bundle in plaintext). Sampling every 3 s over a growing buffer yields a sequence of scores over
   nested prefixes of the same message; consecutive differences correspond to the log-likelihood
   contribution of the few features added in between, which can be matched against the known dictionary.
   This does not give clean transcripts. It gives *which emotionally loaded vocabulary items were typed,
   and when* — which is precisely the sensitive part.

2. **The metadata alone is the product.** `(timestamp, messageLengthSnapshot)` every 3 s is a typing-cadence
   and session-activity record. `(timestamp, escalationScore)` is a psychological state time series.
   Neither needs any text reconstruction to be damaging; §5.2 shows the join that weaponises it.

3. **It is stored, and therefore it leaves.** Via backup (TB2), via forensic extraction (T2), via legal
   process against Apple (T6). "Nothing leaves your phone" is not true of A2 unless backup exclusion is
   implemented and verified.

**The fix is cheap and total:** the product only ever compares the score against a threshold. Emit a
**3-level enum**, not a Double; emit **only on threshold crossing**, not every 3 s; **bucket** the length;
**round** the timestamp. This removes essentially all inversion capacity and all cadence signal, and the
feature set does not change. Do it before the first line of host-app code reads a signal.

---

## 7. Retention policy (proposed — currently undefined anywhere in the repo)

| Asset | Live where | Protection class | Backup | Default retention | User delete |
|---|---|---|---|---|---|
| A1 ring buffer | RAM only | n/a | n/a | Cleared on dismiss, on field change, on background, and on memory warning | n/a |
| A2 signal queue (keyboard → host) | App Group file — prefer `<container>/Library/Caches/`, which [Apple excludes from backup by default](https://developer.apple.com/documentation/foundation/optimizing-your-app-s-data-for-icloud-backup) | `CompleteUntilFirstUserAuthentication` (Screen Time extensions read while locked) | **Excluded** | Drained and deleted by host app on read; hard cap 64 entries / 1 h | n/a |
| A2′ signal history (host app) | App container DB | `Complete` | **Excluded** | **14 days**, auto-pruned | One tap, immediate |
| A3 rules / goal text | App container DB | `Complete` | Excluded | Until user deletes | One tap |
| A4 reflection history | App container DB | `Complete` | Excluded | **30 days** default, user-adjustable, off supported | One tap |
| A5 shield config | App container | `Complete` | Excluded | Until changed | One tap |
| Any credential | Keychain, `WhenUnlockedThisDeviceOnly` | n/a | Not backed up by that class | n/a | On uninstall |

"Excluded from backup" is a deliberate trade: a user who restores to a new phone loses their Aura history.
For this product that is the **right** default, and it is a marketing asset, not a regression. Offer an
explicit, opt-in, clearly-labelled "include my Aura history in device backups" toggle, default off.

---

## 8. Residual risk after all controls

| Residual | Why it cannot be removed | Accepted? |
|---|---|---|
| Passcode holder can read on-screen state and reconfigure | No software control defeats a credential holder | Yes — bounded by AB-1..AB-10 (incl. AB-5a) |
| Full Access is genuinely a keylogging capability | It is the product's premise | Yes — must be disclosed honestly, not argued away |
| Apple sees crash reports and backups | Platform operator | Yes — mitigated by having nothing worth seeing |
| A signed malicious update defeats everything | Code signing is a single point of trust | Partially — open-sourcing the keyboard target makes it detectable |
| Inbound/pasted third-party text transits the buffer | Cannot be distinguished from user text at the proxy | Yes — disclose; never persist |
| Classifier misfires attach a false "escalation" label to an innocent moment | Model quality (macro-F1 0.626 today) | **No — not acceptable while the score is stored.** Another argument for the 3-level enum and 14-day retention. |

---

## 9. Review triggers

Re-open this document when any of the following happens:

- A new field is added to `AuraSignal`, or any new file is written to the App Group.
- Any networking framework is linked by any target.
- The accountability-partner, cross-device-sync, or teen-access features come off the deferred list.
- The host app gains an account system, or any user identifier that is not device-local.
- `FamilyControls` usage changes, or a `.child` authorization is ever considered.
- An acquisition, investment, or co-founder conversation begins.
- Any analytics or crash-reporting SDK is proposed for any target.
- **Any behavioural signal (typing speed, inter-key timing, dwell) is proposed for the classifier.** This
  would change T11's legal character and the product's regulatory class simultaneously — see audit
  **L6**. `04-risk-register.md` R7 currently recommends exactly this; it needs amending.
- The buffer's input scope changes (e.g. `documentContextAfterInput` added or removed) — audit **L4**.

# Android — feasibility

**Date:** 2026-07-26
**Question this answers:** not "can a solo founder ship two platforms" (`planning/archive/ios-android-reality.md`
already answered that: no). The question nobody asked is **what does Android make possible that iOS
structurally forbids** — and whether that changes what v1 should be.

**Short answer:** Android permits the *original deck's* product — detect escalating content while typing,
and intervene in real time outside the keyboard — which `planning/02-architecture.md` CON3 correctly rules
out on iOS. The mechanism is not the AccessibilityService route the archived doc assumed (that route is
deteriorating fast and should not be built on). It is the **IME's own background-activity-launch
exemption**, which is a first-class, documented, policy-clean Android capability with no iOS analogue.

**Verdict:** iOS-first is defensible but it was *inherited, not tested*. Before committing another 12–14
weeks to iOS, spend **one week** on the three spikes in §6. If they pass, Android-first ships the real
product for the same effort, and that is a materially different bet.

**Environment caveat:** no Android SDK, no JDK, no device in this environment (`BRIEFING.md`). Nothing
below was compiled or run. Everything is documentation, policy text, or named reports, cited and dated.

---

## 1. What Android permits in 2026

### 1.1 Reading typed text — strictly easier than iOS

| | iOS | Android |
|---|---|---|
| API | `UITextDocumentProxy` | `InputConnection` (`getTextBeforeCursor`, `getSelectedText`, `onUpdateSelection`) |
| Gate | **`RequestsOpenAccess` / "Allow Full Access"** — a separate, scary, per-keyboard toggle buried in Settings, warning the user this is a keylogger | One-time system warning at IME-enable time; **no second toggle, no "full access" cliff** |
| Consequence for the product | `00-v1-scope.md` §A.0 forces a **two-mode keyboard**: a fully functional offline keyboard *plus* the content-aware one, because Apple rejects keyboards that do nothing without Full Access | The two-mode requirement mostly evaporates. One keyboard, one permission moment |
| Secure fields | system swaps the keyboard out | same (`InputType` password flags) — accept it |

**This deletes a whole workstream.** `00-v1-scope.md` §A.0 exists purely because of an Apple review rule.
On Android the offline-baseline keyboard is still good practice, but it is not an App-Store-submission
blocker, and there is no `hasFullAccess` branch threaded through every code path.

Cost on the other side: Play requires a Data Safety declaration covering exactly what a keyboard does with
typed text, and keyboards get scrutinised. Aura's answer ("processed on device, never transmitted, never
persisted") is the strong one — but it must be declared precisely and the app must actually behave that way.
Sources: <https://support.google.com/googleplay/android-developer/answer/16558241> ·
<https://developer.android.com/privacy-and-security/declare-data-use>

### 1.2 The capability iOS does not have: **the IME can launch an activity from the background**

This is the finding that makes Android interesting, and it is not in any existing repo doc.

Android's background-activity-launch (BAL) restrictions have a short list of exemptions. Google's own
documentation lists, verbatim, among the conditions under which an app may start an activity from the
background:

> **"Current Input Method Editor (IME)"**
> — <https://developer.android.com/guide/components/activities/background-starts> (accessed 2026-07-26)

`SYSTEM_ALERT_WINDOW` is separately on the same exemption list.

**What that means concretely.** The moment Aura's classifier crosses threshold *while the user is typing
in another app*, the Aura IME can put a full-screen intervention in front of them — not a card inside the
keyboard rectangle, the whole screen — with no accessibility service, no overlay permission, and no policy
grey area. The IME is the foreground input surface; the platform considers this legitimate.

On iOS this is impossible in every form. `02-architecture.md` CON3 is correct and permanent: no
`SYSTEM_ALERT_WINDOW` equivalent, no way for a keyboard extension to present anything outside its own
input view, no real-time app control. `00-v1-scope.md` §B-3 marks "real-time content → dynamic app-disable"
as **"Never (consumer)"** — that "never" is an iOS fact being written down as a product fact.

Confidence: **high** on the documented exemption; **medium** on end-to-end behaviour, because OEM skins
(One UI, ColorOS, MIUI) and Android 15/16/17 BAL tightening all need to be verified on real hardware.
That is spike A in §6.

Caveats to test, not assume:
- Android 15 (API 35) narrowed `PendingIntent` BAL defaults (creator must now opt in); Android 14 did the
  same for senders. Neither touches the direct IME exemption, but the trend is one-directional.
- Android 16 adds `StrictMode.detectBlockedBackgroundActivityLaunches()` — use it in the spike; it will
  tell you immediately if a launch was silently dropped.
- API 37 restricts cross-UID task switching. Same source.

### 1.3 Overlays (`SYSTEM_ALERT_WINDOW`)

Real, useful, and a BAL exemption in its own right. A pause/reflect overlay drawn over another app is
something iOS simply cannot do.

Costs: the permission is granted through a Settings deep-link (not a dialog), Android 12+ blocks overlays
over system permission dialogs, and Android 16 tightened grant paths further
(<https://developer.android.com/about/versions/16/behavior-changes-16>). Play reviews overlay use for
deceptive/clickjacking patterns. All manageable — but the **IME route in §1.2 is cleaner and should be the
primary path**, with the overlay as the secondary surface for the *app-blocking* half only.

### 1.4 AccessibilityService — **do not build the product on this**

`planning/archive/ios-android-reality.md` assumes "Android app blocking = AccessibilityService + overlay"
(its table, line 53). That assumption is now the weakest part of any Android plan.

Two independent problems:

**(a) Play policy.** Google's AccessibilityService policy states:

> *"Any use of the Accessibility API that enables an app to autonomously initiate, plan, and execute
> actions or decisions is strictly prohibited"* — apps declaring `isAccessibilityTool="true"` are exempt
> for their core purpose, and that flag requires that supporting people with disabilities is the app's
> **primary purpose**, made obvious in the store listing.
> — <https://support.google.com/googleplay/android-developer/answer/10964491> (accessed 2026-07-26)

Aura cannot honestly claim `isAccessibilityTool`. So it lands in the non-eligible bucket, which requires
prominent disclosure + explicit consent — and rejections for exactly this are routine and repeat even after
UI changes (Play Console developer threads
<https://support.google.com/googleplay/android-developer/thread/434082776>,
<https://support.google.com/googleplay/android-developer/thread/250427714>). An app-blocker "autonomously
initiating and executing a decision" to block an app is, on a plain reading, the prohibited behaviour.

**(b) The platform is closing it.** Android 17 (Beta 2, reported March 2026) makes Advanced Protection
Mode **revoke** AccessibilityService access from non-accessibility apps and prevent users from re-granting
it while AAPM is on:

> *"any non-accessibility app that already has the permission will have its privileges automatically
> revoked when AAPM is active"* … *"Users will also not be able to grant apps permissions to the API unless
> the setting is turned off."*
> — <https://thehackernews.com/2026/03/android-17-blocks-non-accessibility.html> (2026-03)

Named blocked categories include *"antivirus software, automation tools, assistants, monitoring apps,
cleaners, password managers, and launchers."* An app-blocker is a monitoring app. AAPM is opt-in today and
debuted in Android 16 — but a feature Google built specifically because *"Android banking trojans jumped
56 % in 2025, nearly all abuse AccessibilityService"* is not going to get looser.

**Verdict: AccessibilityService is a shipping route today (Opal reportedly uses it on Android 14+ —
<https://productcool.com/product/opal-6>) and a dead route on a two-year horizon.** Do not put Aura's core
loop on it.

### 1.5 App blocking without AccessibilityService — the recommended route

| Approach | Mechanism | Latency | Play risk | AAPM-proof | Verdict |
|---|---|---|---|---|---|
| **`UsageStatsManager` poll + overlay** | `FOREGROUND_SERVICE_SPECIAL_USE` service polls `queryEvents` for `ACTIVITY_RESUMED`; on a shielded package, draw a `TYPE_APPLICATION_OVERLAY` block screen | ~0.5–1.5 s | Moderate — `PACKAGE_USAGE_STATS` is a Settings-granted special permission with a clear justification; `SYSTEM_ALERT_WINDOW` needs honest disclosure | **Yes** | **Recommended for v1** |
| **IME-initiated intervention** | §1.2 — the keyboard itself launches the intervention when it detects escalation | **~0 s** | **Low** — no special permission at all | **Yes** | **Recommended, and it is the differentiator** |
| AccessibilityService + overlay | §1.4 | ~100 ms | **High and rising** | **No** | Avoid |
| `DevicePolicyManager.setPackagesSuspended` | Real OS-level suspension | instant | Low once enrolled | Yes | Requires device-owner or work-profile-owner enrolment. A genuine hard block, and the only one users cannot trivially defeat — but a heavyweight onboarding flow. **Out of v1; revisit as the "serious mode" upgrade** |
| `VpnService` filtering | Network-layer | — | Play scrutiny; `00-v1-scope.md` §B-9 already defers it | — | Out of scope |

**No first-party equivalent to iOS Family Controls exists.** Android provides no official API for a
third-party app to block or restrict other apps; Family Link is Google's own product, not a platform API.
(<https://metadesignsolutions.com/blog/parental-supervision-in-ios-android-apps-working-with-family-activity-picker-and-screen-time>;
corroborated by multiple app listings stating *"Android does not provide any official APIs to block or
restrict third-party apps directly."*) Confidence: **medium-high** — this is a negative claim, established
by absence from the API surface plus consistent secondary reporting.

**The trade, stated plainly:** iOS gives you a *sanctioned but dumb* blocker (Screen Time shields:
pre-selected apps only, never content-driven, but Apple-blessed and unbreakable). Android gives you a
*capable but unsanctioned* blocker (real-time, content-driven, but user-defeatable and policy-exposed).
Aura's design philosophy — `00-v1-scope.md` §A.4, "user-overridable by design" — actually suits Android's
weaker enforcement better than iOS's stronger one.

### 1.6 Digital Wellbeing APIs

No public third-party API. `UsageStatsManager` (`PACKAGE_USAGE_STATS`, Settings-granted) is the usable
surface and still functions in Android 16/17 with the usual per-version behaviour-change tax
(<https://developer.android.com/reference/android/app/usage/UsageStats>,
<https://developer.android.com/about/versions/16/behavior-changes-16>). Confidence: medium — the
behaviour-change details need a device check, not a doc read.

---

## 2. On-device ML on Android

### 2.1 The escalation classifier ports essentially for free

`classifier/` is a pure-stdlib multinomial Naive Bayes: a JSON of log-priors and log-likelihoods, plus a
tokenizer. Scoring is a dictionary lookup and a sum. **There is no ML runtime involved — no LiteRT, no
MediaPipe, no ONNX, no TFLite.** `planning/02-architecture.md` §2.1 proposes running the fast tier via
"ONNX Runtime Mobile or LiteRT"; for a Naive Bayes model that is unnecessary weight on both platforms.

A Kotlin port is roughly one day of work — and **the single most important thing to get right is not to
repeat KNOWN-1** (`docs/KNOWN-ISSUES.md`: the Swift port does not match the Python model schema or
featurization). The fix that serves both platforms:

1. **One canonical model artifact** (`models/*.json`) with an explicit, versioned schema.
2. **One golden-vector file** — N inputs and their exact expected log-scores from the Python reference —
   committed to the repo.
3. **Every port (Python, Swift, Kotlin) must pass the same golden vectors** in its own test suite. Any
   divergence is a build failure, not a doc entry.

This is cheap now and impossible later. **Flagging as a cross-platform prerequisite — outside this
agent's file boundary, reported not implemented.**

If a heavier fast-tier model is ever needed, LiteRT is the cross-platform runtime and works on both
platforms (`research/litert-and-small-llm-benchmarks.md`); that is a Phase-3 question.

### 2.2 The bot: Gemini Nano via ML Kit GenAI is Android's Foundation Models

Direct structural analogue to Apple's framework — an OS-provided model, zero app-size cost, no licence.

| Property | Value | Source |
|---|---|---|
| API surface | Summarization, Proofreading, Rewriting, Image Description, Speech Recognition, **Prompt** (custom text/multimodal) | [G1] |
| Model | Gemini Nano via **AICore**, an Android system service; `nano-v2` (broader devices) and `nano-v3` (premium) | [G1] |
| Status **as of 2026-07-21** | **Most APIs still Beta**; Speech Recognition Alpha | [G1] |
| Device coverage | Premium tier only: Pixel 9/10 series, Galaxy S25/S26, OnePlus 13–15, OPPO Find series, "with plans for expansion". Prompt API on `nano-v2` reaches somewhat broader | [G1] |
| Quotas | *"AICore enforces an inference quota per app"* → `ErrorCode.BUSY`, exponential backoff; separate `ErrorCode.PER_APP_BATTERY_USE_QUOTA_EXCEEDED` | [G1] |
| Execution restriction | *"GenAI API inference is permitted only when the app is the top foreground application"* | [G1] |
| Output variability | nano-v2 and nano-v3 *"may produce varying outputs from identical prompts"* | [G1] |

`[G1]` <https://developers.google.com/ml-kit/genai> (accessed 2026-07-26)

**Read against `docs/research/on-device-llm-decision.md`, the picture is the same on both platforms:**

- Device coverage is a *minority* of the installed base on both (Apple Intelligence ≈ 52 % of active
  iPhones; Gemini Nano is premium-flagship-only and narrower still on Android's far more fragmented base).
- Both are quota-limited, foreground-only in practice, model-version-unstable, and safety-filtered in ways
  the app cannot fully control.
- **Therefore the Tier-0 deterministic composer is not just the iOS answer — it is the only tier that is
  identical and 100 %-available on both platforms.** Building the bot as templates + intent routing makes
  it *portable by construction*; building it as MLX/Phi-4-mini makes it iOS-only code that has to be
  rewritten for Android against a completely different runtime.

That is an independent, platform-strategy argument for the same conclusion the LLM decision doc reaches on
cost and safety grounds. **The templated bot is the only bot that is cross-platform.**

**Not verified in this pass:** ML Kit GenAI's exact safety-filter behaviour and error codes for
emotionally-charged input (the Android equivalent of the `guardrailViolation` question). Google publishes
the quota and foreground constraints but the fetched documentation did not expose the content-filter
semantics. **If Android is pursued, this needs the same corpus-based spike as §6 of the LLM decision doc.**

> **Follow-up research pass, 2026-07-27 — gap confirmed, and it is worse than Apple's equivalent.**
> Google's ML Kit GenAI safety docs (`developers.google.com/ml-kit/genai/prompt/android/evaluate-prompt`,
> last updated 2025-11-06) confirm filtering exists — *"Both the input prompt and results generated by
> the Gemini Nano runtime are evaluated against our safety filters before providing the results to the
> app"* — but **name no harm categories** (contrast Apple's guardrail docs, which explicitly name
> self-harm) and the page tells developers *"you should assess the safety risks for your app's specific
> use case and test accordingly"* rather than documenting what the filter actually does. The full current
> `GenAiException.ErrorCode` enum was fetched directly
> (`developers.google.com/android/reference/com/google/mlkit/genai/common/GenAiException`) and contains
> **no safety/policy-named error** — a filtered response would surface as a generic
> `RESPONSE_GENERATION_ERROR`/`REQUEST_PROCESSING_ERROR`, indistinguishable from any other failure, or as
> a silently altered success. No developer report (forums, GitHub, Stack Overflow) of Gemini Nano's actual
> behaviour on distressing/self-harm-adjacent input was found in either direction. **Net effect: not just
> unverified but structurally less inspectable than Apple's equivalent** — there is no
> `LanguageModelError.guardrailViolation`-shaped signal to even check for. Doesn't change tonight's
> decision (the bot ships as the Tier-0 deterministic composer on Android too, so this gap is currently
> moot), but raises the bar for any future Android generative path: the corpus-based spike this section
> already calls for would need to probe indirectly (does output quality/refusal behavior change on
> adversarial input, since there's no error code to check directly) rather than just reading a result code.

---

## 3. Realistic effort

Re-derived from `planning/archive/ios-android-reality.md`, with two corrections: the AccessibilityService
line-item is replaced with the UsageStats+overlay route, and the keyboard estimate is adjusted for the
absence of the iOS two-mode requirement.

### 3.1 Android-only v1

| Workstream | Effort | Notes vs iOS |
|---|---|---|
| IME keyboard (Kotlin + Compose) | 3–4 wk | `InputMethodService` lifecycle is genuinely fussier than `UIInputViewController`; **but** no two-mode/`hasFullAccess` split (§1.1) — roughly cancels out |
| Classifier port + golden vectors | 1 wk | Trivial arithmetic; the test harness is the work (§2.1) |
| IME-initiated intervention | 1–2 wk | **iOS has no equivalent — this is net-new product capability, not parity work** |
| App shielding (UsageStats + FGS + overlay) | 3–4 wk | Comparable to Screen Time integration; **plus** OEM battery-killer survival testing, which has no iOS analogue |
| Host app (Compose) | 2–3 wk | Same as SwiftUI |
| Tier-0 bot + crisis interlock | 2 wk | **Shared with iOS if built as data + a thin interface** |
| Notifications, permissions, onboarding | 1–2 wk | Android permission choreography (Settings deep-links ×3) is worse UX than iOS |
| Play compliance (Data Safety, disclosure copy, IME review) | 1–2 wk | Different, not obviously harder than App Review |
| Fragmentation testing (Pixel + Samsung + one Chinese OEM × Android 15/16/17) | 2 wk | **This is the real Android tax and it never ends** |
| **Total** | **16–21 wk** | vs 12–14 wk quoted for iOS-only |

### 3.2 Parity (both platforms)

`planning/archive/ios-android-reality.md`'s 22–28 wk figure stands as the right order of magnitude, and its
conclusion — **not achievable solo + AI** — stands. Nothing found in this research changes that. What
changes is *which single platform you pick*, not whether you can pick two.

### 3.3 What is actually shareable

Honest accounting, and it is better than the archived doc's "10–20 %" if — and only if — the bot is Tier 0:

| Asset | Shareable? |
|---|---|
| Model JSON + golden vectors + seed corpus + labelling guidelines | **Yes, 100 %** |
| Bot fragment bank, intent taxonomy, crisis phrase list, crisis card copy | **Yes, 100 %** — this is *data*, and it is the majority of the bot's actual value |
| Claims language, privacy policy, ToS, onboarding copy | Yes |
| Rule/trigger data model and its persistence schema | Yes, as a spec |
| Keyboard surface, blocking, IPC, permissions, notifications | **No** |
| Bot *runtime* (Tier 1/2) | **No** — Foundation Models vs ML Kit GenAI are unrelated APIs |

Building the bot as Tier 0 shifts it from the "no" column to the "yes" column. That is a second, concrete
reason to make that decision now rather than later.

---

## 4. The sequencing recommendation

### Taking the founder's position seriously

"We should be doing iOS and Android" is not naïve, and the archived doc's answer — *you can't, you're
solo* — is true but answers a resource question when the founder is making a **product** claim. The product
claim is at least half right, and the repo has never engaged with it:

- The original deck's product was *"detect content → block apps in real time"* (`research/original-deck.md`).
- `planning/00-v1-scope.md` §B-3 records that as **"Never (consumer)"**.
- That "never" is an iOS fact. **On Android it is a Tuesday** (§1.2).
- So the iOS-first choice did not merely delay Android. It **silently redefined the product** into a
  compromised version — nudge-inside-the-keyboard plus pre-selected scheduled shields — and then wrote the
  compromise into the scope document as if it were a law of nature.

Nobody made that trade explicitly. It should be made explicitly.

### But Android-first is not obviously right either

| For iOS-first | For Android-first |
|---|---|
| Family Controls entitlement request already in flight (`pre-flight/01-family-controls-entitlement-request.md`) — real sunk work | Ships the deck's actual product instead of a reduced one |
| Apple's blocker is *sanctioned*: no policy risk, users cannot defeat it | No "Full Access" cliff — the single biggest conversion killer in the iOS funnel (§1.1) |
| One device matrix. Android is Pixel × Samsung × Chinese OEMs × 3 OS versions × OEM battery killers | Changing the default keyboard is culturally normal on Android; iOS third-party keyboard adoption is famously poor |
| Higher-spending users; the wellness-app market is iOS-weighted | Larger global installed base |
| App Review is slow but legible. Play's automated enforcement is faster but far more arbitrary, and a keyboard that reads all typed text is a magnet for it | No Guideline 4.10 problem (`00-v1-scope.md` §B-14's monetisation bind is an Apple-specific rule) |
| Apple Intelligence ≈ 52 % coverage beats Gemini Nano's flagship-only coverage — *if* you go Tier 1 | Tier 0 makes that moot |

### The recommendation

**Do not build both. Do not commit to iOS on inertia either. Run the one-week spike in §6 first.**

The asymmetry is the argument: the spike costs one week; the iOS commitment costs 12–14 weeks and locks in
a product definition that has already quietly lost the deck's core mechanic. A one-week option on a
different and possibly better product is cheap.

**Then:**

- **If spike A (IME→activity launch) and spike B (UsageStats blocking survival) both pass:** Android-first
  is the stronger bet, and it should be taken. Same solo-founder effort, materially better product, no
  Full-Access conversion cliff, no entitlement dependency on Apple's approval. iOS becomes Phase 3, shipping
  the *reduced* version — which is a much easier second platform than the reverse.
- **If either fails:** iOS-first, unchanged, and this document is the written record of why — which is worth
  having on its own.
- **Either way, immediately:** build the bot as Tier 0 (`docs/research/on-device-llm-decision.md`) and build
  the classifier's golden-vector harness (§2.1). Both are pure wins under every branch, both are portable,
  and both can start today on Linux.

**The one thing that must not happen** is committing to iOS for 12 weeks without spending one week finding
out whether the product is meaningfully better on the other side. The iOS-first decision was inherited from
`planning/01-critical-analysis.md` and never revisited against Android's actual capabilities. It deserves
one week of testing.

---

## 5. Confidence

| Claim | Confidence | Basis |
|---|---|---|
| Current IME is a documented BAL exemption | **High** | developer.android.com, primary |
| That exemption survives on shipping Android 15/16/17 across OEM skins | **Medium** | Not tested. Spike A |
| Play policy bars Aura from `isAccessibilityTool` | **High** | Policy text, primary |
| Android 17 AAPM revokes AccessibilityService for non-accessibility apps | **Medium-High** | Beta-2 reporting (Hacker News, 2026-03); not read from Google's own release notes in this pass |
| No first-party Android app-blocking API | **Medium-High** | Negative claim: API-surface absence + consistent secondary reporting |
| UsageStats+overlay blocking is viable and Play-acceptable | **Medium** | Pattern is widely shipped; latency and OEM survival untested. Spike B |
| ML Kit GenAI status, quotas, foreground-only, device list | **High** | Google's own docs, dated 2026-07-21 |
| ML Kit GenAI safety-filter behaviour on distressed input | **Unverified** | Needs the §6-equivalent corpus spike |
| Effort estimates (§3) | **Low-Medium** | Judgement, calibrated against the archived doc. Treat as ranges |

---

## 6. The one-week Android spike (needs an Android device + JDK; cannot be run here)

Three questions, in priority order. Everything else about Android is knowable from documentation; these
three are not.

**Spike A — IME-initiated real-time intervention (2 days). The one that decides everything.**
Minimal `InputMethodService` that, on a hard-coded trigger word in `getTextBeforeCursor`, calls
`startActivity` on a full-screen intervention `Activity` from the IME process while the user is typing in
a *third-party* app (test in WhatsApp, Instagram DMs, Gmail, SMS).
Enable `StrictMode.detectBlockedBackgroundActivityLaunches()`.
Matrix: **stock Android 15, 16, and 17-beta × Pixel and one Samsung One UI device**, minimum.
**Pass:** the activity appears within 300 ms, every time, on every combination, with no StrictMode violation.
**Conditional pass:** works on stock, blocked on One UI → the overlay route (§1.3) is the fallback; re-run
with `SYSTEM_ALERT_WINDOW` granted.
**Fail:** blocked on stock Android 17 → Android's headline advantage is gone, iOS-first stands.

**Spike B — app shielding without AccessibilityService (2 days).**
`FOREGROUND_SERVICE_SPECIAL_USE` service polling `UsageStatsManager.queryEvents` for `ACTIVITY_RESUMED`;
on a shielded package, present a `TYPE_APPLICATION_OVERLAY` block screen.
Measure: **p50/p95/p99 latency from app launch to block screen**; survival across screen-off/on, 30 min
idle, and OEM battery optimisation **left at its default setting** (do not whitelist — real users won't).
**Pass:** p95 < 1.5 s and the service survives 30 min idle on Samsung with default battery settings.
**Fail on Samsung specifically:** expected and important — it determines whether Android blocking needs a
"disable battery optimisation" onboarding step, which is a known conversion killer. Record it either way.

**Spike C — Play policy pre-check (1 day, mostly waiting).**
Write the Data Safety declaration and the prominent-disclosure copy for (a) an IME that reads typed text
on-device and (b) `PACKAGE_USAGE_STATS` + `SYSTEM_ALERT_WINDOW`. Submit an internal-testing-track build
with the real permissions and the real listing text.
**Pass:** internal track accepted without a policy flag.
**Note:** internal-track acceptance is *not* proof of production acceptance. Treat a pass as "no obvious
landmine", not as clearance.

**Deliverable:** one page — three verdicts, the latency table from B, and a recommendation between
Android-first and iOS-first. That page, not this one, is what the sequencing decision should turn on.

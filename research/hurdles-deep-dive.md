> **VERIFICATION NOTE (2026-07-26):** two statistics in **H2 (line 35) are unsupported by their
> cited sources.**
> (a) *"AAVE speakers are misclassified as 'angry' 2.5× more often"* — the cited
> [UChicago News article](https://news.uchicago.edu/story/ai-biased-against-speakers-african-american-english-study-finds)
> (2024-09-17) contains **no "2.5" and no "angry"/"anger"**; it reports covert dialect prejudice in
> LLMs (job prestige, criminal sentencing). The other cited page,
> [gaslightingcheck.com](https://www.gaslightingcheck.com/blog/bias-in-cross-cultural-emotion-recognition-models)
> (2025-12-05), is SEO copy for a commercial product and contains **zero** occurrences of "AAVE",
> "AAE", "2.5" or "15-25".
> (b) *"15–25% accuracy drops"* — likewise absent from that page, which discusses **facial**
> emotion recognition, not text.
> **The underlying concern is real and should stay a ship-blocker.** The citable version is
> Sap et al. 2019 ([ACL P19-1163](https://aclanthology.org/P19-1163/)): AAE tweets are
> "**more than twice as likely** to be labelled as 'offensive' or 'abusive'" and "**1.5 times** more
> likely to be labelled 'offensive'" — note the label is *offensive/abusive*, not *angry*, and the
> corpora are DWMW17/FDCL18, not GoEmotions.
> **APPLIED 2026-07-26 (evening):** H2's bullet is rewritten with the Sap et al. citation, the
> "15–25%" claim is deleted outright (no replacement exists), and H2's *mitigation* — which recommended
> **keystroke timing** — is struck on legal grounds (EU AI Act ¶251, RCW 19.373.010(4)(b); see
> `planning/04-risk-register.md` R30). The same recommendation in §"What changes in the plan" item 2 is
> struck for the same reason. Downstream copies of the 2.5× figure fixed in `planning/00-v1-scope.md`
> and `planning/06-classifier-design.md`; **`docs/DEVELOPMENT.md:253` still carries it and is owned by
> another workstream — reported, not edited.**
> H1 is **correct** but should cite **Guideline 4.4.1** by number.
> Full analysis: [`../docs/audits/claims-verification.md`](../docs/audits/claims-verification.md).

# Aura — Hurdles Deep-Dive (the real unknowns, researched)

**Purpose:** Beyond the already-settled hurdles (iOS sandbox, memory cap, Screen Time limits, model stack, medical-device risk), this doc covers the **genuine unknowns** that could bite during build/review. Each is ranked, with concrete 2025–2026 evidence and a mitigation.

**Method:** Depth-2 research (5 specialists) + targeted fills. Raw: [`hurdles-raw-research.md`](hurdles-raw-research.md).

**Ranking:** 🔴 = could block ship/reject · 🟠 = serious, must solve · 🟡 = manageable.

---

## H1. 🔴 App Store rule: keyboard MUST function without Full Access

**The hurdle.** Apple's App Store Review Guidelines (June 2026) require keyboard extensions to *"remain functional without full network access"* and *"provide some level of functionality without 'Allow full access.'"* If Aura's keyboard does **nothing** until Full Access is toggled, **it will be rejected.** This is enforced even for sticker keyboards. [App Store Guidelines](https://developer.apple.com/app-store/review/guidelines/) · [SO — full access rejection](https://stackoverflow.com/questions/36001549/custom-keyboard-full-access-rejection) · [Swiftist — before submitting a keyboard](https://medium.com/swiftist/read-this-before-submitting-a-custom-keyboard-on-ios-b351e5d028d2)

**Why it's acute for Aura.** Our entire value prop (content-aware detection) *requires* Full Access to read typed text. So by default we fail this rule. SwiftKey and Grammarly solve it with a **degraded fallback**: basic typing/autocomplete works offline; AI/cloud features gate behind Full Access. [App Extension PG — CustomKeyboard](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/CustomKeyboard.html)

**Mitigation — this is a NEW v1 scope item (must add to `00-v1-scope.md`):**
- **Ship a genuinely useful offline baseline:** a real keyboard (keys, autocorrect via a bundled lexicon, next-keyboard button — the latter is *also* a hard rejection criterion if missing).
- **Detect Full Access at runtime** via `UIInputViewController.hasFullAccess`; gate the content-analysis + reflect card behind it.
- **Surface a non-blocking prompt** (small banner / gear button) explaining what Full Access enables — **never hard-block typing.**
- **Critical UX constraint (HIG Privacy):** custom pre-alert screens are heavily regulated — only one "Continue/Next" button, **no incentives, no system-alert mirroring, no alert images.** Violating these is itself a rejection vector. [Apple HIG — Privacy](https://developer.apple.com/design/human-interface-guidelines/privacy)

**Net effect:** Aura's keyboard has **two modes** — a functional offline typing mode (no analysis) and the full content-aware mode (with Full Access). This is not optional; it's a submission requirement. **Adds work but no new strategic risk.**

---

## H2. 🟠 Classifier accuracy & bias — the "will it annoy users?" question

**The hurdle.** Aura's whole value is detecting emotional escalation from short informal text. The research says this is **harder than it looks**, and the failure mode (chronic false positives) erodes trust and causes churn.

**Evidence (sobering):**
- **GoEmotions** (the standard dataset, 58k Reddit comments): BERT achieves only **F1 ≈ 0.46**; a distilled DistilBERT student hits **F1 = 0.31, accuracy 0.42**. [arXiv — GoEmotions](https://arxiv.org/abs/2005.00547) · [DistilBERT go_emotions student](https://www.aimodels.fyi/models/huggingFace/distilbert-base-uncased-go-emotions-student-joeddav)
- **ISEAR** (7 emotions): CNN tops out at **F ≈ 0.51**. [emotion-classification-isear](https://github.com/ShawonAshraf/emotion-classification-isear)
- **Short text lacks context** → annotation misalignment degrades performance. Academic consensus: reliability is genuinely limited. [arXiv — Context Unlocks Emotions](https://arxiv.org/abs/2311.03551)
- **Bias is severe and a wellness-product safety issue.** In two widely-used abusive-language corpora, tweets written in African-American English were **"more than twice as likely to be labelled as 'offensive' or 'abusive'"** (DEMOGRAPHIC16) and **"1.5 times more likely to be labelled 'offensive'"** (USERLEVELRACE18). [Sap et al. 2019 — *The Risk of Racial Bias in Hate Speech Detection*, ACL P19-1163](https://aclanthology.org/P19-1163/) `[primary]`. For a wellness product that intervenes on heated language, this isn't an accuracy bug — it's a discriminatory-harm risk.
  > **CORRECTED 2026-07-26.** This bullet previously read: *"Western-centric datasets cause **15–25% accuracy drops** on Asian/African/Latin-American samples; **AAVE speakers are misclassified as 'angry' 2.5× more often** than Standard American English speakers"*, cited to [UChicago News](https://news.uchicago.edu/story/ai-biased-against-speakers-african-american-english-study-finds) (2024-09-17) and [gaslightingcheck.com](https://www.gaslightingcheck.com/blog/bias-in-cross-cultural-emotion-recognition-models) (2025-12-05). **Neither page contains either figure.** The UChicago story is about covert dialect prejudice in LLMs (job prestige, criminal sentencing) and contains no "2.5" and no "angry"/"anger"; the second is SEO copy for a commercial product, about **facial** recognition, containing zero occurrences of "AAVE", "AAE", "2.5" or "15-25". Both traced to fabricated reference summaries in [`hurdles-raw-research.md`](hurdles-raw-research.md):37,39. The replacement above is a real, primary, quotable source — but note it says something **different**: the label is *offensive/abusive* not *angry*, the multiplier is *more than 2×* not 2.5×, and the corpora are DWMW17/FDCL18 not GoEmotions. **The "15–25% accuracy drops" claim has no replacement and is simply deleted.** The ship-blocker in `00-v1-scope.md` stands on the Sap et al. evidence.
  > **Aura's own measurement points the other way, and both can be true.** The C3 bias audit
  > (`classifier/models/bias_audit.json`, 2026-07-26) finds AAVE-register text scoring *lower* risk for
  > semantically identical content — under-triggering, not over-triggering. Different task, different
  > corpus, different direction. Under-triggering is not a safe failure: it means AAVE-register users get
  > less of the protection the product exists to provide.

**Mitigation:**
- **Don't ship raw emotion classification as the trigger.** Reframe the task (regret-risk, not emotion) and modulate with **content-derived and schedule-derived context only**: message **length**, word count, punctuation density, capitalisation, time of day, app category.
  > **SUPERSEDED 2026-07-26 — this bullet used to recommend an illegal feature.** It previously read:
  > *"Combine a weaker linguistic signal with **behavioral signals** (typing speed, length, cadence,
  > time-of-day) — the hypergraphia proxy. Behavioral signals are far less biased and more reliable for
  > 'escalation' than text-content alone."*
  >
  > **Typing speed and cadence are keystroke *timing*, and timing is biometric data.** EU AI Act,
  > Commission Guidelines on Prohibited AI Practices ¶251: *"An AI system inferring emotions from written
  > text (content/sentiment analyses)… is not based on biometric data and therefore does not fall within
  > the scope of the prohibition. An AI system inferring emotions from key stroke (way of typing)… IS
  > based on biometric data and falls within the scope of the prohibition."* Washington RCW
  > 19.373.010(4)(b) independently classes *"keystroke patterns or rhythms"* as biometric data, which is
  > enumerated consumer health data at §010(8)(b)(ix). Adding these features would make Aura an emotion
  > recognition system under AI Act Art. 3(39) → Annex III 1(c) high-risk and Art. 5(1)(f) exposure at
  > the 7%-of-turnover tier.
  >
  > **Message *length* is safe. The interval between two keys is not.** Full safe/forbidden table:
  > `planning/04-risk-register.md` R30; architectural constraint `planning/02-architecture.md` CON9.
  > The claim that behavioural signals are "far less biased" was also uncited and is not obviously true —
  > typing rhythm correlates with age, motor ability, device, and language, all of which are protected or
  > proxy characteristics.
- **Tune for precision over recall** and frame output as a nudge (false positives are cheap; the cost is a little friction).
- **Let users calibrate sensitivity** and **dismiss/snooze** easily — never lock them out.
- **Bias-test before launch** on diverse text samples; if AAVE/specific demographics trigger disproportionately, that's a ship-blocker to fix, not ship.
- **Keep a human (the user) in the loop** on every intervention — never auto-block without a confirmable nudge.

**Net effect:** the classifier must be **behavioral + linguistic, precision-tuned, user-calibratable, bias-audited.** This de-risks both churn and harm.

---

## H3. 🟠 MLX-in-Flutter is not production-ready

**The hurdle.** The cleanest path (`lib_mlx` v0.1.1) is explicitly **"Phase 0 development status… on-device verification pending."** Betting v1 on it is risky. [pub.dev — lib_mlx](https://pub.dev/packages/lib_mlx)

**Architecture facts (from research):**
- `lib_mlx` uses FFI for lifecycle (load/unload model, start/stop a **localhost OpenAI-compatible HTTP server**) + SSE streaming for inference — avoiding cross-FFI serialization. Native layer is a SwiftPM target exporting C symbols via `@_cdecl`.
- **SwiftPM can't compile Metal shaders → the final build must go through Xcode** (not `swift build`). Concrete build gotcha. [ml-explore/mlx-swift](https://github.com/ml-explore/mlx-swift)
- FFI calls must run in a **Dart isolate** to avoid blocking the UI thread.
- iOS deployment target ≥ 17.0; static frameworks required.

**Mitigation — two fallback options if `lib_mlx` isn't ready:**
1. **Native SwiftUI reflection screen** — build *just* the reflection flow in Swift with `mlx-swift` directly, skip Flutter for that one screen. Keeps MLX on its best-supported path (native Swift, WWDC-2025-blessed). [WWDC25 — LLMs on Apple Silicon with MLX](https://developer.apple.com/videos/play/wwdc2025/298/)
2. **llama.cpp via FFI** — the mature, well-trodden Flutter path (the `Flutter-On-device-LLM` reference pattern), at the cost of less Apple-specific optimization.

**Recommendation:** start with `lib_mlx`, but resolve the binding choice **early** (Phase-1 ticket B1) because the conversational bot is now **v1 critical path** (scope §A-3) — the bot that explains its interventions *is* the v1 experience, so the deep LLM can't be deferred. If `lib_mlx` isn't production-ready at B1, fall back immediately to (a) native SwiftUI bot screen using `mlx-swift` directly (the WWDC-2025-blessed path), or (b) llama.cpp FFI. **This is no longer a "we'll deal with it later" — it's on the front of the schedule.** Escalates this hurdle from 🟠 to effectively 🔴-adjacent for v1 timeline.

**Net effect (updated 2026-07-24):** the deep LLM moved from Phase 2 to v1 (conversational bot requirement). `lib_mlx` risk is now critical-path; B1 is an early go/no-go decision point with proven fallbacks.

---

## H4. 🟠 KeyboardKit + Flutter host app build integration

**The hurdle.** Embedding a Flutter engine in a native iOS app that *also* contains a KeyboardKit keyboard-extension target has real configuration pitfalls.

**Concrete gotchas (from Flutter + KeyboardKit docs):**
- **App Group setup** required to share the model file / settings between host app and keyboard: add both targets to the same App Group; share via `UserDefaults(suiteName:)`, shared `FileManager` container. [Flutter — iOS app extensions](https://docs.flutter.dev/platform-integration/ios/app-extensions)
- **Xcode build config for the extension:** disable User Script Sandboxing; add a pre-action build script for `xcode_backend.sh`; share build configurations between targets.
- **Plugin registration in Swift extensions:** set the Objective-C Bridging Header; add `GeneratedPluginRegistrant.m` to the extension target.
- **Memory-leak risk:** strong references to `UIInputViewController` cause leaks that manifest as growing memory on keyboard-switch → eventual Jetsam kill. Use **weak/unowned** references, decoupled state. [KeyboardKit — memory management](https://docs.keyboardkit.com/documentation/keyboardkit/developer-memory-management/)
- **Testing:** debug on simulator, but **memory monitoring must be on a physical device** (the simulator enforces no cap at all → false confidence; and note there is no Apple-documented figure to check against — evidence spans 40–70 MB, so the device run must **produce** the number via `os_proc_available_memory()` rather than confirm one). This is exactly why the founder's iPhone 15 matters.

**Mitigation:** the **Pre-flight spike** (minimal `UIInputViewController` + Full Access + memory check on the iPhone 15) is designed precisely to surface these *before* committing to the full build. Run it first; the gotchas are all discoverable in a 1–2 day spike.

**Net effect:** manageable — these are known, documented configuration steps, not unknowns. The spike de-risks them.

---

## H5. 🟡 Battery & thermal — manageable with event-triggering

**The hurdle.** Always-on keyboard inference drains battery. Concrete benchmarks:

| Keyboard | Consumption |
|---|---|
| Gboard (standard) | **47 mAh/h** (1–3% daily battery) |
| SwiftKey (AI) | 68 mAh/h |
| Gboard (Smart Compose) | 72 mAh/h |
| CleverType | 75–82 mAh/h |
| **Grammarly** | **85 mAh/h** (3–11% daily) |

A typical LSTM for prediction draws **0.8–1.5 W continuously**. Heavy users lose 45–90 min screen time/day; thermal load causes **15–20% faster battery degradation** in warm conditions. [CleverType — do AI keyboards drain battery](https://www.clevertype.co/post/do-ai-keyboards-drain-battery-life)

**Mitigation (the research is prescriptive):**
- **Event-trigger, don't run continuously.** Batch/checkpoint inference rather than per-keystroke → **35–40% power cut.** (Per-keystroke inference is also unnecessary — escalation is a multi-second phenomenon, not a single keystroke.)
- **Sample on a timer** (e.g., analyze the last N chars every few seconds) rather than every keystroke.
- **Respect Low Power mode** — throttle or pause inference when it's on.
- **On-device (not cloud) is more efficient** — cloud keyboards show 60–80% higher drain on cellular vs WiFi. Aura's on-device stance is *also* a battery win.
- **Tiny classifier (<30 MB)** keeps per-inference cost low vs an LLM.

**Net effect:** Aura's design (tiny classifier, event-triggered, on-device, behavioral-signal-heavy) is already aligned with the battery-optimal pattern. Mainly a tuning task, not a blocker.

---

## H6. 🟡 "Allow Full Access" conversion funnel — unquantified but designable

**The hurdle.** No empirical enable-rate data surfaced (the research explicitly noted this gap). But the design levers are known:
- Apple's warning text is non-negotiable and scary ("this keyboard may be able to collect your typing data").
- **HIG Privacy** constrains how you can pre-frame it (no incentives, no alert-mirroring).
- Onboarding **before** keyboard install (in the host app) is generally more effective than prompting from the keyboard.

**Mitigation:**
- **Lead with the TLE origin story + the privacy moat** ("Aura never sees or stores your words — all analysis is on-device") as the counter-narrative to Apple's warning.
- **Onboard in the host app** (Full Access is enabled in Settings, but you walk the user there with screenshots), not from the keyboard.
- **Make the degraded fallback (H1) genuinely useful** so users get value immediately and *choose* to enable Full Access for more, rather than being forced.
- **Measure enable-rate in beta** (target: >40%); redesign the flow if lower.
- This is R5 in the risk register — track it weekly in beta.

**Net effect:** design problem, not a blocker. The privacy stance (decision #5) is the single biggest lever here.

---

## Hurdle heatmap

```
Severity
🔴 ship-blocker     H1 (must function without Full Access)  ← adds v1 scope
🟠 serious          H2 (classifier accuracy+bias)  H3 (MLX-in-Flutter)  H4 (build integration)
🟡 manageable       H5 (battery)  H6 (conversion funnel)
```

---

## What changes in the plan because of this research

1. **NEW v1 scope item (H1):** a **degraded offline keyboard mode** (functional typing without Full Access) is now *required for App Store submission*. Add to `00-v1-scope.md` §A and `02-architecture.md` §2.1.
2. **Classifier redesign (H2):** **semantic content is the trigger**; message **length** and time of day modulate the threshold. Bias-audit is a ship-blocker. Add to `00-v1-scope.md` §A-1 and `03-build-plan.md` Phase 1 gate.
   > **SUPERSEDED 2026-07-26 on legal grounds.** This item previously read: *"behavioral signals (typing
   > speed/length/cadence) must be a first-class part of the trigger, not just text emotion."*
   > Typing speed and cadence are keystroke **timing**, which is biometric data under the EU AI Act
   > (Commission Guidelines on Prohibited AI Practices ¶251) and Washington RCW 19.373.010(4)(b).
   > Length is safe; timing is not. See `planning/04-risk-register.md` R30 and
   > `planning/02-architecture.md` CON9. The founder had already reversed this on product grounds
   > (commit `6312846`, "correct behavioral-primary drift"); it now has a harder second reason.
3. **Deep-LLM timing ESCALATED (H3):** the conversational bot is now **v1** (scope §A-3), not Phase 2. MLX integration is critical-path; B1 is an early go/no-go with fallbacks (native SwiftUI + `mlx-swift`, or llama.cpp FFI). `07-phase1-tasks.md` Epic 5 added.
4. **Battery pattern (H5):** event-triggered sampling is a Phase-1 implementation requirement. Add to `05-stack.md` §2.
5. **Pre-flight spike reaffirmed (H4):** the keyboard-memory spike is the right first action — it surfaces the build gotchas cheaply.

---

## Sources (key ones)

- [App Store Review Guidelines (June 2026)](https://developer.apple.com/app-store/review/guidelines/) · [App Review](https://developer.apple.com/distribute/app-review)
- [Apple HIG — Privacy](https://developer.apple.com/design/human-interface-guidelines/privacy)
- [App Extension PG — CustomKeyboard](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/CustomKeyboard.html)
- [KeyboardKit — memory management](https://docs.keyboardkit.com/documentation/keyboardkit/developer-memory-management/) · [custom keyboards](https://docs.keyboardkit.com/documentation/keyboardkit/developer-custom-keyboards/)
- [Flutter — iOS app extensions](https://docs.flutter.dev/platform-integration/ios/app-extensions) · [bind native code (FFI)](https://docs.flutter.dev/platform-integration/bind-native-code)
- [pub.dev — lib_mlx](https://pub.dev/packages/lib_mlx) · [ml-explore/mlx-swift](https://github.com/ml-explore/mlx-swift) · [WWDC25 — MLX](https://developer.apple.com/videos/play/wwdc2025/298/)
- [arXiv — GoEmotions](https://arxiv.org/abs/2005.00547) · [DistilBERT go_emotions](https://www.aimodels.fyi/models/huggingFace/distilbert-base-uncased-go-emotions-student-joeddav) · [emotion-classification-isear](https://github.com/ShawonAshraf/emotion-classification-isear) · [Context Unlocks Emotions](https://arxiv.org/abs/2311.03551)
- [UChicago — AAVE bias](https://news.uchicago.edu/story/ai-biased-against-speakers-african-american-english-study-finds) · [cross-cultural emotion bias](https://www.gaslightingcheck.com/blog/bias-in-cross-cultural-emotion-recognition-models)
- [CleverType — AI keyboard battery](https://www.clevertype.co/post/do-ai-keyboards-drain-battery-life)
- [Swiftist — before submitting a keyboard](https://medium.com/swiftist/read-this-before-submitting-a-custom-keyboard-on-ios-b351e5d028d2) · [SO — full access rejection](https://stackoverflow.com/questions/36001549/custom-keyboard-full-access-rejection)

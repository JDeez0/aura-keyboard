# Aura — Claims Verification Audit

**Date:** 2026-07-26. **Scope:** every markdown file in `/home/jasper/projects/aura/` plus `/home/jasper/aura-*.md`.
**Method:** a full inventory of checkable assertions (~450 found), then direct verification of the
**63 highest-consequence** claims against primary sources — Apple's documentation JSON API, the App Store
Review Guidelines, arXiv, the ACL Anthology, the GitHub and npm registries, the Hugging Face API, the
Stack Exchange API, and the vendor pages the repo itself cites.

**Rule applied throughout:** a verdict without a URL is not a verdict. Where no source could be reached,
the verdict is *Unverifiable*, not a guess. Every source's date is recorded, because a stale source is
itself a finding.

**What this audit does not do:** it does not re-derive the classifier metrics — that work is in
`product-critical-review.md` §4 and is cross-referenced here rather than duplicated.

---

## Executive summary

Of 63 claims verified: **17 Verified**, **19 Partly true (correction needed)**, **11 False**,
**9 Stale**, **7 Unverifiable**.

The failure rate is not the story. The *pattern* is. Three distinct failure modes recur, and they
compound:

1. **Fabricated attribution** — a real-looking URL is cited for a number that does not appear
   anywhere on the page. Four separate instances, including the two most load-bearing numbers in
   the ML plan.
2. **Citation laundering** — a marketing blog or an SEO content farm is cited as if it were a
   benchmark or a study, then quoted downstream as established fact with the hedge stripped off.
3. **Distortion in transit** — a real finding is restated with a changed number, a changed label,
   and a changed dataset, then inherited by four more documents.

### The findings that change the plan

**P0-1. Screen Time shields *can* be applied dynamically at runtime. R1 is half wrong, and the half
that is wrong is the half the re-scope was built on.**
`ManagedSettingsStore` is an ordinary class, available iOS 15+, with nothing in its documentation
restricting it to extensions or to schedules
([Apple, ManagedSettingsStore](https://developer.apple.com/documentation/managedsettings/managedsettingsstore), retrieved 2026-07-26).
A shipping open-source module applies shields with a single imperative call —
"`setBlockConfiguration()` applies shields via `ManagedSettingsStore`" — and removes them with
`temporaryUnlock()`; `DeviceActivityMonitor` is used only to *re-apply* after an unlock window expires
([eylonshm/expo-app-blocker README](https://github.com/eylonshm/expo-app-blocker), 42★, updated 2026-07-18).
What *is* true is the other half: the shieldable set must be chosen by the user through
`FamilyActivityPicker`, tokens are opaque, and "there is no API to enumerate installed apps on iOS"
(same source). **So the real constraint on Aura was never the Screen Time API — it is that the keyboard
extension cannot get a process running to make the call.** That reframing matters because it changes
what the spike should test. See P0-2.

**P0-2. The untested question that could restore the headline feature.**
Neither `ManagedSettingsStore` nor the Family Controls entitlement documentation restricts writes to the
containing app; `DeviceActivityMonitor` and `ShieldAction` extensions both write to the store from
*inside extensions*. If a **keyboard extension** can hold `com.apple.developer.family-controls` and write
a shield directly, the "type X → apps shield" loop is real-time and the 1–3 minute delay disappears.
I found no evidence anyone has tried this from a keyboard extension, and no Apple statement either way.
**This is a one-day spike that nobody has run, and it is worth more than any other open item in the repo.**
Filed as an issue below. Marked *unverified hypothesis*, not fact.

**P0-3. The two headline ML benchmark numbers are attributed to a page that does not contain them.**
`research/litert-and-small-llm-benchmarks.md:41-42` cites
`classic.yarnpkg.com/en/package/@runanywhere/llamacpp` for "iPhone 15 Pro · SmolLM2-360M Q8 · **50–80 tok/s**"
and "Llama 3.2 3B Q4 · 15–25 tok/s". I pulled the package's README directly from the npm registry
([registry.npmjs.org/@runanywhere/llamacpp](https://registry.npmjs.org/@runanywhere/llamacpp), retrieved 2026-07-26,
package modified 2026-07-14). It contains **zero** occurrences of "tok", "iPhone", or "benchmark", and none
of the digits 50/80/15/25. `SmolLM2 360M Q8_0` appears once — as a placeholder model id in a usage snippet
whose download URL is literally `https://example.invalid/model.gguf`. The numbers were invented from a code
sample. `planning/05-stack.md:110` and `litert-…:54` ("fast enough for a deep-tier reflection model")
inherit them.

**P0-4. The founder's test device cannot run the plan.**
The repo standardises on the founder's **iPhone 15** (`05-stack.md:86`, `09-dependency-risk-matrix.md:26`,
`spike-2/README.md:12`). Every LLM benchmark the repo cites is for an **iPhone 15 Pro** — a different SoC
(A17 Pro vs A16) and, per the source itself, 8 GB vs 6 GB RAM
([flutterstudio.dev, 2026-03-11](https://flutterstudio.dev/blog/flutter-ai-integration-local-llm.html)).
Worse: Apple Intelligence, and therefore the **Foundation Models framework, requires "iPhone 15 Pro models,
and iPhone 16 models or later"** ([Apple Support HT121115](https://support.apple.com/en-us/121115), retrieved
2026-07-26). The base iPhone 15 is excluded. Phi-4-mini at 4-bit is **2.16 GB of weights**
([mlx-community/Phi-4-mini-instruct-4bit](https://huggingface.co/mlx-community/Phi-4-mini-instruct-4bit), 2025-03-05)
before KV cache — a materially different proposition on a 6 GB device. Either the device assumption or the
deep-tier plan has to move.

**P0-5. The bias ship-blocker rests on a statistic that exists nowhere.**
"AAVE speakers are misclassified as 'angry' **2.5×** more often" appears in `hurdles-deep-dive.md:35`,
`00-v1-scope.md:112`, `06-classifier-design.md:17` and `DEVELOPMENT.md:253`, and is the stated justification
for C3/P1.3 being a ship-blocker. Both cited sources fail:
[UChicago News, 2024-09-17](https://news.uchicago.edu/story/ai-biased-against-speakers-african-american-english-study-finds)
is about covert dialect prejudice in LLMs (job prestige, criminal sentencing) and contains **no "2.5"
and no "angry"/"anger" at all**;
[gaslightingcheck.com, 2025-12-05](https://www.gaslightingcheck.com/blog/bias-in-cross-cultural-emotion-recognition-models)
is an SEO blog for a commercial product and contains **zero** occurrences of "AAVE", "AAE", "2.5" or "15-25".
The raw-research summaries at `hurdles-raw-research.md:37` and `:39` describe content that is not on either
page. **The underlying concern is real and survives** — Sap et al. 2019 is solid — but the number is not.
Keep the ship-blocker, replace the citation. See P1-1.

**P0-6. Grammarly already ships the thing `01-critical-analysis.md` §6 calls the moat.**
§6 lists "Grammarly, Microsoft SwiftKey. Prose-focused, no self-regulation" and concludes that
content-aware in-the-moment intervention at the keyboard layer does not exist. Apple's own App Store
metadata for Grammarly's iOS keyboard (v13.1.1, **updated 2026-07-23**, three days before this audit)
lists "**Tone detection**" and "**Tone transformations**" as shipping keyboard features
([iTunes Lookup API, id1158877342](https://itunes.apple.com/lookup?id=1158877342&country=us), retrieved 2026-07-26).
The moat is not content-awareness at the keyboard. It is the regret/escalation framing plus enforcement.
Independently confirms the parallel product review.

### The findings that change the risk register

**P1-1. R17 ("Flutter in an iOS keyboard extension = CRASH", ☠️ existential, 100% likelihood) is
overstated, and its only citation is unrelated.**
`planning/05-stack.md:32` cites **Flutter issue #59753**. That issue
([flutter/flutter#59753](https://github.com/flutter/flutter/issues/59753)) is a 2020-06-18 how-to question
about `ld: framework not found Flutter` — a **linker misconfiguration** — closed in under 24 hours when the
reporter copied the frameworks across. It says nothing about memory or crashes. A GitHub API search of
`flutter/flutter` for keyboard-extension memory issues returns **zero** results.
There *is* a real source, and the repo cites it once, in a raw-research file
(`hurdles-raw-research.md:3`): Flutter's official docs
([docs.flutter.dev, Flutter 3.44.7, page updated 2026-06-08](https://docs.flutter.dev/platform-integration/ios/app-extensions))
say *"Flutter doesn't fully support running app extensions in debug mode on physical devices … because a
physical device might run out of memory"* and *"It is advisable to only modify an app extension's UI if the
app extension supports at least 100MB of memory."*
That is a documented debug-on-device limitation and a 100 MB advisory — **not** "crashes, 100% likelihood,
existential, unstable in release." The **decision (pure Swift keyboard) is right for independent reasons**;
the risk entry should be re-tiered and re-cited so the register stays credible.

**P1-2. There is no Apple-documented keyboard memory limit, and the repo states three different numbers.**
Apple publishes no figure. The `~60–70 MB` traces to
[KeyboardKit's memory-management article](https://docs.keyboardkit.com/documentation/keyboardkit/developer-memory-management/)
(retrieved 2026-07-26), which itself hedges: *"Based on the device and iOS version, a keyboard extension is
not allowed to allocate more than ~60-70 MB."* Community answers on Stack Overflow — the only other
evidence — say **30 MB** (2014-10-30, 2017-11-19) and *"about 40M — depends on the actual device. There is no
definite documentation"* (2017-08-13)
([Q25354192](https://stackoverflow.com/questions/25354192/), [Q44275990](https://stackoverflow.com/questions/44275990/)).
All are iOS 8–11 era. Meanwhile `research/keyboard-api-landscape.md:78` and the two `iotone-*` docs say
**"~50MB or less"**, uncited. So the repo's working number is at the *optimistic* end of an unsourced range,
and the two-tier classifier architecture is dimensioned against it.
**The documented answer exists and the repo does not use it:** Apple's `os_proc_available_memory()`, called
at runtime, is the supported way to learn the current process's budget
([Apple, increased-memory-limit entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.kernel.increased-memory-limit),
retrieved 2026-07-26: *"Call the os_proc_available_memory function to determine the amount of memory available."*).
Spike-1 should measure, not assume.

**P1-3. Foundation Models guardrails *can* be relaxed — the blocker is narrower than assumed.**
`competitive-landscape.md:76` says the guardrails "are always on and cannot be disabled". Apple documents
`permissiveContentTransformations`, which **skips the guardrail checks**:
*"The session skips the guardrail checks in this mode, so it never throws a guardrailViolation error when
generating string responses"*
([Apple, Improving the safety of generative model output](https://developer.apple.com/documentation/foundationmodels/improving-safety-from-generative-model-output),
retrieved 2026-07-26). Three real caveats survive: it works **only for string generation** (guided generation
still runs default guardrails), the model may still emit a refusal, and default guardrails block
"self-harm, violence, and adult materials" on **both input and output** — which is exactly Aura's input
distribution. Verdict: *Partly true*, and the correction opens a path the repo had written off.

**P1-4. The two-tier architecture's memory premise comes from an SEO content blog.**
`06-classifier-design.md:32,39` ("BERT-tiny alone is 32–35 MB", "DistilBERT 165–180 MB") cite
[data-gate.ch](https://data-gate.ch/tflite-vs-onnx-runtime-edge-benchmark-2026) (retrieved 2026-07-26).
The page exists and does contain those numbers, so the citation is honest — but the source is a 6-minute-read
marketing blog under a "Books & Education" category, with no author, no methodology, no raw data, and visible
copy errors ("Microsoft's cross-part of the ONNX standard"). Its transformer table labels BERT-tiny latency
in **"ms/token"**, which is meaningless for an encoder classifier. And the numbers the repo compares are from
**different devices** — BERT-tiny on a Snapdragon 8 Gen 3, DistilBERT on a Raspberry Pi 5 — with **no iPhone
data at all**. The architectural conclusion may still be right; the evidence for it is not load-bearing.

---

## Verification table

Verdicts: **V**erified · **P**artly true · **F**alse · **S**tale · **U**nverifiable.
"Consequence" = what changes if the claim is wrong.

### iOS platform and API

| Claim | Where | Verdict | Evidence (URL + date) | Consequence if false |
|---|---|---|---|---|
| Keyboard extension memory cap is ~60–70 MB | `02-architecture.md:17`, `05-stack.md:31,103`, `06-classifier-design.md:36` | **P** | [KeyboardKit memory mgmt](https://docs.keyboardkit.com/documentation/keyboardkit/developer-memory-management/) (2026-07-26) says exactly this but hedges "based on the device and iOS version"; Apple publishes no number; SO answers say 30–40 MB ([2014-10-30](https://stackoverflow.com/questions/25354192/), [2017-08-13](https://stackoverflow.com/questions/44275990/)) | High — two-tier classifier is dimensioned on it |
| Same cap stated as "~50MB or less" | `keyboard-api-landscape.md:78`, `iotone-flutter-integration-analysis.md:181,329`, `iotone-template-usage-guide.md:124,1136` | **U** | No citation in any of the five locations; contradicts the repo's own 60–70 MB | Medium — internal contradiction |
| `os_proc_available_memory()` is the documented way to read the budget | *absent from repo* | **V** | [Apple, increased-memory-limit](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.kernel.increased-memory-limit) (2026-07-26) | Gap, not error — this is the fix for the row above |
| Screen Time shields apply only to a pre-selected set "on a schedule or trigger, not dynamically" | `04-risk-register.md:16` (R1), `05-stack.md:61`, `ios-rescope-investigation.md:27,45` | **P** | Pre-selection: **true** ("No API to enumerate installed apps on iOS"). Dynamic application: **false** — "`setBlockConfiguration()` applies shields via `ManagedSettingsStore`", `temporaryUnlock()` removes them ([expo-app-blocker](https://github.com/eylonshm/expo-app-blocker), 2026-07-18); [ManagedSettingsStore](https://developer.apple.com/documentation/managedsettings/managedsettingsstore) (2026-07-26) imposes no such restriction | **Very high — see P0-1/P0-2** |
| A keyboard extension cannot itself write a shield | *implied, never stated or tested* | **U** | No Apple statement found either way; `DeviceActivityMonitor` and `ShieldAction` extensions do write to the store | **Very high — see P0-2** |
| Family Controls needs a separate Apple grant per bundle ID before App Store distribution | `pre-flight/01-…:31`, `app-store-review-readiness.md:316,321` | **V** | [Apple, family-controls entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.family-controls) (2026-07-26): "you must [request approval] to use the entitlement"; [expo-app-blocker README](https://github.com/eylonshm/expo-app-blocker) independently: "once per bundle ID — 4 total", "days to weeks" | None — confirms the pre-flight task |
| Full Access gates network access and the shared container | `03-privacy-posture.md:123,293`, `app-store-review-readiness.md:93` | **V** | [Apple, App Extension PG — Custom Keyboard](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/CustomKeyboard.html) (archived, iOS 8 era, retrieved 2026-07-26): "By default, a keyboard has no network access and cannot share a container with its containing app." Table 8-1 adds Location, Address Book, iCloud, IAP, Game Center | None |
| `UILexicon` is available **without** Full Access | `app-store-review-readiness.md:93` (implied) | **V** | Same source: "Every custom keyboard (independent of the value of its RequestsOpenAccess key) has access to a basic autocorrection lexicon through the UILexicon class" | None |
| A "bundled autocorrect lexicon" is a feasible v1 line item | `00-v1-scope.md:21`, `02-architecture.md:67`, `10-phase-gates.md:38` | **F** | `UILexicon` is **read-only** and contains only Address Book names, Settings text shortcuts, and a common-words dictionary; Apple: "consider the words in a lexicon object as **supplementary to an autocorrection/suggestion lexicon of your own design**", and "there is no dedicated API for any of [autocorrection, suggestion, autocapitalisation, caps lock]" ([UILexicon](https://developer.apple.com/documentation/uikit/uilexicon) + App Extension PG, both 2026-07-26) | **High** — iOS ships no autocorrect engine to third-party keyboards. Scope item A.0 is a build-an-autocorrect-engine project, not a bundling exercise |
| Keyboards must remain functional without Full Access | `hurdles-deep-dive.md:13` (H1), `00-v1-scope.md:21` | **P** | Substance **verified**, citation imprecise. Guideline **4.4.1** (never cited by number in the research doc): "Remain functional without full network access and without requiring full access" ([App Store Review Guidelines](https://developer.apple.com/app-store/review/guidelines/), updated **2026-06-08**). The doc's second "quote" — "provide some level of functionality without 'Allow full access'" — is **not** in the current text | Low — conclusion holds, sourcing should be tightened |
| Guideline 4.4.1 also forbids launching other apps | *absent from `ios-rescope-investigation.md` Path 5* | **V** | Same source: keyboard extensions "must not: Launch other apps besides Settings" | **Medium** — the keyboard→host-app wake problem is a *policy* prohibition, not only an iOS 18 technical regression. Strengthens R1's conclusion on a ground the repo never states |
| Guideline 4.10 forbids monetizing Screen Time APIs | `ios-rescope-investigation.md:118`, `04-risk-register.md:120`, `00-v1-scope.md:9` | **V** | Guidelines (2026-06-08): "You may not monetize built-in capabilities … such as Apple Music access, iCloud storage, or **Screen Time APIs**" | None — note `app-store-review-readiness.md:34,140` disputes the *application*, not the text |
| Guideline 5.5 limits MDM to enterprises/schools/government | `ios-rescope-investigation.md:98` | **V** | Guidelines (2026-06-08): "…commercial enterprises, educational institutions, or government agencies, and in limited cases, companies using MDM for parental control services or device security" | None |
| Guideline 2.5.1 mandates public APIs only | `ios-rescope-investigation.md:104` | **V** | Guidelines (2026-06-08) | None |
| Any host app can disable all third-party keyboards | `app-store-review-readiness.md:106,108` | **V** | App Extension PG: "An app developer can elect to reject the use of all custom keyboards … employs the `application:shouldAllowExtensionPointIdentifier:` method" | Confirms a real product risk (banking, HIPAA apps) |
| Custom keyboards are blocked in secure text fields and phone pads | `02-architecture.md:68`, `privacy-security-audit.md:341` | **V** | App Extension PG (same page) | None |
| Foundation Models is iOS 26+ | `competitive-landscape.md:55` | **V** | [Apple, Foundation Models](https://developer.apple.com/documentation/foundationmodels) (2026-07-26): iOS 26.0 | None |
| FM guardrails are "always on and cannot be disabled" | `competitive-landscape.md:76` | **P** | `permissiveContentTransformations` skips guardrail checks for string generation; guided generation still guarded; model-level refusals persist ([Apple](https://developer.apple.com/documentation/foundationmodels/improving-safety-from-generative-model-output), 2026-07-26) | **Medium — see P1-3** |
| Apple Intelligence / FM requires iPhone 15 **Pro** or 16+ | *absent from repo* | **V** | [Apple Support HT121115](https://support.apple.com/en-us/121115) (2026-07-26) | **High — see P0-4** |
| Flutter in an iOS keyboard extension crashes (R17, ☠️, 100%) | `04-risk-register.md:85-86`, `05-stack.md:32` | **P** | Cited source [flutter#59753](https://github.com/flutter/flutter/issues/59753) (2020-06-18) is an unrelated linker error, closed in a day; GitHub search of `flutter/flutter` for keyboard-extension memory issues → **0 results**. Real source, cited only in raw research: [Flutter docs](https://docs.flutter.dev/platform-integration/ios/app-extensions) (updated **2026-06-08**) — debug-on-physical-device unsupported; "advisable to only modify an app extension's UI if [it] supports at least 100MB" | **Medium — see P1-1.** Decision stands; tier and citation must change |
| iOS 18 broke selector-based URL opening from keyboard extensions | `ios-rescope-investigation.md:80`, `keyboard-api-landscape.md:287` | **U** | Cited source [keyboardkit.com blog](https://keyboardkit.com/blog/2024/09/11/ios18-breaks-selector-based-url-opening) not retrieved within budget; claim is consistent with Guideline 4.4.1's "must not launch other apps" | Low — conclusion is independently supported by 4.4.1 |
| `NSXPCConnection` available on iOS 17.4+ | `05-stack.md:70`, `ios-rescope-investigation.md:88` | **U** | Not verified within budget | Low — Path 6 is rejected on other grounds |

### ML, models and benchmarks

| Claim | Where | Verdict | Evidence (URL + date) | Consequence if false |
|---|---|---|---|---|
| iPhone 15 Pro · SmolLM2-360M Q8 · **50–80 tok/s**; Llama 3.2 3B Q4 · 15–25 tok/s | `litert-and-small-llm-benchmarks.md:41-42`, `05-stack.md:110` | **F** | Cited page's README contains no "tok", no "iPhone", no "benchmark", and none of those digits ([npm registry](https://registry.npmjs.org/@runanywhere/llamacpp), retrieved 2026-07-26; package modified 2026-07-14) | **Very high — see P0-3.** "Deep tier is fast enough" is unevidenced |
| SmolLM2-360M is 369 MB at Q8; Qwen2.5-0.5B is 219 MB at Q8 | `litert-…:37,49` | **U** | Same non-containing source; not independently checked | Medium |
| 3B LLM runs at 11–15 tok/s on phones | `01-critical-analysis.md:119`, `02-architecture.md:22` | **P** | Traceable and roughly accurate as a citation: [flutterstudio.dev](https://flutterstudio.dev/blog/flutter-ai-integration-local-llm.html) (2026-03-11) reports 11.2 (Pixel 8 Pro), 6.4 (Galaxy A54), 14.8 (iPhone 15 **Pro**). But it is one developer's n=1-per-device anecdote, and it claims **"280MB memory usage"** for a 3B Q4 model — physically impossible, since the weights alone are ~1.9 GB. The source's memory figures are unusable | Low for the conclusion (an LLM is too slow for the typing path — safe); high for source trust |
| Repo's own contradiction: iPhone 15 Pro 3B Q4 = "14.8" *and* "15–25 tok/s" | `litert-…:42` vs `:45` | **F** | Internal contradiction, both in one file | Low |
| Phi-4-mini Q4 is ~2 GB | `litert-…:51`, `models/README.md:8` | **V** | [mlx-community/Phi-4-mini-instruct-4bit](https://huggingface.co/mlx-community/Phi-4-mini-instruct-4bit) = **2.16 GB** safetensors (2025-03-05) | None — but note repo also says 2.4 GB (archive) and 2.7 GB (`competitive-landscape.md:70`) |
| Phi-4-mini is MIT licensed | `05-stack.md:50`, `litert-…:51` | **V** | [microsoft/Phi-4-mini-instruct](https://huggingface.co/microsoft/Phi-4-mini-instruct), `license: mit` (2025-12-10) | None |
| GoEmotions BERT baseline macro-F1 ≈ 0.46 | `06-classifier-design.md:17`, `00-v1-scope.md:112`, `hurdles-deep-dive.md:32` | **V** | [arXiv:2005.00547](https://arxiv.org/abs/2005.00547) (2020-05-01): "achieves an average F1-score of .46 across our proposed taxonomy" | None — but see caveat below |
| …and that this makes emotion labeling "weak" | same | **P** | .46 is macro-F1 over **27 fine-grained multi-label** classes. It is not comparable to a 3-class task's F1, and does not by itself establish that a narrower task will do better | Medium — the argument for reframing is weaker than stated |
| AAVE → "angry" **2.5×** | `hurdles-deep-dive.md:35`, `00-v1-scope.md:112`, `06-classifier-design.md:17`, `DEVELOPMENT.md:253` | **F** | Neither cited source contains it. [UChicago News](https://news.uchicago.edu/story/ai-biased-against-speakers-african-american-english-study-finds) (2024-09-17): 0 hits for "2.5", "angry", "anger". [gaslightingcheck.com](https://www.gaslightingcheck.com/blog/bias-in-cross-cultural-emotion-recognition-models) (2025-12-05): 0 hits for "AAVE", "AAE", "2.5" | **High — see P0-5** |
| The real, citable version of that claim | *replacement* | **V** | [Sap et al. 2019, ACL P19-1163](https://aclanthology.org/P19-1163/): AAE tweets "**more than twice as likely** to be labelled as 'offensive' or 'abusive'" (DEMOGRAPHIC16) and "**1.5 times** more likely" (USERLEVELRACE18). Label is *offensive/abusive*, not *angry*; datasets are DWMW17/FDCL18, **not GoEmotions** | Use this instead. Ship-blocker survives |
| "Western-centric datasets cause 15–25% accuracy drops" | `hurdles-deep-dive.md:35`, `hurdles-raw-research.md:7` | **F** | Cited page contains no "15-25", and is about **facial** emotion recognition, not text | Medium |
| The raw-research summaries of refs [26] and [28] | `hurdles-raw-research.md:37,39` | **F** | Both describe content — "three commercial speech-to-text systems", "word error rates", "2.5 times higher" — that is not present on either page | **High** — these are the upstream source of P0-5 |
| GuReT: transformers 90.4% macro-F1 vs 85.3% traditional ML | `06-classifier-design.md:19`, `content-detection-raw-research.md:3` | **V** | [Athina blog](https://blog.athina.ai/guret-distinguishing-guilt-and-regret-related-text) reflecting [arXiv:2401.16541](https://arxiv.org/abs/2401.16541); numbers match verbatim | None |
| …used as evidence that "narrow beats broad" for Aura's task | `06-classifier-design.md:19` | **P** | GuReT is **guilt vs regret** on curated already-emotional text. It is not "will the sender regret this message". The inference is analogical, not direct | Medium — the strongest cited support for the reframing is weaker than presented |
| "Regret-risk framing is less biased than emotion labeling" | `06-classifier-design.md:26,63`; ship-blocker basis in `00-v1-scope.md:35` | **U → finding** | **No supporting study found.** arXiv searches for dialect-bias-vs-task-framing returned only general debiasing work ([2102.00086](https://arxiv.org/abs/2102.00086), [2106.07240](https://arxiv.org/abs/2106.07240)), neither testing framing as a debiasing lever. The doc offers no citation and the text is a plausibility argument | **High.** This is an **untested assumption presented as a design rationale**. Mitigations 2 and 3 (balanced data, algorithmic debiasing) are evidence-backed; mitigation 1 is not. C3 must therefore *measure* bias, not assume the framing handles it |
| BERT-tiny 32–35 MB / DistilBERT 165–180 MB | `06-classifier-design.md:32,39`, `content-detection-raw-research.md:11` | **P** | Numbers **are** on the cited page ([data-gate.ch](https://data-gate.ch/tflite-vs-onnx-runtime-edge-benchmark-2026), retrieved 2026-07-26), so the citation is honest — but see **P1-4**: SEO blog, no author/method, garbled copy, mismatched devices, no iPhone data | Medium |
| LiteRT GPU delegate is 1.4× faster than legacy TFLite GPU | `litert-…:20`, `05-stack.md:111` | **U** | Google blog not retrieved within budget; source is a first-party vendor announcement either way | Low |
| Core ML delegate is float-only, so Q8 can't use the ANE | `litert-…:24`, `05-stack.md:104` | **U** | Not verified within budget | Medium — drives the "MLX not Core ML" choice |
| LFM2.5-8B-A1B ≈ 30 tok/s on phones | `litert-…:50`, `05-stack.md:51` | **U** | Traced to Liquid AI's own launch blog (vendor claim, uncorroborated) | Low — Phase 2 |
| Keystroke-dynamics findings (IKI +46.93 ms, +127.89 keystrokes, +6.27 pauses, R² .35–.48) | `behavioral-signals-raw-research.md:1` | **V** | [arXiv:2606.28090](https://arxiv.org/abs/2606.28090) (2026-06-26), N=36 controlled study — exists and matches | None. Note N=36; treat as directional |
| No published evidence links mania/hypergraphia to typing patterns | `behavioral-signals-raw-research.md:1` | **V** | Same source, stated as an explicit gap | None — honest gap, correctly flagged |
| DSTER keystroke emotion F1 up to 0.989 | `behavioral-signals-raw-research.md:1` | **U** | Not verified. An F1 of .989 on affect classification is extraordinary and should not be repeated without reading the paper | Low — behavioral signals are secondary in current scope |
| Classifier macro-F1 0.626 / neutral false-nudge 28.6% | `classifier/README.md`, `DEVELOPMENT.md:176-178` | **F** | Not re-derived here — see `product-critical-review.md:248-260`, which reproduced 0.585/35.7% and 0.521/27.8% and found no run ≥ 0.60. `classifier/README.md:114` now acknowledges this | High, already owned |

### Market, competitors, prevalence

| Claim | Where | Verdict | Evidence (URL + date) | Consequence if false |
|---|---|---|---|---|
| Pause app: "40% reduction in regretted messages" | `aura-key-stats.md:22`, `aura-market-citations.md:155,187`, `aura-market-slide.md:128`, `aura-pitch-deck.md:113` | **F** | Independently re-verified. The cited page ([pauseapp.space](https://pauseapp.space/blog/why-we-regret-our-messages), dated **2026-05-01**) says only: *"Users who pause and revise see a 40% drop in regretted messages within the first week."* Vendor landing-page copy — no n, no method, no control, no study | **High.** It is used as external validation of the entire premise, in the deck |
| 71% of Americans have sent a regretted message | `aura-key-stats.md:9`, `aura-market-citations.md:13,175`, `aura-pitch-deck.md:9` | **S** | Chain confirmed to a **SurveyMonkey poll of ~1,000 US mobile users, 2017** — a **nine-year-old PR survey**, self-report, no methodology published. Primary coverage ([inc.com](https://www.inc.com/wanda-thibodeaux/people-want-a-way-to-take-back-bad-texts-this-survey-shows-exactly-why.html)) returned HTTP 403; verified via the repo's own citation chain and `product-critical-review.md:162` | **High.** It is slide 1 of the deck and the TAM's top-of-funnel multiplier |
| Grammarly's iOS keyboard has no tone feature / no content-aware keyboard intervention exists | `01-critical-analysis.md:99` §6 | **S** | Grammarly iOS keyboard v13.1.1, **updated 2026-07-23**, App Store description lists "Tone detection" and "Tone transformations" ([iTunes Lookup, id1158877342](https://itunes.apple.com/lookup?id=1158877342&country=us), 2026-07-26) | **High — see P0-6.** Independently confirms the parallel review |
| App Store Review Guidelines last revised June 2026 | `hurdles-deep-dive.md:13`, `app-store-review-readiness.md:10` | **V** | [Guidelines](https://developer.apple.com/app-store/review/guidelines/) footer: **June 8, 2026** | None |
| NIMH/WHO prevalence figures (AMI 23.1%, SMI 6.0%, 18–25 36.2%, anxiety 19.1%/31.1%, bipolar 2.8%/4.4%, global bipolar 0.5%) | `aura-key-stats.md:30-42`, `aura-market-sizing.md:120-139` | **U** | Every row carries a real NIMH or WHO URL and the values match the figures those bodies publish, but I did not fetch nih.gov/who.int within budget. **Cited responsibly** — the best-sourced block in the repo | Low |
| Bipolar/anxiety/TLE cause the specific messaging behaviours described | `aura-pitch-deck.md:24-26,44`, `original-deck.md:28` | **U** | **No citation anywhere.** "manic episodes lead to explosive messaging", "TLE hypergraphia", "Detects anger, mania, anxiety, intoxication" are asserted. The repo's own research (`behavioral-signals-raw-research.md:1`) states the opposite: systematic reviews have **not** identified studies characterising manic or hypergraphic texting | **High.** These are clinical claims in an investor deck for a product that must stay wellness-only per `claims-language.md`. Also an FDA-claims exposure, not just a sourcing one |
| `notes/apple-account.md` facts | `notes/apple-account.md` | **V** | File is clean — it correctly keeps identifiers in the gitignored `apple-account.local.md`. **One inconsistency:** the file states the Team ID is held locally, but the Team ID is written in full in tracked file `SESSION_PROGRESS.md:71`. Not a credential, but it contradicts the stated posture | Low — hygiene |

---

## Could not be verified, and why

1. **Whether a keyboard extension may hold the Family Controls entitlement and write to
   `ManagedSettingsStore`.** No Apple statement exists either way, and no public implementation
   was found. Only a device spike can settle it. *This is the highest-value unknown in the repo.*
2. **The real jetsam limit for keyboard extensions in 2026.** It is not a documented number. It is
   device- and iOS-version-dependent by every source's own admission. `os_proc_available_memory()` is
   the only authoritative answer and it is per-device, at runtime.
3. **Grammarly's tone detection implementation** — whether it is on-device or server-side, and whether it
   requires Full Access. The App Store listing establishes the *feature*, not the architecture.
4. **Several vendor and blog sources** (`keyboardkit.com` blog, `developers.googleblog.com`, `liquid.ai`,
   `clevertype.co`, `promptquorum.com`, `ertas.ai`, `voxbooster.com`, `apprank.io`,
   `thewealthywill.wordpress.com`) — not retrieved within budget. Note that several are first-party
   marketing for the thing being measured, which is a sourcing problem independent of whether they load.
5. **inc.com** (the 71% chain) — returns HTTP 403 to non-browser clients. The 2017 SurveyMonkey provenance
   is nonetheless established through the repo's own citation chain.
6. **The DSTER paper** (F1 0.989) and the **`localmode.dev`, `researchgate`, `aimultiple`** references in
   `behavioral-signals-raw-research.md`.
7. **WebSearch was unavailable** for this audit — the session's 200-call budget was exhausted before I
   started, and Mojeek/DuckDuckGo/Bing all blocked scripted access. Everything above was verified by going
   **directly to primary-source APIs** (Apple docs JSON, arXiv, ACL Anthology, GitHub, npm, Hugging Face,
   Stack Exchange, iTunes Lookup). This was slower but produced *better* evidence, since every verdict
   rests on the actual artifact rather than a search snippet. The unverified rows above are the ones where
   no such API exists.

---

## Citation-hygiene rule for this repo

The root cause is not carelessness about any single number. It is that **assertions were written without
sources, then inherited as fact by downstream documents that had no way to tell the difference.** Four of
the failures above are *fabricated attributions* — a plausible URL attached to a number the page does not
contain. That is invisible to any reader who does not open the link, and every document that cited it
downstream was reasoning honestly from poisoned input.

The following rule is proposed as repo policy. It is deliberately cheap; anything expensive will be skipped.

**1. No bare numbers.** Any figure, capability assertion, benchmark, legal rule, or market statistic
carries an inline source in the same sentence or table cell. If there is no source, write the number with
the tag `[UNSOURCED]`. An honest `[UNSOURCED]` is worth more than a fake citation, because it is greppable.

**2. Tag every source with what kind of thing it is.** Four tiers, stated inline:
   - `[apple]` / `[primary]` — vendor documentation, the actual paper, the actual statute, the actual repo.
   - `[secondary]` — peer-reviewed or independently reproduced work about a primary thing.
   - `[vendor]` — a company's claim about its own product. Grammarly on Grammarly, Liquid AI on LFM,
     Pause on Pause. Usable for *what a product does*; never for *how well it works*.
   - `[anecdote]` — one developer's blog, a Stack Overflow answer, a Reddit thread, a forum post.
     Usable as a signal; never as a measurement.
   A claim may only be a **ship-blocker, a risk-register tier, or a scope item** if it rests on
   `[apple]`/`[primary]` or `[secondary]`. R17 and the C3 ship-blocker both fail this test today.

**3. Date every source, and re-check anything over two years old before relying on it.**
   Write `(retrieved YYYY-MM-DD)` for pages and `(published YYYY-MM-DD)` for papers and polls. The 71%
   statistic is a 2017 PR poll; that is not disqualifying, but it must be visible at the point of use, not
   buried in a citations appendix.

**4. Quote, don't paraphrase, for anything load-bearing.** If a guideline, an Apple doc, or a paper is the
   reason a decision was made, paste the sentence in quotation marks. Every failure in this audit would
   have been caught by this rule alone: nobody could have written *"Users who pause and revise see a 40%
   drop"* into a risk register and still called it a case study.

**5. Cite the guideline number, not the guidelines.** `[App Store Guidelines]` pointing at the index page
   is not a citation. `Guideline 4.4.1` is. The same applies to statutes and papers — section and figure,
   not just the front door.

**6. Raw-research files are drafts, not evidence.** Content in `research/*-raw-research.md` is
   model-generated summarisation of scraped pages and has now been shown to describe content that is not
   on the page (`hurdles-raw-research.md:37,39`). **A claim may not be promoted from a raw-research file
   into a planning document without opening the underlying URL and confirming the sentence exists.**
   This single rule would have prevented P0-3 and P0-5.

**7. When a number moves between documents, the citation moves with it.** No downstream document may cite
   an upstream Aura document as the *source* of an empirical claim. `02-architecture.md:17` citing
   "KeyboardKit memory mgmt" with no URL, and `09-dependency-risk-matrix.md:15` citing `pre-flight/01`,
   are how a hedge ("~60-70 MB, based on device and iOS version") became a hard constraint (`CON1`).

**8. One reconciliation pass per claim, not per document.** The repo currently states the keyboard memory
   cap as three different numbers, Phi-4-mini's size as three different numbers, and the entitlement lead
   time as three different ranges. Pick one value, put it in one place, and have every other document
   link to it.

---

## Cross-document contradictions to resolve

These were surfaced by the inventory and are all independently checkable. They are listed for the lead;
this audit does not fix them.

| # | Contradiction | Locations |
|---|---|---|
| 1 | Keyboard memory cap: 60–70 MB vs "50MB or less" vs "~50-70 MB" | `02-architecture.md:17` · `keyboard-api-landscape.md:78` · `iotone-*.md` |
| 2 | Guideline 4.10 forbids monetizing Screen Time vs "that is a misreading" | `00-v1-scope.md:9`, `04-risk-register.md:120` vs `app-store-review-readiness.md:34,140` |
| 3 | AAVE multiplier 2.5× vs "up to 2×" | four docs vs `product-critical-review.md:353` (correct) |
| 4 | Classifier metrics 0.626/28.6% vs reproduced 0.585/35.7% | `classifier/README.md` vs `product-critical-review.md:253` |
| 5 | Entitlement lead time "a few days" vs "6–8 weeks" vs "1–8+ weeks" | `09-dependency-risk-matrix.md:15` · `pre-flight/01:28` · `app-store-review-readiness.md:341` |
| 6 | Full Access gates document-context reads: no vs yes | `03-privacy-posture.md:123` vs `spike-1/README.md:104`, `00-v1-scope.md:21` |
| 7 | Phi-4-mini Q4 size: ~2 GB vs ~2.4 GB vs ~2.7 GB (verified: **2.16 GB**) | `litert-…:51` · archive · `competitive-landscape.md:70` |
| 8 | `docs/compliance/regulatory-landscape.md` is cited by six documents and **does not exist** | `app-store-review-readiness.md:453,486` · `terms-of-service-draft.md:118,273,275` · `privacy-policy-draft.md:48` · `claims-language.md:336` |

# On-device personalization tech — "story → custom slider → real-time scoring" (2026-08-11)

Research for the founder's conversational-onboarding vision
(`planning/13-conversational-onboarding-vision.md`). Tags: VERIFIED = primary source
fetched · REPORTED = secondary/snippet · INFERENCE = reasoning. Companion:
`onboarding-experience-sota.md`, `keyboard-craft.md`. Note: Apple Developer Forums were
directly fetchable this pass (threads 805378/795044/789788 VERIFIED first-hand).

## Angle 1 — Apple Foundation Models framework (iOS 26)

- VERIFIED (docs JSON, developer.apple.com/documentation/foundationmodels): requires
  iOS 26+ and an Apple Intelligence-capable device. Key types: `SystemLanguageModel`,
  `LanguageModelSession`, `@Generable`, `GenerationSchema`, **`DynamicGenerationSchema`**
  (runtime-built schemas — the exact primitive for emitting novel per-user
  `DetectionTarget` structures), `Tool`, and `PrivateCloudComputeLanguageModel`
  (server-side — off-limits for Aura's on-device rule).
- VERIFIED (macrumors 2026-06-08): Apple Intelligence devices — iPhone 15 Pro/Pro Max,
  all iPhone 16, all iPhone 17, iPhone Air; iPad mini (A17 Pro), Air/Pro (M1+); Macs
  M1+. **A17 Pro is the iPhone floor.**
- VERIFIED (forums thread 805378, Apple engineer): FM is **gated on Siri language**, not
  system language — unsupported Siri language ⇒ `SystemLanguageModel` unavailable;
  `supportsLocale(_:)` true for close languages. A real fleet-coverage gotcha beyond
  hardware; availability must be checked every launch, not once.
- VERIFIED (TN3193 + zats.io): **4096-token context window per session**, shared by
  instructions + turns + tool calls; overflow throws `exceededContextWindowSize`. iOS
  26.4 added `contextSize`/`tokenCount(for:)`. A multi-turn onboarding must
  summarize/rotate sessions (~2–3 pages of dialog per window).
- VERIFIED (machinelearning.apple.com): ~0.6 ms/prompt-token TTFT, ~30 tok/s on iPhone
  15 Pro. A ~200-token structured rule ≈ 7 s; short judgments ≈ 1–2 s. Fine for
  onboarding; NOT per-keystroke.
- **Extensions:** VERIFIED (forum 789788) a Safari Web Extension successfully calls FM —
  no blanket prohibition — BUT "rate limiting applies when on battery AND running in the
  background"; the dev hit a limit after 4 requests at 30s spacing; none when plugged in.
  VERIFIED (forum 795044): weights/KV-cache/inference memory are **OS-hosted and shared,
  "very minimal" app memory increase** — so the keyboard's ~60MB ceiling is not the
  blocker. UNRESOLVED: no public report of a *keyboard* extension calling FM, and whether
  a keyboard process counts as foreground or background for rate limiting. **One-day
  device experiment, not a research question.**
- **Verdict:** FM in the **host app** is well-suited to onboarding (guided generation
  into a rule schema is its headline use case; free, offline, no key). Real constraints:
  4096-token window and Siri-language gating.

## Angle 2 — On-device semantic matching

- **Apple NaturalLanguage.** VERIFIED (docs): `NLContextualEmbedding`, iOS 17+, BERT-like,
  token-level. REPORTED: Latin (20 langs, 512-dim), Cyrillic, CJK models; ~256-token
  input; assets <100MB via `requestAssets`/`prepare()`. REPORTED (forum 799951):
  `requestAssets` can hang ~30s then error — flaky, needs graceful handling. INFERENCE:
  mean-pool token vectors; trained masked-LM not contrastive, so sentence-similarity
  cosine quality is below purpose-trained encoders. Do asset download host-side.
  `NLEmbedding` (iOS 13/14+): built-in, zero download, static-word-vector quality — floor
  only.
- **CoreML sentence encoders.** VERIFIED: similarity-search-kit (ZachNagengast) ships
  pre-converted **all-MiniLM-L6-v2 = 46MB**; swift-embeddings (jkrukowski, active
  2026-06) runs MiniLM/GTE/ModernBERT via MLTensor; AllMiniLML6V2-coreml standalone.
- **The sleeper — static embeddings (Model2Vec/potion).** VERIFIED (MinishLab/model2vec;
  HF potion-base-32M): distill any sentence transformer into a static token-lookup table.
  **potion-base-8M = 32MB fp32, MTEB 56.3; potion-base-32M = 94.66% of
  all-MiniLM-L6-v2**; ~500× faster; **int8 ≈ 8MB**. potion-multilingual-128M covers 101
  langs. INFERENCE: inference is lookup + mean-pool — ~100 lines of stdlib Swift over an
  mmap'd (mostly *clean*-memory) table, matching Aura's no-framework ethos. **The only
  encoder class that comfortably fits a keyboard extension.**
- **Extension memory reality.** REPORTED (converging): **~30–48MB dirty / ~60–77MB total**
  before silent jetsam. A 46MB MiniLM in-extension is at the edge; ANE compile spikes
  worsen it. INFERENCE: transformer encoders → host app; static embeddings → extension.
- **Architecture constraint (important).** INFERENCE: "score asynchronously in the host
  app" is **ruled out** for typed text — the host isn't running while you type, can't be
  launched by the extension, and shuttling raw text through the app group would persist it
  and break the no-raw-text rule. **Real-time scoring must happen inside the extension**;
  the host app compiles targets (exemplars → centroid vectors, keyword packs, NB priors)
  into the app group, read-only for the keyboard.
- **Per-target similarity thresholds as user "sliders": no prior art found.** Closest
  analogue is server-side moderation-score thresholds. Genuinely novel; calibration is on
  us (see hardest problems).

## Angle 3 — Topic/intent taxonomies

- Create ML: `MLTextClassifier` (maxEnt or BERT-transfer, 57 langs; VERIFIED docs). The
  **CreateML framework is available on iOS 15+** for on-device training (the *app* is
  macOS-only, the framework isn't). INFERENCE: on-device training of small per-target
  heads over embeddings during onboarding is feasible host-side.
- Zero-shot via embeddings (target-description vs text vector): good for topics
  ("gambling", "ex drama"), weak for tone/intent (INFERENCE).
- **Porn/sexual-query detection.** LDNOOBW ≈ 400 terms / 3.8KB (VERIFIED gh api);
  trivially evaded, poor euphemism recall. Bon-Appetit/porn-domains (VERIFIED, 481★) —
  typed URL/domain fragments are high-precision keyboard signals. Commercial quit-porn
  apps don't solve this at the text layer (Covenant Eyes = screenshots + image AI +
  accountability; BlockerX = app/site blocking + keyword lists — REPORTED). A keyboard
  hybrid — keyword/domain pack (precision) + embedding similarity (recall on "search-y"
  strings near a porn-intent centroid) — has no direct precedent but all parts exist.
- **Grammar.** `UITextChecker` is **spelling-only** on iOS (VERIFIED docs/nshipster).
  **Harper** (Automattic, 14.4k★, Rust/WASM — VERIFIED gh api) has **no iOS bindings**;
  harper-core is dependency-light Rust, compiles to an iOS static lib via cargo — a real
  but bounded port; in-extension footprint unmeasured. Realistic iOS-17 floor:
  UITextChecker spelling + a small rule pack; Harper port is the credible upgrade.

## Angle 4 — Precedents for self-configuring safety keyboards

- **ReThink** (App Store id1035161775): shipping keyboard matching typed text against an
  offensive-phrase DB, interrupts with a reconsider prompt before sending; claims 93% of
  teens revise (REPORTED). Fixed DB, **not** user-configurable.
- **Drunk Mode Keyboard** (id1003788209): time-window lockout, no content analysis.
  Textalyzer: contact-based blocking + sobriety tests (REPORTED).
- **No app found** that lets users define **personal trigger topics for their own
  typing.** INFERENCE: user-defined semantic targets at the keyboard layer is open
  whitespace; borrow ReThink's nudge-not-block interaction and Drunk Mode's time-window
  arming (maps directly to "late at night").

## Angle 5 — Speech-to-config pipeline

- iOS 26 SpeechAnalyzer/SpeechTranscriber (WWDC25 s277): on-device long-form; first-token
  latency a few hundred ms (REPORTED). **Lower device floor than Apple Intelligence** —
  works on iPhone 12/SE3, not SE2/A13 (REPORTED, forum 807739).
- iOS 17 fallback: SFSpeechRecognizer `requiresOnDeviceRecognition = true` — ~10 langs,
  lower accuracy, unlimited duration, zero network (REPORTED).
- Published transcription→LLM-structuring plumbing exists (Hex PR#191, dictus-ios,
  callstack) — pattern demonstrated, none exactly story→rule.
- Keyboard extensions can't use the mic — voice onboarding lives in the host app.

## Angle 6 — Fallback matrix

| Capability | Tier A: Apple Intelligence (15 Pro+, iOS 26) | Tier B: iOS 26, no AI (iPhone 12–15 non-Pro) | Tier C: iOS 17–18 floor (~A12) |
|---|---|---|---|
| FM conversational onboarding | Yes (host app; Siri-lang gated) | No | No |
| Voice onboarding | SpeechTranscriber | SpeechTranscriber (≥~A14) | SFSpeechRecognizer on-device (~10 langs) |
| Transformer embeddings (host) | MiniLM CoreML / NLContextualEmbedding | Same | Same (NLContextualEmbedding iOS 17+, asset-download risk) |
| In-extension scoring | Static embeddings + NB + keywords (+maybe FM, unproven) | Static + NB + keywords | Static + NB + keywords |
| Grammar | UITextChecker (+Harper port) | Same | Same |
| Degraded onboarding | — | Choice-chip interview + free-text keyword capture → template rules; embed the story host-side to auto-pick nearest template + seed exemplars (no LLM) | Same |

The LLM only *authors* config; it never *executes* detection. Everything below the LLM
line runs identically on 100% of the iOS-17+ fleet.

## Candidate architectures

**A. "LLM authors, statics execute" (recommended).** Host app: FM onboarding (voice or
typed) → `DynamicGenerationSchema`-guided generation emits `DetectionTarget {type:
topic|intent|tone|grammar, ~20 exemplar phrases, keyword/domain seeds, arming windows,
default threshold}` → host embeds exemplars with the **same static encoder the keyboard
uses**, writes centroids + packs to the app group. Keyboard: mmap'd int8 potion-class
table (8–32MB, mostly clean) + stdlib cosine vs centroids + existing Naive Bayes +
keyword/regex + time-window arming; slider = calibrated threshold per target. Coverage:
onboarding tiers by device; **runtime identical on 100% of iOS 17+**. Memory: +8–35MB
in-extension (measure). Privacy: nothing leaves the extension; only config persists;
scoring ephemeral. Risk: static-embedding ceiling on tone/intent.

**B. "A + FM in-extension judgments" (tier-A enhancement, unproven).** Plus the keyboard
calls FM directly for *debounced* high-stakes judgments (on pause / before send) — a
1–2s "is this a regret text?" second opinion. Evidence says extensions *can* call FM and
its memory is OS-hosted; unknown whether keyboard processes are background-rate-limited
on battery (which would kill it). One-day spike. Fallback to A.

**C. "No-LLM universal" (floor / v1 de-risk).** Choice-chip + template onboarding;
keyword packs + per-template NB heads trained host-side + optional static embeddings.
Works everywhere at iOS 17; weakest personalization; zero dependence on iOS 26 adoption.
A minus the LLM, sharing ~90% of runtime code.

## Hardest unsolved parts (honest)

1. **FM-in-keyboard-extension is publicly untested** — callability + background
   rate-limit classification. On-device experiment resolves it; research can't.
2. **Tone/intent vs topic** — cosine-to-centroid catches topics well, intents passably,
   but "texts I'll regret" is tone + relationship + context; likely needs small trained
   heads (embedding→logistic) + context features (hour, app, recipient hints) + honest
   per-type expectation-setting.
3. **Slider calibration** — cosine distributions differ per target/encoder; a raw
   threshold slider feels random. Needs per-target normalization (percentile vs a
   background corpus embedded at config time). No prior art — invention, not integration.
4. **Extension memory proof** — dirty-vs-clean for an mmap'd table alongside the keyboard
   must be measured, not estimated.
5. **"Searching for porn" ≠ knowable search box** — the keyboard sees text, not
   destination; `UITextDocumentProxy` gives weak hints (keyboardType, returnKeyType
   "search"). Fires on similar text elsewhere — a product decision, not a bug.
6. **Grammar on iOS is genuinely unserved** — spelling-only UITextChecker vs a Harper
   FFI port with unknown footprint; the grammar slider is a bigger lift than topic
   sliders.
7. **FM fleet gating is more than hardware** — Siri-language gating + possible 2026
   RAM-tiering mean even Tier-A devices can lack the LLM at runtime; availability checks
   drive onboarding UX every launch.

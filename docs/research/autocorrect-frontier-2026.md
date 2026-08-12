# Autocorrect frontier — neural + academic (2023–2026), 2026-08-11

Second research pass for #206: the newest/highest-tech techniques, feeding
`autocorrect-master-plan.md`. Tags VERIFIED / REPORTED / INFERENCE. Note: WebSearch was
exhausted session-wide; the strongest evidence is direct source reads (FUTO repo, arXiv
abstract pages, Apple ML-research/docs) — market/frontier claims are REPORTED.

## What a third-party iOS keyboard can and cannot borrow (VERIFIED)

- Apple's system transformer autocorrect (iOS 17+, ~34M-param GPT-2-style per reverse-
  engineering, REPORTED): **no API** for extensions.
- `inlinePredictionType` (iOS 17.0+, VERIFIED docs): app-side trait for the *system*
  keyboard; extensions can't drive or receive it.
- Apple Foundation Models (iOS 26, VERIFIED specs): ~3B params, ~3.7 bpw palletization,
  **30 tok/s on iPhone 15 Pro**, ~0.6ms/prompt-token prefill, swappable 16-bit rank-16
  LoRA (~tens of MB), ~4096-token context (REPORTED); A17 Pro+/iOS 26 only. Callable from
  extensions but background/battery-rate-limited. → viable only as a user-triggered
  "proofread this message" button, never per-keystroke, never baseline.
- `UITextChecker` (classical, +10–20MB) / `UILexicon` (contacts + text-replacements,
  Full-Access-OFF): available; use UILexicon as a signal, avoid UITextChecker as engine.

## FUTO Keyboard — the shipping open blueprint (VERIFIED from source)

futo-org/android-keyboard (AOSP LatinIME fork). The concrete proof of an offline
transformer autocorrect within keyboard constraints:
- **Runtime:** ggml/llama.cpp in `libjni_latinime.so` (`native/jni/src/ggml/…`).
- **Model:** `ml4_q6_k` — GGUF, **Q6_K (~6.5 bpw)**, LLaMA/GPT-style decoder,
  **SentencePiece** subword tokenizer, **2048-token context** (`LLAMA_CONTEXT_SIZE`).
  Exact MB not in repo (INFERENCE: tens of MB).
- **Decoding = constrained token-level autoregressive with logit surgery**
  (`transform_logits`): softmax over vocab, then ban word-separators (mass added onto
  SPACE), ban start-of-word tokens mid-word, apply capitalization masks. A dedicated
  `FEATURE_AUTOCORRECT = "xbu_char_autocorrect_v1"` + `RETURNVAL_AUTOCORRECT` path.
- **Candidate "mixing"** (`char_embed_mixing_v1`): blends up to 4 token candidates with
  weights — fuses typed keystrokes with the LM at the embedding level (how touch evidence
  enters).
- **KV-cache fast-forward** (`transformer_context_fastforward`): each keystroke evaluates
  only new tokens — the trick making per-keystroke transformer tractable.
- **Hybrid, not replacement:** transformer merged into LatinIME `SuggestedWords`
  (`mOriginatesFromTransformerLM`), governed by `BinaryDictTransformerWeightSetting` +
  `AutocorrectThresholdSetting`.
- **Real-time safety valve:** on repeated timeouts sets `transformerDisabled = true`,
  degrades to classical.
- **On-device LoRA fine-tuning** (`AdapterTrainer.kt`, `finetune.cpp`/`train.cpp`,
  `TrainingWorker`) on the user's own history, fully local.
- **Swipe unified with the LM:** a linear encoder projects gesture x/y into the
  transformer's embedding space — the same decoder handles tap and swipe.

**For Aura:** a **~5–20M-param int4/Q4 subword transformer (<20MB) as a rescorer at
word-commit** (KV-cache incremental context) is the neural design that fits the ~50MB
extension ceiling + <16ms bar. Runtime: ggml/GGUF (portable, iOS-17-safe) or Core ML/ANE
(better battery, needs conversion). Full per-keystroke neural decoding is fragile within
the cap — rescoring at commit is the honest fit.

## On-device runtimes vs a ~50–60MB extension cap (INFERENCE)

llama.cpp/ggml (GGUF) — strongest fit, CPU/Metal, FUTO-proven, iOS-17. Core ML — ANE, best
battery/latency, needs conversion. ExecuTorch — good future bet. ONNX Runtime Mobile —
viable. MLX — GPU/Metal, heavy for an *extension* (better for the container app). TFLite/
LiteRT — workable. Under-used sweet spot: **non-autoregressive edit/tagging models**
(LaserTagger/Seq2Edits/FELIX/EdiT5) predict *edits* not regeneration — small/fast, natural
fit for correction; worth evaluating vs a generative rescorer.

## Academic frontier — spatial, decoding, eval (2023–2026)

- **Capacitive-heatmap decoding** (Google, UIST 2024, arXiv:2410.02264, VERIFIED): full
  heatmap vs centroid → **21.4% rel. CER reduction** on Pixel 6 Pro. **Not available to
  iOS third-party keyboards** (no sensor API) — the ceiling OEM keyboards have, we don't.
- **TouchInsight** (ETH/Meta, UIST 2024, arXiv:2410.05940, VERIFIED): emit each touch as a
  **bivariate Gaussian** and **propagate the uncertainty into the LM prior** instead of
  argmin-ing the key. 2.9% uncorrected error / 37 WPM (MR context, but the decoding
  principle is portable from centroid x/y). The cleanest recent formalization of
  "carry the distribution into the search."
- **Gboard WFST decoder** (Ouyang et al., arXiv:1704.03987, 2017, VERIFIED as the
  reference architecture): spatial-FST ∘ lexicon-FST ∘ n-gram-LM-FST, beam-searched under
  strict memory/latency; one framework does literal/autocorrect/completion/next-word/
  post-correction/personalization. No public latency numbers.
- **Spatial personalization** (Gboard, REPORTED): learned per-key offset/covariance from a
  user's recent taps blended with a population prior (the "~800-tap clustering" figure is
  REPORTED, unverified). Posture shifts offsets systematically (REPORTED); implementable
  version = latent-posture inference from the tap stream (open area).
- **Decoding-scale tradeoff:** bounded top-K beam per keystroke (cheap, <16ms) for the
  live path; heavier bounded lattice + rescoring only at commit; full sentence lattices
  only when space-omission/cross-word errors dominate.
- **Eval:** Enron Mobile + Vertanen/MacKenzie phrase sets; synthesize taps from the
  spatial Gaussian across noise levels (+ real-log replay if available); metrics CER/WER/
  KSPC/correction-precision-recall/**false-correction rate**; tune on dev, validate on
  test; robustness regression fixtures.
- **Robustness the literature calls hard:** edge/space-bar spatial mis-modeling (truncated/
  asymmetric distributions, dedicated space model, heavy tails); numbers/punct/emoji
  mid-word (suppress cross-boundary correction, class-based handling); autocap × correction
  (model jointly); commit/undo timing (under-formalized in published work — an open area);
  multilingual/code-switching on-device; fat-finger tails (don't force confident wrong
  corrections on weak evidence).

## Market (REPORTED, not re-verified live)

Gboard: on-device neural LM + spatial model; on-device Gemini Nano for proofread on Pixel;
federated learning + DP. Google "Proofread" (arXiv:2406.04523, VERIFIED it's **server-side
PaLM2-XS**, 85.56% good ratio) — the flagship one-tap fix was *cloud*, not on-device, at
publication. SwiftKey: on-device typing model; rewrite via cloud Copilot. FUTO: the open
leader for fully-offline transformer autocorrect + LoRA + unified swipe. HeliBoard:
classical (no neural) — useful contrast. Typewise/Fleksy: neural/enterprise SDKs.

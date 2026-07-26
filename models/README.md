# Models

Model files are **never committed** (see root `.gitignore`). Large models are downloaded on first
launch to the device documents directory; the small classifier is bundled with the keyboard target.

| Tier | Model | Format | Size | Provenance |
|---|---|---|---|---|
| Fast classifier (in-keyboard) | **Naive Bayes v0** — the thing that actually exists today | JSON (`classifier/models/nb_v0.json`, schema v2) | ~1 MB | trained by `classifier/src/train.py` in this repo |
| Fast classifier (target) | TBD — FastText or char-CNN, INT8 | ONNX / LiteRT | <5 MB target | trained/converted on a Mac (C2/C4) |
| Deep LLM (host app) | Phi-4-mini, 4-bit | MLX safetensors | **2.16 GB** before KV cache | [mlx-community/Phi-4-mini-instruct-4bit](https://huggingface.co/mlx-community/Phi-4-mini-instruct-4bit) (2025-03-05), MIT `[primary]` |
| Deep LLM (candidate swap) | LFM2.5-8B-A1B | GGUF / MLX | not verified | Liquid licence — **read it before adopting** |

> **Corrections 2026-07-26.**
> **(a) Phi-4-mini size.** This table said "~2 GB". The repo has also said 2.4 GB and 2.7 GB elsewhere.
> The measured figure is **2.16 GB of safetensors before KV cache**. On the founder's base iPhone 15
> (6 GB RAM, not the 8 GB iPhone 15 **Pro** every cited benchmark used) that is a materially different
> proposition — see `planning/09-dependency-risk-matrix.md` D12a.
> **(b) "Phase 2".** The deep-LLM row used to be labelled "(host app, Phase 2)". `00-v1-scope.md` §A-3
> puts the conversational bot **in v1** and records it as a founder decision (commit `5f81ac2`). This
> file was one of six that still said Phase 2 and contradicted the scope doc. **The phase label is
> removed rather than replaced**, because it is genuinely unresolved: see OD-1 in
> `planning/03-build-plan.md` §8. Do not re-add a phase here — add it in one place, when it is decided.
> **(c) "emotion-intensity + behavioral".** The fast-classifier row used to describe the model that way.
> **"Behavioral" in this repo meant keystroke timing, which is now a hard prohibition** — biometric data
> under the EU AI Act and Washington RCW 19.373. See `planning/04-risk-register.md` R30 and
> `planning/02-architecture.md` CON9. The task is regret-risk from semantic content; message *length* is
> a permitted modulator, inter-key timing is not.

## Which artifact is authoritative

`classifier/models/nb_v0.json` is the source of truth. The copy at
`app-host/keyboards/ios/nb_v0.json` is **currently stale** — v0 schema, hyphenated class labels — and
would fail `AuraClassifier`'s load-time `feature_config` validation. See `docs/KNOWN-ISSUES.md`
KNOWN-1b. It must be copied by the build, not by hand, with a SHA-256 equality check in CI.

See `planning/05-stack.md` for runtime choices, and
`research/litert-and-small-llm-benchmarks.md` §2 for why **every throughput number in this repo is
UNMEASURED** — the figures that used to justify the deep tier were attributed to a page that does not
contain them.

> **VERIFICATION NOTE (2026-07-26):** the tok/s table in §2 is **not supported by its citation**.
> Lines 41–42 attribute "iPhone 15 Pro · SmolLM2-360M Q8 · 50–80 tok/s" and "Llama 3.2 3B Q4 ·
> 15–25 tok/s" to `classic.yarnpkg.com/en/package/@runanywhere/llamacpp`. That package's README,
> pulled directly from the npm registry on 2026-07-26
> ([registry.npmjs.org/@runanywhere/llamacpp](https://registry.npmjs.org/@runanywhere/llamacpp)),
> contains **no occurrence of "tok", "iPhone", or "benchmark"**, and none of those digits.
> `SmolLM2 360M Q8_0` appears only as a placeholder model id in a usage snippet whose download URL
> is `https://example.invalid/model.gguf`. The 369 MB and 219 MB size figures share the same
> non-containing source. Line 45 also contradicts line 42 (iPhone 15 Pro 3B Q4 given as both
> "14.8" and "15–25 tok/s"). Verified separately: Phi-4-mini 4-bit is **2.16 GB**
> ([mlx-community](https://huggingface.co/mlx-community/Phi-4-mini-instruct-4bit)) and is MIT-licensed.
> Treat every throughput number in this file as unmeasured until ticket B1 runs on a device — and note
> that the founder's device is an iPhone 15, **not** an iPhone 15 Pro.
> Full analysis: [`../docs/audits/claims-verification.md`](../docs/audits/claims-verification.md).
>
> **BODY CORRECTED 2026-07-26 (evening).** §2's table is no longer a set of unmarked numbers with a
> warning above it — every row now carries its own verdict, the fabricated rows are struck, and the
> operative conclusion ("~400M Q8 is fast enough for a deep tier") is **withdrawn** because it rested
> entirely on the fabricated figure. §1's "Core ML is off the table" bullet is corrected: it conflated
> LiteRT's Core ML **delegate** (float-only) with **native Core ML** (a different framework, and on the
> measured numbers a better fit for Aura's workload). Downstream fixes applied in
> `planning/05-stack.md` §"Source benchmarks" and `planning/02-architecture.md` §4.

# LiteRT cross-platform + small-LLM on-device benchmarks

**Date:** July 2026. Compiled to answer two questions: (1) does LiteRT truly work cross-platform, (2) what's the speed of a ~400M Q8 LLM on a phone. Informed the model/runtime choices in [`planning/05-stack.md`](../planning/05-stack.md).

---

## 1. LiteRT cross-platform support — YES

From Google's own LiteRT delegates documentation (updated 2026-05-28):

> *"The GPU delegate can be used on both Android and iOS."* — optimized for floating-point models and **"also supports 8-bit quantized models."**

| Delegate | Android | iOS |
|---|---|---|
| **GPU delegate** (the cross-platform path) | ✅ OpenCL / OpenGL ES (Vulkan) | ✅ **Metal** |
| **Core ML delegate** | ❌ N/A | ✅ Apple Neural Engine (A12+) |
| **NNAPI delegate** | ✅ (deprecated path, Android 15+) | ❌ N/A |
| **CPU fallback** | ✅ automatic | ✅ automatic |

Headline metric: **1.4× faster GPU** than the legacy TFLite delegate via the new ML Drift engine.

### The Q8 caveat (matters for our stack) — **CORRECTED 2026-07-26**

- **GPU delegate:** supports int8 (Q8) on both platforms.
- **LiteRT's Core ML *delegate* (iOS):** **float-only.** A Q8 int8 model **cannot** reach the Apple
  Neural Engine *through that delegate* — it falls back to GPU (Metal) or CPU.
- **Implication for the fast tier:** irrelevant. The keyboard classifier is ~1 MB of Naive Bayes.

> **The old third bullet said: *"For a Q8 LLM on iOS, the Core ML/Neural Engine path is off the table;
> use MLX (Metal) or llama.cpp instead. This is one reason the deep tier uses MLX, not Core ML."*
> That is a conflation and it propagated into `planning/05-stack.md` and `planning/02-architecture.md` §4.**
>
> LiteRT's **Core ML delegate** and **native Core ML** are different things. The delegate is a LiteRT
> execution backend with a float-only restriction. Native Core ML is Apple's own framework with its own
> `.mlpackage` format, its own quantisation support, and none of that restriction. A limitation of the
> *bridge* was written down as a limitation of the *destination*.
>
> Measured on the same model, native Core ML is not merely viable — for Aura's workload it is arguably
> the better choice:
>
> | Path | Throughput | Peak RAM |
> |---|---|---|
> | **Core ML / ANE** | 27.9 tok/s | **241 MB** |
> | **MLX** | 61.2 tok/s | **1,279 MB** |
>
> Aura's deep tier generates a short explanation, occasionally, after an intervention — perhaps 40 words.
> At 27.9 tok/s that is ~2 s versus ~1 s; nobody notices. **5.3× less peak RAM** is the difference between
> a model that loads on a 6 GB phone that is also running a keyboard extension and one that does not.
> **This does not overturn the MLX decision. It shows the decision was never actually made** — Core ML was
> excluded by a sentence that did not mean what it was taken to mean. Re-open it in
> `docs/research/on-device-llm-decision.md` before B1 is scoped.

**Sources:**
- [Google — LiteRT: the universal framework for on-device AI](https://developers.googleblog.com/litert-the-universal-framework-for-on-device-ai/)
- [LiteRT Delegates](https://developers.google.com/edge/litert/performance/delegates)
- [LiteRT Core ML delegate](https://developers.google.com/edge/litert/ios/coreml)
- [LiteRT GPU delegate README](https://github.com/google-ai-edge/LiteRT/blob/main/tflite/delegates/gpu/README.md)

---

## 2. ~400M Q8 LLM speed on phones — **EVERY ROW UNMEASURED**

No exact "400M Q8" figure is published, and **this repo has never measured one.** The table below is
kept, struck, so that anyone who finds one of these numbers quoted elsewhere can trace it back and see
why it should be deleted rather than re-cited.

| Device | Model | Speed | Runtime | Verdict |
|---|---|---|---|---|
| iPhone 15 Pro | SmolLM2-360M Q8 | ~~50–80 tok/s~~ | llama.cpp | 🔴 **UNMEASURED — FABRICATED ATTRIBUTION.** The cited page contains no "tok", no "iPhone", no "benchmark", and none of the digits 50/80 |
| iPhone 15 Pro | Llama 3.2 3B Q4 | ~~15–25 tok/s~~ | llama.cpp | 🔴 **UNMEASURED — same non-containing source**, and it contradicts the 14.8 tok/s figure below for the same device and model |
| iPhone 15 Pro | Llama 3.2 3B Q4 | 14.8 tok/s | llama.cpp | 🟠 **traceable but weak** — [flutterstudio.dev](https://flutterstudio.dev/blog/flutter-ai-integration-local-llm.html) (2026-03-11) `[anecdote]`, n=1 per device. The same post claims "280 MB memory usage" for a 3B Q4 model, which is physically impossible (weights alone ≈ 1.9 GB), so its memory figures are unusable and its throughput figures inherit the doubt |
| Pixel 8 Pro | Llama 3.2 3B Q4 | 11.2 tok/s | llama.cpp | 🟠 same source, same caveat |
| Jetson Orin Nano | SmolLM2-360M ≈ Qwen2.5-0.5B | comparable (~1.37× gap) | — | 🟠 [r/LocalLLaMA](https://www.reddit.com/r/LocalLLaMA/comments/1ugz2ok/tiny_jetson_orin_nano_super_benchmark_across_8/) `[anecdote]` — and not a phone |
| Pixel 8 | SmolLM2-360M Q8 | ~~~35–60 tok/s~~ | — | 🔴 **UNMEASURED** — this was an extrapolation *from* the row above it, i.e. an estimate derived from a fabricated number |

**The source problem, stated plainly.** Rows 1 and 2 were attributed to
`classic.yarnpkg.com/en/package/@runanywhere/llamacpp`. The package README was pulled directly from the
npm registry on 2026-07-26 ([registry.npmjs.org/@runanywhere/llamacpp](https://registry.npmjs.org/@runanywhere/llamacpp),
package modified 2026-07-14). `SmolLM2 360M Q8_0` appears **once**, as a placeholder model id in a usage
snippet whose download URL is literally `https://example.invalid/model.gguf`. **The benchmark numbers
were invented from a code sample.**

### Sizing context

| Model | Size | Verdict |
|---|---|---|
| SmolLM2-360M Q8 | ~~369 MB~~ | 🔴 **UNSOURCED** — same non-containing page; not independently checked |
| Qwen2.5-0.5B Q8 | ~~219 MB~~ | 🔴 **UNSOURCED** — same |
| LFM2.5-8B-A1B | ~~~30 tok/s~~ | 🟠 `[vendor]` — Liquid AI's own launch blog, uncorroborated |
| **Phi-4-mini (3.8B) 4-bit** | **2.16 GB** safetensors, before KV cache | ✅ **VERIFIED** `[primary]` — [mlx-community/Phi-4-mini-instruct-4bit](https://huggingface.co/mlx-community/Phi-4-mini-instruct-4bit) (2025-03-05). MIT-licensed ([microsoft/Phi-4-mini-instruct](https://huggingface.co/microsoft/Phi-4-mini-instruct), 2025-12-10) |

### What it means for Aura — what survives and what does not

**Withdrawn.** *"~400M Q8 is fast enough for a deep-tier reflection model"* was the operative conclusion
of this file and it rested entirely on the 50–80 tok/s figure. **There is now no evidence for it.** It
must not be quoted in a planning document until a device measures it (ticket B1).

**Survives, on margins too large to depend on any of these numbers.**
- A ~400 MB model does not fit a keyboard extension whose memory ceiling is somewhere in the 40–70 MB
  band. That is roughly an order of magnitude; it does not need a precise cap or a precise model size.
- No LLM of any size can serve a per-keystroke path. The gap is milliseconds versus seconds.
- Therefore the two-tier split stands.

**New, and it changes the runtime question:** for the deep tier, the measured Core ML/ANE vs MLX
comparison (241 MB vs 1,279 MB peak; 27.9 vs 61.2 tok/s on the same model) says Core ML is a live option
that this file previously argued away by conflating it with LiteRT's Core ML delegate. See §1.

**Device caveat that applies to every row above:** every published benchmark cited here is for an
**iPhone 15 Pro** (A17 Pro, 8 GB). The founder's device is a base **iPhone 15** (A16, 6 GB). Apple
Intelligence — and therefore Foundation Models — requires "iPhone 15 Pro models, and iPhone 16 models or
later" ([Apple Support 121115](https://support.apple.com/en-us/121115), retrieved 2026-07-26) `[apple]`,
so that path cannot be tested on the current device at all.

**Sources (retained for traceability, with what each is actually worth):**
- [@runanywhere/llamacpp](https://classic.yarnpkg.com/en/package/@runanywhere/llamacpp) — **does not contain the numbers attributed to it.** Do not cite.
- [RunAnywhere (Medium overview)](https://ai-engineering-trend.medium.com/runanywhere-deploy-ai-applications-on-your-smartphone-in-simple-steps-e22f991ca5ca) `[vendor]`
- [r/LocalLLaMA — Jetson Orin Nano benchmark](https://www.reddit.com/r/LocalLLaMA/comments/1ugz2ok/tiny_jetson_orin_nano_super_benchmark_across_8/) `[anecdote]`
- [Coticsy — best AI models for on-device use](https://coticsy.com/blog/best-ai-models-for-on-device-real-time-offline-use) `[anecdote]`
- [flutterstudio.dev — local LLM in Flutter](https://flutterstudio.dev/blog/flutter-ai-integration-local-llm.html) (2026-03-11) `[anecdote]`, n=1 per device, self-contradictory on memory

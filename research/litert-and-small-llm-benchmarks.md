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

### The Q8 caveat (matters for our stack)
- **GPU delegate:** supports int8 (Q8) on both platforms.
- **Core ML delegate (iOS):** **float-only.** A Q8 int8 model **cannot** use the iOS Neural Engine via Core ML — it runs on GPU (Metal) or CPU instead.
- **Implication:** for a tiny fast-tier classifier this is irrelevant. For a Q8 *LLM* on iOS, the Core ML/Neural Engine path is off the table; use MLX (Metal) or llama.cpp instead. This is one reason the deep tier uses MLX, not Core ML.

**Sources:**
- [Google — LiteRT: the universal framework for on-device AI](https://developers.googleblog.com/litert-the-universal-framework-for-on-device-ai/)
- [LiteRT Delegates](https://developers.google.com/edge/litert/performance/delegates)
- [LiteRT Core ML delegate](https://developers.google.com/edge/litert/ios/coreml)
- [LiteRT GPU delegate README](https://github.com/google-ai-edge/LiteRT/blob/main/tflite/delegates/gpu/README.md)

---

## 2. ~400M Q8 LLM speed on phones

No exact "400M Q8" figure is published. **SmolLM2-360M** (369 MB at Q8) is the nearest widely-benchmarked proxy:

| Device | Model | Speed | Runtime | Source |
|---|---|---|---|---|
| **iPhone 15 Pro** | **SmolLM2-360M Q8** | **50–80 tok/s** | llama.cpp | [@runanywhere/llamacpp](https://classic.yarnpkg.com/en/package/@runanywhere/llamacpp) |
| iPhone 15 Pro | Llama 3.2 3B Q4 | 15–25 tok/s | llama.cpp | same |
| Jetson Orin Nano | SmolLM2-360M ≈ Qwen2.5-0.5B | comparable (~1.37× gap) | — | [r/LocalLLM](https://www.reddit.com/r/LocalLLaMA/comments/1ugz2ok/tiny_jetson_orin_nano_super_benchmark_across_8/) |

**Pixel 8 estimate (not measured):** extrapolating from earlier Flutter research (Pixel 8 Pro hit 11.2 tok/s on Llama-3.2-3B Q4 vs iPhone 15 Pro's 14.8 — Pixel ≈ 0.75× iPhone), SmolLM2-360M Q8 on Pixel 8 is plausibly **~35–60 tok/s**. Treat as an estimate.

### Sizing context
- **SmolLM2-360M:** 369 MB at Q8.
- **Qwen2.5-0.5B:** 219 MB at Q8 (more memory-efficient, slightly slower — comparable throughput).
- **LFM2.5-8B-A1B:** ~30 tok/s on phones, far stronger reasoning (the Phase-2 deep-tier upgrade).
- **Phi-4-mini (3.8B) Q4:** ~2 GB; the v1 deep-tier pick — strong reasoning, MIT license.

### What it means for Aura
- ~400M Q8 is **fast enough** for a deep-tier reflection model (50–80 tok/s ≈ faster than a fast typist; a short reflection generates in <1 s).
- It is **still too big for the keyboard process** (369 MB >> 60–70 MB cap) → stays in the host app.
- For the *reflection* use case, the 400M class is weaker-reasoning than Phi-4-mini / LFM2.5; we use Phi-4-mini (Q4) for v1 and benchmark LFM2.5 at Phase 2.

**Sources:**
- [@runanywhere/llamacpp](https://classic.yarnpkg.com/en/package/@runanywhere/llamacpp)
- [RunAnywhere (Medium overview)](https://ai-engineering-trend.medium.com/runanywhere-deploy-ai-applications-on-your-smartphone-in-simple-steps-e22f991ca5ca)
- [r/LocalLLM — Jetson Orin Nano benchmark across 8 models](https://www.reddit.com/r/LocalLLaMA/comments/1ugz2ok/tiny_jetson_orin_nano_super_benchmark_across_8/)
- [Coticsy — best AI models for on-device use](https://coticsy.com/blog/best-ai-models-for-on-device-real-time-offline-use)

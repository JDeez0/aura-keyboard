# Models

Model files are **never committed** (see root `.gitignore`). They are downloaded on first launch to the device documents directory.

| Tier | Model | Format | Approx size | Source |
|---|---|---|---|---|
| Fast classifier (in-keyboard) | TBD — emotion-intensity + behavioral | ONNX / LiteRT | ~10-30 MB | trained/converted in dev |
| Deep LLM (host app, Phase 2) | Phi-4-mini (Q4) → LFM2.5-8B-A1B (swap-in) | GGUF / MLX | ~2 GB | HuggingFace |

See `planning/05-stack.md`.

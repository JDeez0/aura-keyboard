# Aura Content Classifier — training pipeline

**Goal (planning/06-classifier-design.md):** a content classifier that reads what the user is typing and scores **escalation / regret-risk** (`neutral / escalating / high-regret-risk`), to nudge before they send a message they'll regret. **Content is the signal** — not typing speed.

**Constraint:** this environment has **Python 3.13 stdlib only** (no pip, no root). So the v0 pipeline is **pure-stdlib** — a multinomial Naive Bayes over word + char-ngram features. This is a legitimate baseline; FastText/char-CNN (C2) should beat it and will be a drop-in swap once run on a machine with pip.

## Layout
```
classifier/
├── README.md                 ← this
├── data/
│   ├── seed_exemplars.jsonl  ← hand-authored seed examples (3 classes, dialect-balanced)
│   └── train.jsonl / test.jsonl (generated)
├── src/
│   ├── generate_dataset.py   ← expand seeds into a labeled dataset
│   ├── featurize.py          ← word + char-ngram tokenizer
│   ├── train.py              ← multinomial NB trainer + metrics
│   ├── bias_audit.py         ← dialect-stratified eval (SHIP-BLOCKER per H2/C3)
│   └── predict.py            ← CLI + the inference object to port to Swift
├── models/                   ← trained model JSON (committed; tiny)
└── notebooks/                ← (later) richer exploration
```

## Run
```
python3 src/generate_dataset.py     # → data/train.jsonl, data/test.jsonl
python3 src/train.py                 # → models/nb_v0.json + prints metrics
python3 src/bias_audit.py            # → prints per-dialect F1/trigger-rate
python3 src/predict.py "you always do this to me and i swear im done"   # → label + score
```

## v0 baseline (honest) — pure-stdlib NB, 65 hand-authored seeds
| metric | value | read |
|---|---|---|
| Test macro-F1 | **0.626** | real generalization gap (train=1.0) — expected with 65 seeds |
| `high-regret-risk` precision / recall | 1.00 / 0.38 | cautious on the worst class; OK for a precision-first nudge, but recall too low |
| `escalating` F1 | 0.60 | — |
| `neutral` F1 | 0.73 | — |
| **Neutral false-nudge rate** @ prob≥0.5 | **28.6%** | **too high — chronic misfires erode trust; target <10%** |
| Model size | 262 KB | trivially ports to Swift |

**These are honest v0 numbers, not production targets.** The gap to acceptable (precision ≥0.7, neutral FP <10%) closes via:
1. **More + better data** (the real lever) — LLM synthetic generation on a Mac + dialect-balanced expansion, target ~5–10k examples (C1).
2. **FastText/char-CNN upgrade** (C2) — should beat NB.
3. **Operating-point tuning** — the nudge threshold and debounce (06 §6) move the FP/recall tradeoff.

## What "good" looks like (acceptance — *not yet met*)
- Held-out **precision ≥ 0.7** at the chosen operating point (false positives are cheap — the intervention is a dismissable nudge — but chronic misfires erode trust).
- **Neutral false-nudge rate < 10%.**
- **Bias gate:** no dialect triggers >1.3× the baseline trigger rate at fixed precision. If it fails → CFA/reweighting and re-eval (C3).
- Model JSON <1 MB; inference <1 ms on a phone (NB is trivially fast).

## Porting to Swift (Phase-1 C4)
`models/nb_v0.json` is a small JSON of log-priors + per-class feature log-likelihoods. The Swift port is ~60 lines (load JSON, featurize input identically, dot-product). No ONNX/LiteRT needed for NB — that's for the transformer/char-CNN upgrade path.

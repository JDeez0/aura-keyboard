#!/usr/bin/env python3
"""Emit everything the Swift side needs besides the .mlpackage, and calibrate
the raw sigmoid into the 0...1 the rule language expects."""
import json, os, hashlib, numpy as np, torch
from transformers import AutoTokenizer
S = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(S, "coreml"); os.makedirs(OUT, exist_ok=True)
tok = AutoTokenizer.from_pretrained("sentence-transformers/all-MiniLM-L6-v2")
ck = torch.load(f"{S}/ckpt/minilm_pruned.pt", map_location="cpu")
keep = ck["keep"]
inv = {i: t for t, i in tok.get_vocab().items()}

# --- vocabulary the Swift WordPiece tokenizer loads ------------------------
vocab = {inv[o]: n for n, o in enumerate(keep)}
meta = {
    "format": "wordpiece",
    "lowercase": True,
    "strip_accents": True,
    "max_input_chars_per_word": 100,
    "unk_token": "[UNK]", "cls_token": "[CLS]", "sep_token": "[SEP]", "pad_token": "[PAD]",
    "max_sequence_length": 64,
    "vocab_size": len(keep),
    "source_model": "sentence-transformers/all-MiniLM-L6-v2 (apache-2.0), vocabulary pruned",
}
json.dump({"meta": meta, "vocab": vocab}, open(f"{OUT}/hostility_vocab.json", "w"))
print(f"wrote hostility_vocab.json  ({os.path.getsize(f'{OUT}/hostility_vocab.json')/1e6:.2f} MB, "
      f"{len(vocab)} tokens)")

# --- calibration -----------------------------------------------------------
# RuleConfig exposes hostility as a slider over 0.50...1.0 and
# PersonalCalibration thresholds it, so a threshold has to mean a predictable
# interruption rate. Publish the mapping rather than leaving it implicit.
sc = json.load(open(f"{S}/scores/minilm_pruned.json"))["scores"]
def rid(s): return int(hashlib.sha256(s.encode()).hexdigest()[:8], 16)
def held(b):
    t = [json.loads(l)["text"] for l in open(f"{S}/bench/{b}.jsonl") if l.strip()]
    m = np.array([rid(x) % 5 == 0 for x in t])
    return np.array(sc[b])[m]
ordn, warm, host = held("sms_ordinary"), held("ge_warm"), held("ge_hostile_core")
print("\nthreshold -> what it actually costs and buys (held-out):")
print(f"{'thr':>6}{'% ordinary flagged':>20}{'% warm flagged':>16}{'% hostility caught':>20}")
table = []
for thr in (0.10, 0.20, 0.30, 0.40, 0.50, 0.60, 0.70, 0.80, 0.90):
    row = dict(threshold=thr,
               ordinary_rate=float((ordn >= thr).mean()),
               warm_rate=float((warm >= thr).mean()),
               hostility_recall=float((host >= thr).mean()))
    table.append(row)
    print(f"{thr:>6.2f}{row['ordinary_rate']*100:>19.1f}%{row['warm_rate']*100:>15.1f}%"
          f"{row['hostility_recall']*100:>19.1f}%")
json.dump({"operating_points": table,
           "note": "Held-out 20%. ordinary = UCI SMS ham, a 2011 Singapore/UK corpus "
                   "that is NOT the target population -- see issue #239."},
          open(f"{OUT}/hostility_calibration.json", "w"), indent=2)
print("\nwrote hostility_calibration.json")

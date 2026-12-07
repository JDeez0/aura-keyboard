#!/usr/bin/env python3
"""Fine-tune a keyboard-sized encoder into a hostility scalar, and score the
benchmark with it. Everything is evaluated on the held-out 20% only."""
import json, os, sys, math, time, hashlib, numpy as np, torch
import torch.nn as nn
from torch.utils.data import Dataset, DataLoader
from transformers import AutoTokenizer, AutoModel, get_cosine_schedule_with_warmup

SCRATCH = os.path.dirname(os.path.abspath(__file__))
torch.set_num_threads(8)
torch.manual_seed(0)

MODEL_ID = sys.argv[1] if len(sys.argv) > 1 else "sentence-transformers/all-MiniLM-L6-v2"
TAG      = sys.argv[2] if len(sys.argv) > 2 else "minilm_ft"
EPOCHS   = int(os.environ.get("EPOCHS", 2))
MAXLEN   = 96
BS       = 32

rows = [json.loads(l) for l in open(f"{SCRATCH}/train/all.jsonl") if l.strip()]
tr = [r for r in rows if r["split"] == "train"]
print(f"train {len(tr)}  test {len(rows)-len(tr)}", flush=True)

tok = AutoTokenizer.from_pretrained(MODEL_ID)

class DS(Dataset):
    def __init__(self, rs): self.rs = rs
    def __len__(self): return len(self.rs)
    def __getitem__(self, i): return self.rs[i]["text"], float(self.rs[i]["label"])

def collate(b):
    txt, y = zip(*b)
    e = tok(list(txt), truncation=True, max_length=MAXLEN, padding=True, return_tensors="pt")
    return e, torch.tensor(y)

class Scorer(nn.Module):
    def __init__(self, mid):
        super().__init__()
        self.enc = AutoModel.from_pretrained(mid)
        h = self.enc.config.hidden_size
        self.head = nn.Linear(h, 1)
    def forward(self, e):
        out = self.enc(**e).last_hidden_state
        m = e["attention_mask"].unsqueeze(-1).float()
        pooled = (out * m).sum(1) / m.sum(1).clamp(min=1e-9)   # mean pooling
        return self.head(pooled).squeeze(-1)

model = Scorer(MODEL_ID)
n = sum(p.numel() for p in model.parameters())
print(f"params {n/1e6:.1f}M -> int8 approx {n/1e6:.0f}MB", flush=True)

dl = DataLoader(DS(tr), batch_size=BS, shuffle=True, collate_fn=collate)
opt = torch.optim.AdamW(model.parameters(), lr=3e-5, weight_decay=0.01)
steps = len(dl) * EPOCHS
sch = get_cosine_schedule_with_warmup(opt, int(0.06*steps), steps)
lossf = nn.BCEWithLogitsLoss()

model.train(); t0 = time.time(); step = 0
for ep in range(EPOCHS):
    for e, y in dl:
        opt.zero_grad()
        loss = lossf(model(e), y)
        loss.backward()
        torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        opt.step(); sch.step(); step += 1
        if step % 50 == 0:
            el = time.time()-t0
            print(f"  ep{ep} step {step}/{steps} loss {loss.item():.4f} "
                  f"{el:.0f}s eta {el/step*(steps-step):.0f}s", flush=True)

model.eval()
BUCKETS = ["ge_hostile_core","ge_hostile_mild","ge_warm","ge_neutral",
           "sms_ordinary","authored_pos","repo_real_holdout"]
@torch.no_grad()
def score(texts, bs=128):
    out = []
    for i in range(0, len(texts), bs):
        e = tok(texts[i:i+bs], truncation=True, max_length=MAXLEN, padding=True, return_tensors="pt")
        out.extend(torch.sigmoid(model(e)).tolist())
    return out

res = {"model": MODEL_ID + " [FINE-TUNED]", "params": n, "scores": {}}
for b in BUCKETS:
    txt = [json.loads(l)["text"] for l in open(f"{SCRATCH}/bench/{b}.jsonl") if l.strip()]
    res["scores"][b] = score(txt)
    print(f"  scored {b}", flush=True)
json.dump(res, open(f"{SCRATCH}/scores/{TAG}.json", "w"))
os.makedirs(f"{SCRATCH}/ckpt", exist_ok=True)
torch.save(model.state_dict(), f"{SCRATCH}/ckpt/{TAG}.pt")
print("saved", TAG)

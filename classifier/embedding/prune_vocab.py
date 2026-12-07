#!/usr/bin/env python3
"""Vocabulary pruning for the fine-tuned MiniLM-L6 hostility model (#235).

51.6% of MiniLM-L6's parameters are the word-embedding table (30,522 x 384 =
11.7M of 22.7M). Most of those rows are for tokens nobody types into a
keyboard. Dropping unused rows changes NOTHING for text that only uses kept
tokens, so the entire question is coverage on text the pruning never saw.

Discipline: the keep-set is decided from TRAINING text only, then coverage and
AUC are measured on the held-out 20%. Deciding the vocabulary from the test set
would guarantee a coverage number that cannot fail.
"""
import json, os, sys, hashlib, collections, numpy as np, torch
import torch.nn as nn
from transformers import AutoTokenizer, AutoModel

S = os.path.dirname(os.path.abspath(__file__))
MODEL_ID = "sentence-transformers/all-MiniLM-L6-v2"
torch.set_num_threads(8)

tok = AutoTokenizer.from_pretrained(MODEL_ID)

class Scorer(nn.Module):
    def __init__(self, mid):
        super().__init__()
        self.enc = AutoModel.from_pretrained(mid)
        self.head = nn.Linear(self.enc.config.hidden_size, 1)
    def forward(self, e):
        out = self.enc(**e).last_hidden_state
        m = e["attention_mask"].unsqueeze(-1).float()
        return self.head((out*m).sum(1)/m.sum(1).clamp(min=1e-9)).squeeze(-1)

model = Scorer(MODEL_ID)
model.load_state_dict(torch.load(f"{S}/ckpt/minilm_ft.pt", map_location="cpu"))
model.eval()

def rid(s): return int(hashlib.sha256(s.encode()).hexdigest()[:8], 16)
rows = [json.loads(l) for l in open(f"{S}/train/all.jsonl") if l.strip()]
train_txt = [r["text"] for r in rows if r["split"] == "train"]

# ---- keep-set from TRAINING text only -------------------------------------
cnt = collections.Counter()
for t in train_txt:
    cnt.update(tok(t, truncation=True, max_length=128)["input_ids"])

V = model.enc.embeddings.word_embeddings.weight.shape[0]
specials = set(tok.all_special_ids)
# every single-character and short-subword token stays, whatever the counts say:
# they are WordPiece's fallback path, and without them an unseen word degrades
# to [UNK] instead of decomposing into pieces.
fallback = {i for t_, i in tok.get_vocab().items()
            if len(t_.replace("##", "")) <= 2 or t_.startswith("[unused")}
print(f"full vocab {V}")
for thresh in (1, 2, 3, 5):
    keep = {i for i, c in cnt.items() if c >= thresh} | specials | fallback
    print(f"  min count {thresh}: keep {len(keep)} ({len(keep)/V:.1%})")

KEEP_MIN = 2
keep = sorted({i for i, c in cnt.items() if c >= KEEP_MIN} | specials | fallback)
old2new = {o: n for n, o in enumerate(keep)}
unk = tok.unk_token_id
print(f"\nchosen: min count {KEEP_MIN} -> {len(keep)} tokens ({len(keep)/V:.1%})")

# ---- coverage on HELD-OUT text --------------------------------------------
test_txt = [r["text"] for r in rows if r["split"] == "test"]
tot = miss = 0
for t in test_txt:
    for i in tok(t, truncation=True, max_length=128)["input_ids"]:
        tot += 1
        if i not in old2new: miss += 1
print(f"held-out token coverage: {1-miss/tot:.4%}  ({miss}/{tot} tokens fall back to [UNK])")

# ---- build the pruned model ------------------------------------------------
emb = model.enc.embeddings.word_embeddings.weight.data
pruned = emb[torch.tensor(keep)].clone()
before = sum(p.numel() for p in model.parameters())
model.enc.embeddings.word_embeddings = nn.Embedding(len(keep), emb.shape[1])
model.enc.embeddings.word_embeddings.weight.data = pruned
after = sum(p.numel() for p in model.parameters())
print(f"\nparams {before/1e6:.2f}M -> {after/1e6:.2f}M  ({after/before:.1%})")
print(f"int8 on disk approx {before/1e6:.1f}MB -> {after/1e6:.1f}MB")

# ---- evaluate the pruned model on the benchmark ---------------------------
def remap(ids): return [old2new.get(i, old2new.get(unk, 0)) for i in ids]
@torch.no_grad()
def score(texts, bs=128):
    out = []
    for i in range(0, len(texts), bs):
        chunk = texts[i:i+bs]
        enc = tok(chunk, truncation=True, max_length=128, padding=True)
        ids = torch.tensor([remap(x) for x in enc["input_ids"]])
        am = torch.tensor(enc["attention_mask"])
        out.extend(torch.sigmoid(model({"input_ids": ids, "attention_mask": am})).tolist())
    return out

BUCK = ["ge_hostile_core","ge_hostile_mild","ge_warm","ge_neutral",
        "sms_ordinary","authored_pos","repo_real_holdout"]
res = {"model": "MiniLM-L6 fine-tuned, vocab-pruned", "params": after, "scores": {}}
for b in BUCK:
    txt = [json.loads(l)["text"] for l in open(f"{S}/bench/{b}.jsonl") if l.strip()]
    res["scores"][b] = score(txt)
json.dump(res, open(f"{S}/scores/minilm_pruned.json", "w"))
torch.save({"state": model.state_dict(), "keep": keep}, f"{S}/ckpt/minilm_pruned.pt")
json.dump({"keep": keep, "min_count": KEEP_MIN}, open(f"{S}/ckpt/pruned_vocab.json", "w"))
print("saved minilm_pruned")

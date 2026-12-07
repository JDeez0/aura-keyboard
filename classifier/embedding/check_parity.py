#!/usr/bin/env python3
"""The exported graph must be the model that was measured, not a lookalike.
Compare the hand-written forward against the transformers reference on the
whole benchmark."""
import json, os, sys, math, hashlib, numpy as np, torch, torch.nn as nn, torch.nn.functional as F
from transformers import AutoTokenizer, AutoModel
S = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, S)
torch.set_num_threads(8)
MODEL_ID = "sentence-transformers/all-MiniLM-L6-v2"
MAXLEN, HEADS = 64, 12
ck = torch.load(f"{S}/ckpt/minilm_pruned.pt", map_location="cpu")
keep, sd = ck["keep"], ck["state"]
cfg = AutoModel.from_pretrained(MODEL_ID).config
H, L, I = cfg.hidden_size, cfg.num_hidden_layers, cfg.intermediate_size
DH = H // HEADS
def P(k): return sd[k]

class Ref(nn.Module):                       # transformers path
    def __init__(self):
        super().__init__()
        self.enc = AutoModel.from_pretrained(MODEL_ID)
        self.enc.embeddings.word_embeddings = nn.Embedding(len(keep), H)
        self.head = nn.Linear(H, 1)
        self.load_state_dict(sd)
    def forward(self, ids, am):
        o = self.enc(input_ids=ids, attention_mask=am).last_hidden_state
        m = am.unsqueeze(-1).float()
        return torch.sigmoid(self.head((o*m).sum(1)/m.sum(1).clamp(min=1e-9)).squeeze(-1))

exec(open(f"{S}/export_coreml.py").read().split("class Hostility")[1].split("m = Hostility()")[0]
     .join(["class Hostility", ""]), globals())
mine = Hostility().eval(); ref = Ref().eval()

tok = AutoTokenizer.from_pretrained(MODEL_ID)
o2n = {o: n for n, o in enumerate(keep)}
def rid(s): return int(hashlib.sha256(s.encode()).hexdigest()[:8], 16)
BUCK = ["ge_hostile_core","ge_warm","ge_neutral","sms_ordinary","authored_pos"]
def auc(p,n):
    lab=np.r_[np.ones(len(p)),np.zeros(len(n))]; s=np.r_[p,n]
    o=np.argsort(s); r=np.empty(len(s)); r[o]=np.arange(1,len(s)+1)
    return (r[lab==1].sum()-len(p)*(len(p)+1)/2)/(len(p)*len(n))

allmine, allref, sc = [], [], {}
with torch.no_grad():
    for b in BUCK:
        txt = [json.loads(l)["text"] for l in open(f"{S}/bench/{b}.jsonl") if l.strip()]
        txt = [t for t in txt if rid(t) % 5 == 0]
        a, r_ = [], []
        for t in txt:
            e = tok(t, truncation=True, max_length=MAXLEN, padding="max_length")
            ids = torch.tensor([[o2n.get(i, o2n[tok.unk_token_id]) for i in e["input_ids"]]])
            am = torch.tensor([e["attention_mask"]])
            a.append(mine(ids, am).item()); r_.append(ref(ids, am).item())
        sc[b] = np.array(a); allmine += a; allref += r_
d = np.abs(np.array(allmine) - np.array(allref))
print(f"parity vs transformers reference over {len(d)} held-out messages")
print(f"  max abs diff  {d.max():.2e}")
print(f"  mean abs diff {d.mean():.2e}")
print(f"\nrewritten forward, MAXLEN=64, on the same held-out set:")
print(f"  AUC hostility vs warmth   {auc(sc['ge_hostile_core'], sc['ge_warm']):.3f}")
print(f"  AUC our-seeds vs warmth   {auc(sc['authored_pos'],    sc['ge_warm']):.3f}")
tau = np.quantile(sc["sms_ordinary"], 0.95)
print(f"  catch real hostility      {(sc['ge_hostile_core']>=tau).mean()*100:.1f}%")
print(f"  false alarm on warm       {(sc['ge_warm']>=tau).mean()*100:.1f}%")

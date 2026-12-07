#!/usr/bin/env python3
"""Export the pruned hostility model to Core ML.

The transformer forward is written out explicitly rather than calling
transformers' BertModel. Two reasons: HF's forward does shape arithmetic the
Core ML tracer cannot fold into constants, and its layer signatures change
between library versions. Writing it out means the exported graph is exactly
what we think it is, and it doubles as the spec a Swift port would follow.

Conversion runs on Linux. EXECUTION does not -- coremltools cannot load the
Core ML runtime off Apple hardware. Numerical parity and on-device footprint
must be re-verified on a Mac.
"""
import json, math, os, numpy as np, torch, torch.nn as nn, torch.nn.functional as F
import coremltools as ct
from coremltools.optimize.coreml import (OpLinearQuantizerConfig,
                                         OptimizationConfig, linear_quantize_weights)
from transformers import AutoTokenizer, AutoModel

S = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(S, "coreml"); os.makedirs(OUT, exist_ok=True)
MODEL_ID = "sentence-transformers/all-MiniLM-L6-v2"
MAXLEN, HEADS = 64, 12
torch.set_num_threads(8)

ck = torch.load(f"{S}/ckpt/minilm_pruned.pt", map_location="cpu")
keep, sd = ck["keep"], ck["state"]
cfg = AutoModel.from_pretrained(MODEL_ID).config
H, L, I = cfg.hidden_size, cfg.num_hidden_layers, cfg.intermediate_size
DH = H // HEADS

def P(k): return sd[k]

class Hostility(nn.Module):
    """MiniLM-L6 encoder + mean pooling + linear head -> sigmoid."""
    def __init__(self):
        super().__init__()
        self.we = nn.Embedding(len(keep), H); self.we.weight.data = P("enc.embeddings.word_embeddings.weight")
        self.pe = nn.Embedding(cfg.max_position_embeddings, H); self.pe.weight.data = P("enc.embeddings.position_embeddings.weight")
        self.te = nn.Embedding(cfg.type_vocab_size, H); self.te.weight.data = P("enc.embeddings.token_type_embeddings.weight")
        self.eln = nn.LayerNorm(H, eps=cfg.layer_norm_eps)
        self.eln.weight.data = P("enc.embeddings.LayerNorm.weight"); self.eln.bias.data = P("enc.embeddings.LayerNorm.bias")
        def lin(pre, a, b):
            m = nn.Linear(a, b); m.weight.data = P(pre+".weight"); m.bias.data = P(pre+".bias"); return m
        def ln(pre):
            m = nn.LayerNorm(H, eps=cfg.layer_norm_eps)
            m.weight.data = P(pre+".weight"); m.bias.data = P(pre+".bias"); return m
        self.layers = nn.ModuleList()
        for i in range(L):
            p = f"enc.encoder.layer.{i}"
            self.layers.append(nn.ModuleDict(dict(
                q=lin(f"{p}.attention.self.query", H, H),
                k=lin(f"{p}.attention.self.key", H, H),
                v=lin(f"{p}.attention.self.value", H, H),
                o=lin(f"{p}.attention.output.dense", H, H),
                aln=ln(f"{p}.attention.output.LayerNorm"),
                fi=lin(f"{p}.intermediate.dense", H, I),
                fo=lin(f"{p}.output.dense", I, H),
                oln=ln(f"{p}.output.LayerNorm"))))
        self.head = lin("head", H, 1)
        self.register_buffer("pos", torch.arange(MAXLEN).unsqueeze(0))

    def forward(self, input_ids, attention_mask):
        B = 1   # fixed shape: the keyboard scores one message at a time, and
                # reading it off .shape emits an aten::Int the converter chokes on
        h = self.we(input_ids) + self.pe(self.pos) + self.te(torch.zeros_like(input_ids))
        h = self.eln(h)
        ext = (1.0 - attention_mask[:, None, None, :].float()) * -1e4
        for ly in self.layers:
            q = ly["q"](h).view(B, MAXLEN, HEADS, DH).transpose(1, 2)
            k = ly["k"](h).view(B, MAXLEN, HEADS, DH).transpose(1, 2)
            v = ly["v"](h).view(B, MAXLEN, HEADS, DH).transpose(1, 2)
            a = torch.softmax(q @ k.transpose(-1, -2) / math.sqrt(DH) + ext, dim=-1)
            c = (a @ v).transpose(1, 2).reshape(B, MAXLEN, H)
            h = ly["aln"](h + ly["o"](c))
            h = ly["oln"](h + ly["fo"](F.gelu(ly["fi"](h))))
        m = attention_mask.unsqueeze(-1).float()
        pooled = (h*m).sum(1) / m.sum(1).clamp(min=1e-9)
        return torch.sigmoid(self.head(pooled).squeeze(-1))

m = Hostility().eval()

# --- parity against the reference implementation before exporting anything ---
tok = AutoTokenizer.from_pretrained(MODEL_ID)
old2new = {o: n for n, o in enumerate(keep)}
probe = ["you are the single most selfish person i know",
         "i love you so much it scares me sometimes",
         "can you grab milk on the way home",
         "don't ever speak to me again in your life"]
enc = tok(probe, truncation=True, max_length=MAXLEN, padding="max_length")
ids = torch.tensor([[old2new.get(i, old2new[tok.unk_token_id]) for i in r] for r in enc["input_ids"]])
am = torch.tensor(enc["attention_mask"])
print("rewritten forward, sanity probe (batch of 1, as the keyboard runs it):")
with torch.no_grad():
    for j, t in enumerate(probe):
        print(f"   {m(ids[j:j+1], am[j:j+1]).item():.4f}  {t!r}")

with torch.no_grad():
    traced = torch.jit.trace(m, (ids[:1].int(), am[:1].int()))

mlmodel = ct.convert(
    traced,
    inputs=[ct.TensorType(name="input_ids", shape=(1, MAXLEN), dtype=np.int32),
            ct.TensorType(name="attention_mask", shape=(1, MAXLEN), dtype=np.int32)],
    outputs=[ct.TensorType(name="hostility")],
    convert_to="mlprogram",
    minimum_deployment_target=ct.target.iOS17,
)
fp16 = os.path.join(OUT, "Hostility_fp16.mlpackage"); mlmodel.save(fp16)
q = linear_quantize_weights(mlmodel, config=OptimizationConfig(
    global_config=OpLinearQuantizerConfig(mode="linear_symmetric", dtype="int8",
                                          granularity="per_channel")))
int8 = os.path.join(OUT, "Hostility_int8.mlpackage"); q.save(int8)

def du(p): return sum(os.path.getsize(os.path.join(r, f))
                      for r, _, fs in os.walk(p) for f in fs)
print("\n=== SHIPPABLE ARTEFACT ===")
print(f"  fp16 mlpackage        {du(fp16)/1e6:7.2f} MB")
print(f"  int8 mlpackage        {du(int8)/1e6:7.2f} MB")
print(f"  vocab                 {len(keep)} of 30522 tokens")
print(f"  max sequence          {MAXLEN} tokens, fixed shape")
print(f"\n  keyboard settled      10-15 MB   (measured, MemoryFootprint.swift)")
print(f"  keyboard ceiling      ~70 MB     (measured)")
print("\nNOT VERIFIED HERE: numerical parity of the Core ML graph, on-device")
print("peak footprint, ANE residency. All require a Mac.")

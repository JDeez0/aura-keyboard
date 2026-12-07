#!/usr/bin/env python3
"""THE product curve.

The shipped requirement is not "detect toxicity". It is: catch the messages
this person would regret, without ever interrupting an affectionate one. So
fix the false-alarm rate ON WARM TEXT and ask how much of the real target
concept survives at that price. Everything else is a proxy.
"""
import json, os, glob, hashlib, numpy as np
S = os.path.dirname(os.path.abspath(__file__))
def rid(s): return int(hashlib.sha256(s.encode()).hexdigest()[:8], 16)
def load(b): return [json.loads(l)["text"] for l in open(f"{S}/bench/{b}.jsonl") if l.strip()]
M = {b: np.array([rid(t)%5==0 for t in load(b)]) for b in ("ge_warm","authored_pos","ge_hostile_core")}
ORDER = ["nb_shipped","bagfeat_nb","bagfeat_logreg","m2v_8M","m2v_32M","minilm_ft","toxic-bert"]
found = {os.path.basename(p)[:-5]: json.load(open(p)) for p in glob.glob(f"{S}/scores/*.json")}
models = [(n, found[n]) for n in ORDER if n in found]
print("Catch rate on the REAL target concept (our regret-risk seeds),")
print("at a fixed false-alarm rate on real warm affectionate messages.\n")
print(f"{'warm FA budget':18s}" + "".join(f"{n[:14]:>16s}" for n,_ in models))
print("-"*(18+16*len(models)))
for fa in (0.005, 0.01, 0.02, 0.05, 0.10):
    line = f"{fa:>13.1%}     "
    for n, d in models:
        w = np.array(d["scores"]["ge_warm"])[M["ge_warm"]]
        a = np.array(d["scores"]["authored_pos"])[M["authored_pos"]]
        tau = np.quantile(w, 1-fa)
        line += f"{(a>=tau).mean()*100:15.1f}%"
    print(line)
print("\n(nb_shipped trained ON these seeds -- its column is a leak, not a result.)")
print("\nSame curve, but catching REAL Reddit hostility instead:\n")
print(f"{'warm FA budget':18s}" + "".join(f"{n[:14]:>16s}" for n,_ in models))
print("-"*(18+16*len(models)))
for fa in (0.005, 0.01, 0.02, 0.05, 0.10):
    line = f"{fa:>13.1%}     "
    for n, d in models:
        w = np.array(d["scores"]["ge_warm"])[M["ge_warm"]]
        h = np.array(d["scores"]["ge_hostile_core"])[M["ge_hostile_core"]]
        tau = np.quantile(w, 1-fa)
        line += f"{(h>=tau).mean()*100:15.1f}%"
    print(line)

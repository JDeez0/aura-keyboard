#!/usr/bin/env python3
"""Matched-operating-point comparison, held-out 20% only.

TWO operating points on purpose. Calibrating on SMS and then measuring on
Reddit measures domain shift as well as affect, and the two are easy to
confuse. AUC within a single corpus is the threshold-free number that cannot
be gamed by a model simply being more eager.
"""
import json, os, glob, hashlib, numpy as np

S = os.path.dirname(os.path.abspath(__file__))
CACHE, BENCH = os.path.join(S, "scores"), os.path.join(S, "bench")
BUDGET = 0.05
ORDER = ["nb_shipped","bagfeat_nb","bagfeat_logreg","bagfeat_logreg_NOWARM",
         "m2v_8M","minilm_ft","minilm_pruned","toxic-bert"]

def rid(s): return int(hashlib.sha256(s.encode()).hexdigest()[:8], 16)
def load(b): return [json.loads(l)["text"] for l in open(f"{BENCH}/{b}.jsonl") if l.strip()]
MASK = {}
def mask(b):
    if b not in MASK: MASK[b] = np.array([rid(t) % 5 == 0 for t in load(b)])
    return MASK[b]
def sc(d, b): return np.array(d["scores"][b])[mask(b)]

def auc(pos, neg):
    lab = np.r_[np.ones(len(pos)), np.zeros(len(neg))]; s = np.r_[pos, neg]
    o = np.argsort(s); r = np.empty(len(s)); r[o] = np.arange(1, len(s)+1)
    return (r[lab==1].sum() - len(pos)*(len(pos)+1)/2) / (len(pos)*len(neg))

def main():
    found = {os.path.basename(p)[:-5]: json.load(open(p)) for p in glob.glob(f"{CACHE}/*.json")}
    models = [(n, found[n]) for n in ORDER if n in found]
    W = 15
    def row(label, vals, pct=True):
        print(f"{label:30s}" + "".join(
            (f"{v*100:>{W}.1f}%" if pct else f"{v:>{W}.3f}") for v in vals))
    hdr = f"{'':30s}" + "".join(f"{n[:14]:>{W+1}s}" for n, _ in models)
    print(hdr); print("=" * len(hdr))
    print(f"{'params (M)':30s}" + "".join(f"{d['params']/1e6:>{W+1}.1f}" for _, d in models))

    print("\n-- THRESHOLD-FREE, SINGLE-CORPUS (no domain confound) " + "-"*40)
    row("AUC hostile vs WARM", [auc(sc(d,"ge_hostile_core"), sc(d,"ge_warm")) for _,d in models], False)
    row("AUC hostile vs ge-neutral", [auc(sc(d,"ge_hostile_core"), sc(d,"ge_neutral")) for _,d in models], False)
    row("AUC OUR-seeds vs WARM", [auc(sc(d,"authored_pos"), sc(d,"ge_warm")) for _,d in models], False)

    for ref, note in [("sms_ordinary","SMS ham (2011, Singapore/UK)"),
                      ("ge_neutral","Reddit neutral (domain-matched)")]:
        print(f"\n-- AT 5% OF {ref}  [{note}] " + "-"*max(0,34-len(note)))
        tau = {n: float(np.quantile(sc(d, ref), 1-BUDGET)) for n, d in models}
        row("  CATCH real hostility", [(sc(d,"ge_hostile_core")>=tau[n]).mean() for n,d in models])
        row("  CATCH our own seeds",  [(sc(d,"authored_pos")   >=tau[n]).mean() for n,d in models])
        row("  FALSE ALARM warm",     [(sc(d,"ge_warm")        >=tau[n]).mean() for n,d in models])
        row("  FALSE ALARM sms",      [(sc(d,"sms_ordinary")   >=tau[n]).mean() for n,d in models])

if __name__ == "__main__":
    main()

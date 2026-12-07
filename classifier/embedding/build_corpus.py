#!/usr/bin/env python3
"""Training corpus for the hostility scalar.

THE POINT: the repo trains on 255 hand-authored lines with ~1 warm message in
113 neutral. That is why warm affection scores as hostile. Here warm text is a
first-class part of the NEGATIVE class, at scale, from real humans.

Split is by hash of the text so the same message can never land in both train
and test, and so the split is stable across reruns.
"""
import json, os, re, hashlib, random, collections

SCRATCH = os.path.dirname(os.path.abspath(__file__))
BENCH = os.path.join(SCRATCH, "bench")
OUT = os.path.join(SCRATCH, "train")
os.makedirs(OUT, exist_ok=True)
SECOND = re.compile(r"\b(you|your|you're|youre|ur|u|yours|yourself|yall|y'all)\b", re.I)

def rid(s): return int(hashlib.sha256(s.encode()).hexdigest()[:8], 16)
def is_test(s): return rid(s) % 5 == 0          # 20% held out, deterministic

def load(b):
    return [json.loads(l)["text"] for l in open(os.path.join(BENCH, f"{b}.jsonl")) if l.strip()]

def main():
    rows = []
    def add(texts, label, src):
        for t in texts:
            rows.append({"text": t, "label": label, "src": src, "split": "test" if is_test(t) else "train"})

    add(load("ge_hostile_core"), 1, "ge_core")
    add(load("ge_hostile_mild"), 1, "ge_mild")
    add(load("authored_pos"),    1, "authored")
    add(load("ge_warm"),         0, "ge_warm")
    add(load("ge_neutral"),      0, "ge_neutral")
    add(load("sms_ordinary"),    0, "sms")

    # civil_comments: 1.8M real comments with continuous toxicity, CC0 (public
    # domain) -- the only large toxicity corpus here with no commercial-use
    # question mark. Filtered to second-person so it matches the register the
    # keyboard actually sees.
    from datasets import load_dataset
    cc = load_dataset("google/civil_comments", split="train")
    rng = random.Random(42)
    tox, clean = [], []
    for r in cc.select(range(400_000)):
        t = (r["text"] or "").strip()
        if not (12 <= len(t) <= 300) or not SECOND.search(t):
            continue
        if r["toxicity"] >= 0.6 and r["identity_attack"] < 0.5:
            tox.append(t)
        elif r["toxicity"] <= 0.05:
            clean.append(t)
    rng.shuffle(tox); rng.shuffle(clean)
    tox, clean = tox[:6000], clean[:6000]
    add(tox, 1, "cc_toxic")
    add(clean, 0, "cc_clean")

    seen, out = set(), []
    for r in rows:
        k = r["text"].lower()
        if k in seen: continue
        seen.add(k); out.append(r)
    out.sort(key=lambda r: rid(r["text"]))

    with open(os.path.join(OUT, "all.jsonl"), "w") as f:
        for r in out: f.write(json.dumps(r) + "\n")

    c = collections.Counter((r["split"], r["label"]) for r in out)
    s = collections.Counter((r["src"], r["split"]) for r in out)
    print("total", len(out))
    for k in sorted(c): print("  ", k, c[k])
    print("by source:")
    for k in sorted(s): print("  ", k, s[k])

if __name__ == "__main__":
    main()

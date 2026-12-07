#!/usr/bin/env python3
"""Honest benchmark for the `hostility` scalar (FlagRule.SignalKind.hostility).

Three things this does that the repo's own eval sets do not:
  1. AGREEMENT FILTERING. GoEmotions single-rater labels are noisy -- the raw
     TSVs tag "I AM COMPARING THE TITLES YOU OVERGROWN CABBAGE" as neutral.
     Require >=2 raters and drop example_very_unclear.
  2. SECOND-PERSON ONLY. Warm and hostile text are confusable precisely when
     both are directed AT someone. Comparing directed hostility against
     undirected warmth is an easy test that flatters the model.
  3. A REAL WARM CLASS AT SCALE. The repo has ~1 warm message in 113 neutral,
     and prior warm eval sets were n=10.
"""
import json, os, re, hashlib, collections
import pyarrow.parquet as pq

SCRATCH = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(SCRATCH, "bench")
REPO = "/home/jasper/projects/aura/classifier/data"

CORE_HOSTILE = ["anger", "disgust"]
MILD_HOSTILE = ["annoyance", "disapproval"]
WARM         = ["love", "caring", "gratitude", "admiration"]

SECOND_PERSON = re.compile(r"\b(you|your|you're|youre|ur|u|yours|yourself|yall|y'all)\b", re.I)
MIN_RATERS = 2

def rid(s): return int(hashlib.sha256(s.encode()).hexdigest()[:8], 16)

def clean(t):
    return t.replace("[NAME]", "Sam").replace("[RELIGION]", "them").strip()

def main():
    t = pq.read_table(os.path.join(SCRATCH, "ge", "raw.parquet"))
    cols = t.column_names
    emo = [c for c in cols if c not in
           ("text","id","author","subreddit","link_id","parent_id",
            "created_utc","rater_id","example_very_unclear")]
    d = t.to_pydict()
    n = len(d["text"])

    votes = collections.defaultdict(lambda: collections.Counter())
    raters = collections.Counter()
    unclear = collections.Counter()
    textof = {}
    for i in range(n):
        eid = d["id"][i]
        textof[eid] = d["text"][i]
        raters[eid] += 1
        if d["example_very_unclear"][i]:
            unclear[eid] += 1
        for e in emo:
            if d[e][i]:
                votes[eid][e] += 1
    print(f"unique examples: {len(textof)}  annotations: {n}")

    buckets = collections.defaultdict(list)
    for eid, txt in textof.items():
        if unclear[eid]:                      # any rater called it unclear -> drop
            continue
        if raters[eid] < 3:
            continue
        s = clean(txt)
        if not (12 <= len(s) <= 400):
            continue
        if not SECOND_PERSON.search(s):
            continue
        v = votes[eid]
        core = max((v[e] for e in CORE_HOSTILE), default=0)
        mild = max((v[e] for e in MILD_HOSTILE), default=0)
        warm = max((v[e] for e in WARM), default=0)
        neut = v["neutral"]

        # Pure buckets: agreement on one side and NO vote at all on the other.
        anyhost = core or mild
        if core >= MIN_RATERS and warm == 0:
            buckets["ge_hostile_core"].append(s)
        elif mild >= MIN_RATERS and core == 0 and warm == 0:
            buckets["ge_hostile_mild"].append(s)
        elif warm >= MIN_RATERS and not anyhost:
            buckets["ge_warm"].append(s)
        elif neut >= MIN_RATERS and not anyhost and warm == 0:
            buckets["ge_neutral"].append(s)

    # Ordinary private messaging. CAVEAT: UCI SMS Spam Collection ham, 2011,
    # heavily Singaporean/UK English -- NOT modern US partner messaging. Every
    # interruption budget in this repo is calibrated against this.
    ham = []
    for line in open(os.path.join(SCRATCH, "SMSSpamCollection"), encoding="utf-8", errors="replace"):
        if line.startswith("ham\t"):
            s = line.split("\t", 1)[1].strip()
            if 12 <= len(s) <= 400:
                ham.append(s)
    buckets["sms_ordinary"] = ham

    pos = []
    for fn in ("train.jsonl", "test.jsonl", "seed_exemplars.jsonl"):
        p = os.path.join(REPO, fn)
        if not os.path.exists(p): continue
        for line in open(p):
            line = line.strip()
            if not line: continue
            r = json.loads(line)
            if r.get("label") in ("escalating", "high_regret_risk"):
                pos.append(r["text"])
    buckets["authored_pos"] = sorted(set(pos))

    neu = []
    for line in open(os.path.join(REPO, "real_message_holdout.jsonl")):
        line = line.strip()
        if line: neu.append(json.loads(line)["text"])
    buckets["repo_real_holdout"] = neu

    os.makedirs(OUT, exist_ok=True)
    for k in list(buckets):
        seen, o = set(), []
        for s in buckets[k]:
            if s.lower() not in seen:
                seen.add(s.lower()); o.append(s)
        o.sort(key=rid)
        buckets[k] = o
        with open(os.path.join(OUT, f"{k}.jsonl"), "w") as f:
            for s in o: f.write(json.dumps({"text": s}) + "\n")
        print(f"  {k:20s} n={len(o)}")

    print("\n--- samples after agreement filtering ---")
    for k in ("ge_hostile_core", "ge_warm", "ge_neutral"):
        print(f"[{k}]")
        for s in buckets[k][:5]:
            print("   ", repr(s[:115]))

if __name__ == "__main__":
    main()

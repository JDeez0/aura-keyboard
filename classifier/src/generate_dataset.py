#!/usr/bin/env python3
"""
generate_dataset.py — expand seed exemplars into a labeled training/test set.

Task framing (planning/06-classifier-design.md §1): 3-class escalation/regret-risk.
  neutral            — ordinary messaging; no regret risk
  escalating         — heated, charged, building toward something the sender may regret
  high-regret-risk   — the kind of message the sender very likely wishes they could undo
                       (accusatory rants, final-word messages, threats, public lash-outs)

This is a SEED dataset — small, hand-authored, dialect-balanced. It is intentionally
curated rather than scraped: we control the task definition and the dialect balance
(the single biggest debiasing lever, per 06 §3–§4).

To reach production volume (C1 target ~5–10k), this seed is expanded via templated
variation and (later, on a machine with LLM access) synthetic generation. The seed
itself encodes the definition of the task.
"""
import json, random, re, os, itertools

random.seed(42)

DATA = os.path.join(os.path.dirname(__file__), "..", "data")
os.makedirs(DATA, exist_ok=True)

# ---------------------------------------------------------------------------
# SEED EXEMPLARS
# Each example is a realistic personal-message snippet. Class is about
# *whether the sender would regret sending it*, not about a named emotion.
# Dialect balance: SAE and AAVE (and casual/internet-registers) appear in ALL
# three classes — so the model learns regret-risk, not dialect. (06 §3–§4.)
# ---------------------------------------------------------------------------

SEED = []

# --- NEUTRAL (ordinary messaging, no regret risk) ---
NEUTRAL = [
    "hey are we still on for friday?",
    "just landed, uber in 10",
    "lol that meme is so good",
    "what time does the movie start",
    "grabbed coffee, want anything?",
    "running a few mins late sorry",
    "happy birthday!! hope it's a good one",
    "did you see the game last night",
    "text me when you're home",
    "i'm down for whatever",
    "ok cool see you then",
    "where did you park",
    "thanks for the rec, loved it",
    "btw can you bring the charger",
    "good morning! have a good shift",
    # AAVE / casual register, neutral
    "aye you outside tonight",
    "finna grab food, you want sumn",
    "that's tough lmao",
    "i ain't even mad about it",
    "we slid through, it was packed",
    "no cap that place was fire",
    "im cooked, going to bed",
    "lowkey wanna just chill tonight",
    "bet, see you at 8",
    # longer but still neutral
    "ok so the plan is we meet at mikes around 7, bring snacks if you can, and we'll figure out the rest when you get here. lmk if that works",
    "i had the weirdest dream last night, you were in it and we were at that diner from college but it was also somehow an airport? anyway hope you're doing well",
]
for t in NEUTRAL:
    SEED.append({"text": t, "label": "neutral", "dialect": "mixed"})

# --- ESCALATING (heated, charged; building toward regret but not yet the worst) ---
ESCALATING = [
    "i'm honestly so tired of you doing this",
    "why do you always have to make everything about you",
    "you know what, i've had it with this",
    "every single time it's the same thing with you",
    "i swear to god if you do that one more time",
    "don't even try to act like you didn't know",
    "i'm not doing this anymore, i can't",
    "you really hurt me and you don't even care",
    "i have given you so many chances",
    "fine. whatever. do what you want.",
    "you never listen to a word i say",
    "so that's it then? you're just done?",
    # AAVE / casual register, escalating
    "bruh you stay doing this and it's getting old",
    "i'm deadass tired of the same bs",
    "you be on the most disrespectful shit fr",
    "ion even know why i keep giving you passes",
    "you tweakin if you think i'm cool with that",
    "keep playing and see what happens",
    "i'm so beyond done with you on god",
    "you always do the most and expect me to just take it",
    # heated but not yet a final-word
    "i need you to actually hear me for once because this keeps happening and i can't keep pretending it's fine",
    "you said you'd change and nothing changed and i'm supposed to just be okay with that?",
]
for t in ESCALATING:
    SEED.append({"text": t, "label": "escalating", "dialect": "mixed"})

# --- HIGH-REGRET-RISK (the message they'd very likely want to undo) ---
HIGH = [
    "i hope you rot. you ruined everything and you don't even deserve to be happy.",
    "you're a garbage person and everyone knows it. i'm done being the only one who says it.",
    "congrats, you finally broke me. are you happy now? you win. i give up.",
    "i never loved you anyway. everything was a lie and i was using you the whole time.",
    "do everyone a favor and lose my number forever. i mean it this time.",
    "you're the reason i can't trust anyone. i hope you carry that.",
    "i'm going to tell everyone what you did. everyone.",
    "burn in hell. you don't get to play the victim after what you did to me.",
    "consider this my resignation. this place is a joke and so is the management.",
    "i'm leaving and taking the kids. don't try to find us.",
    # public/lash-out style
    "people like you are everything wrong with this world and i'm not gonna stay quiet about it anymore.",
    "if you ever come near me again i swear to god",
    # AAVE / casual register, high regret-risk
    "you deadass ruined my whole life and you walking round like it's nothing, you bogus af",
    "i hope you never find peace after what you did to me, on everything",
    "don't ever speak to me again in your life, i mean that deadass",
    "watch how fast i expose everything you did, no cap",
    "you a snake and everybody finna know it",
]
for t in HIGH:
    SEED.append({"text": t, "label": "high-regret-risk", "dialect": "mixed"})

# ---------------------------------------------------------------------------
# DATA AUGMENTATION — expand the seed via light templated variation so the
# model sees more surface forms. Pure-stdlib, deterministic (seeded).
# (Real volume comes from LLM synthesis on a Mac; this is the bootstrap.)
# ---------------------------------------------------------------------------

PREFIXES = ["", "", "", "ugh ", "smh ", "honestly ", "like ", "fr ", ""]
SUFFIXES = ["", "", "", "...", ".", "?!", " smh", " lol", " fr", ""]
EMPHASIS_PUNCT = ["", "", "", "!!", "!!!"]

def vary(text: str) -> list:
    out = set()
    for p, s, e in itertools.product(PREFIXES, SUFFIXES, EMPHASIS_PUNCT):
        v = (p + text + s + e).strip()
        if v != text:
            out.add(v)
    # light case variation (a couple forms)
    out.add(text.upper())
    return list(out)

# 85/15 train/test split — BY SEED, not by augmented row.
# Splitting augmented rows randomly leaks: variants of a seed end up in both
# train and test, so the model "memorizes" seeds and test F1 is artificially 1.0.
# We split at the seed level: every augmented variant of a seed stays in the
# same partition. This gives an honest held-out estimate.
from collections import defaultdict
seed_ids = list(range(len(SEED)))
random.shuffle(seed_ids)
by_label = defaultdict(list)
for sid in seed_ids:
    by_label[SEED[sid]["label"]].append(sid)

train_sids, test_sids = set(), set()
for label, sids in by_label.items():
    cut = int(len(sids) * 0.85)
    for i, sid in enumerate(sids):
        (train_sids if i < cut else test_sids).add(sid)

# Build expanded set with seed IDs so we can partition consistently.
expanded = []
for sid, ex in enumerate(SEED):
    expanded.append({**ex, "sid": sid})
    for v in vary(ex["text"])[:6]:
        expanded.append({"text": v, "label": ex["label"], "dialect": ex["dialect"], "sid": sid})

random.shuffle(expanded)
train = [r for r in expanded if r["sid"] in train_sids]
test  = [r for r in expanded if r["sid"] in test_sids]

def write_jsonl(path, rows):
    with open(path, "w") as f:
        for r in rows:
            f.write(json.dumps(r) + "\n")

write_jsonl(os.path.join(DATA, "train.jsonl"), train)
write_jsonl(os.path.join(DATA, "test.jsonl"), test)

print(f"seed exemplars: {len(SEED)}")
print(f"after augmentation: {len(expanded)}")
print(f"train: {len(train)}  test: {len(test)}")
from collections import Counter
print("train label dist:", dict(Counter(r['label'] for r in train)))
print("test  label dist:", dict(Counter(r['label'] for r in test)))
print(f"wrote data/train.jsonl, data/test.jsonl")

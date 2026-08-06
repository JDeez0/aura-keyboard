#!/usr/bin/env python3
"""
file_issues.py — bulk-create GitHub issues for the Aura project from a JSON manifest.

Usage:
  python3 file_issues.py issues.json --repo JDeez0/aura-keyboard [--dry-run]

Manifest format: a JSON list of
  {"title": str, "labels": [str], "priority": "P0".."P3", "body": str, "source": str}

Requires `gh` on PATH and authenticated (`gh auth status`).
Creates any missing labels first. Idempotent on title: skips if an open issue with
the exact same title already exists.
"""
import json, subprocess, sys, os, argparse, datetime

GH = os.path.expanduser("~/.local/bin/gh")

LABEL_COLORS = {
    "bug": "d73a4a",
    "decision-needed": "d876e3",
    "deferred": "cfd3d7",
    "risk": "b60205",
    "research": "0e8a16",
    "tech-debt": "fbca04",
    "blocked-external": "e99695",
    "ios": "1d76db",
    "android": "3ddc84",
    "classifier": "5319e7",
    "privacy": "000000",
    "legal": "8b4513",
    "ci": "006b75",
    "docs": "0075ca",
    "ux": "f9d0c4",
    "P0": "b60205",
    "P1": "d93f0b",
    "P2": "fbca04",
    "P3": "c2e0c6",
}


def run(args, check=True):
    r = subprocess.run(args, capture_output=True, text=True)
    if check and r.returncode != 0:
        raise RuntimeError(f"{' '.join(args)}\n{r.stdout}\n{r.stderr}")
    return r


def ensure_labels(repo, labels, dry):
    existing = set()
    r = run([GH, "label", "list", "--repo", repo, "--limit", "200",
             "--json", "name"], check=False)
    if r.returncode == 0 and r.stdout.strip():
        existing = {x["name"] for x in json.loads(r.stdout)}
    for lab in sorted(labels):
        if lab in existing:
            continue
        color = LABEL_COLORS.get(lab, "ededed")
        print(f"  + label {lab}")
        if not dry:
            run([GH, "label", "create", lab, "--repo", repo,
                 "--color", color, "--force"], check=False)


def existing_titles(repo):
    r = run([GH, "issue", "list", "--repo", repo, "--state", "all",
             "--limit", "500", "--json", "title"], check=False)
    if r.returncode != 0 or not r.stdout.strip():
        return set()
    return {x["title"] for x in json.loads(r.stdout)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("manifest")
    ap.add_argument("--repo", default="JDeez0/aura-keyboard")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()

    items = json.load(open(a.manifest))
    all_labels = {l for it in items for l in it.get("labels", [])}
    all_labels |= {it["priority"] for it in items if it.get("priority")}

    print(f"{len(items)} issues, {len(all_labels)} labels -> {a.repo}"
          f"{'  (DRY RUN)' if a.dry_run else ''}")
    ensure_labels(a.repo, all_labels, a.dry_run)

    have = set() if a.dry_run else existing_titles(a.repo)
    created = skipped = 0
    for it in items:
        title = it["title"]
        if title in have:
            print(f"  = skip (exists): {title}")
            skipped += 1
            continue
        labels = list(it.get("labels", []))
        if it.get("priority"):
            labels.append(it["priority"])
        body = it["body"].rstrip()
        if it.get("source"):
            today = datetime.date.today().isoformat()
            body += f"\n\n---\n_Filed from the {it['source']} audit, {today}._"
        print(f"  + {title}  [{','.join(labels)}]")
        if not a.dry_run:
            cmd = [GH, "issue", "create", "--repo", a.repo,
                   "--title", title, "--body", body]
            for l in labels:
                cmd += ["--label", l]
            r = run(cmd, check=False)
            if r.returncode != 0:
                print(f"    !! FAILED: {r.stderr.strip()}")
                continue
            print(f"    {r.stdout.strip()}")
        created += 1
    print(f"\ncreated={created} skipped={skipped}")


if __name__ == "__main__":
    main()

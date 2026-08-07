# Running a device test pass

**For a Claude Code session picking this up cold, with no memory of any prior conversation.**
Read this whole file before doing anything. It tells you what you can verify yourself, what you
need the founder for, and how to leave the project in a state the *next* cold session can also
pick up cleanly.

This is a runbook for *doing a pass*, not a description of the machines — that's
[DEVICE-BRINGUP.md](DEVICE-BRINGUP.md), which this file assumes and links into rather than repeats.
If a command below and DEVICE-BRINGUP.md's own text ever disagree, DEVICE-BRINGUP.md wins — it is
the primary source, written from an actual successful run, and this file is derived from it.

---

## 0. Figure out what you can actually reach

Do this first, before telling the founder anything. Don't assume — check:

```sh
ssh -o ConnectTimeout=3 -o BatchMode=yes aura-mac 'echo reachable'
which idevice_id pymobiledevice3
```

**If both succeed** (you get `reachable` back, and both tools are on `PATH`): you are running
somewhere with real access to the VM and the phone's Linux host. Follow **Path A** below — you can
drive the whole pipeline yourself.

**If either fails**: you're in a dev sandbox that isn't the machine DEVICE-BRINGUP.md's topology
diagram describes (this is the normal case — most Claude Code sessions run in a plain Linux dev
box with the repo cloned, nothing else). Follow **Path B** — you do the parts you can, and hand the
founder a short, exact list for the rest.

Say which path you're on, out loud, before proceeding. Don't guess and don't stay silent about it.

---

## 1. What you can do yourself, on *either* path

All of this happens in the repo, needs no VM/phone access, and you should just do it without
asking:

```sh
git status                                          # confirm you're not sitting on someone else's
                                                     # uncommitted work — if you are, stop and ask
git pull                                            # get current main
bash scripts/check.sh                               # the full Linux gate
python3 -c 'import json;print(json.load(open("app-host/keyboards/ios/nb_v0.json"))["scoring"])'
                                                     # confirm the bundled classifier model is current
                                                     # -- min_matched_features must be non-null
diff <(sha256sum classifier/models/nb_v0.json | cut -d' ' -f1) \
     <(sha256sum app-host/keyboards/ios/nb_v0.json | cut -d' ' -f1)
                                                     # the two model copies must match; if not, run
                                                     # scripts/sync_classifier_model.py before building
```

Also read `docs/KNOWN-ISSUES.md` in full. **This is where the actual test checklist for today comes
from — do not hardcode a list from an old conversation.** Every entry marked open (not struck
through / not "FIXED") that says something like "unverified on device," "needs a physical device,"
or names a specific on-device symptom is something this pass should check. Cross-reference against
open GitHub issues too:

```sh
gh issue list --repo JDeez0/aura-keyboard --state open --label ios --json number,title,labels
```

Build today's checklist from whatever's *actually* open when you read this, not from a memory of
what was open on 2026-08-06.

---

## 2. Path A — you have `aura-mac` and the phone tools

Drive the sequence from DEVICE-BRINGUP.md §4 directly. In order:

```sh
# On the VM too, not just here
ssh aura-mac 'cd ~/aura-keyboard && git pull'

# Regenerate the Xcode project (§4.1)
bash tools/xcodeproj/generate.sh
python3 tools/xcodeproj/validate_pbxproj.py

# Build + sign (§4.2) -- MUST go through the VM's GUI session, not raw SSH,
# or codesign fails with errSecInternalComponent / "0 valid identities".
# Assumes ~/build.sh already exists on the VM from a prior run.
ssh aura-mac 'cp ~/build.sh ~/build.command && chmod +x ~/build.command && open ~/build.command'
ssh aura-mac 'tail -f /tmp/aura-build.log'

# If ~/build.sh doesn't exist, the underlying command (§4.3) is:
#   cd ~/aura-keyboard
#   xcodebuild -project Aura.xcodeproj -scheme AuraHost \
#     -configuration Debug -destination "generic/platform=iOS" \
#     -derivedDataPath /tmp/aura-device \
#     AURA_DEVELOPMENT_TEAM=<team-id> -allowProvisioningUpdates build
# <team-id> is not in this repo, deliberately -- ask the founder, or read
# notes/apple-account.local.md if you have filesystem access to it.

# Install (§4.4) -- from wherever the phone's USB-connected, NOT from aura-mac
idevice_id -l
mkdir -p ~/builds && cd ~/builds
ssh aura-mac 'cd /tmp/aura-device/Build/Products/Debug-iphoneos && tar cf - Aura.app' | tar xf -
pymobiledevice3 apps install Aura.app
pymobiledevice3 apps list --userspace | grep jasperdeen
```

If any step fails, check DEVICE-BRINGUP.md §4.2/§4.4 first — the two failure modes it documents
(SSH can't codesign; `ApplicationVerificationFailed 0xe8008015` usually means the phone isn't in
the provisioning profile, not a real signing fault) look like something else entirely and have
already been solved once.

Then go to §3 below with the founder.

---

## 3. Path B — you don't have that access

Do section 1 above, then tell the founder, in plain language, something like this (fill in the
actual current checklist from what you found in `KNOWN-ISSUES.md`/GitHub issues, don't reuse this
example verbatim):

> I've pulled the latest code and confirmed it's clean — [N] checks pass, [the model files are in
> sync / needed re-syncing, now fixed]. I can't reach the Mac VM or your phone from here, so you'll
> need to run the build yourself (or with your brother). Here's exactly what to run, copy-pasted:
>
> [give the exact Path A command blocks, verbatim, formatted so they can copy-paste each one]
>
> Once it's installed, here's what to actually check on the phone: [the checklist, in plain
> language, no jargon — describe what they should *see*, not the internal mechanism]
>
> Paste me anything that errors, or tell me what you see when you test — I'll take it from there.

**The point of this path:** you are not helpless just because you can't SSH anywhere. You still do
every check in §1, you still produce the exact commands so the founder doesn't have to reconstruct
them, and you still interpret whatever they report back. The only thing you're not doing is typing
the SSH commands yourself.

---

## 4. After the test — log what actually happened

This is the step most likely to get skipped, and it's the one that makes the *next* cold session's
life easier or harder. For each item on the checklist:

1. **If it's confirmed fixed:** update its entry in `docs/KNOWN-ISSUES.md` — mark it `~~FIXED~~`
   with a real "verified fixed" line naming the device/date, following the format already used
   throughout that file (see any struck-through entry for the exact shape). If it was tracked by a
   GitHub issue, close it with the evidence:
   ```sh
   gh issue close <N> --repo JDeez0/aura-keyboard --comment "Verified on device 2026-08-06: ..."
   ```
2. **If it's still broken, or broken differently than expected:** do not silently leave the old
   `KNOWN-ISSUES.md` entry as-is if it no longer accurately describes reality. Update it with what
   you actually saw, or add a new entry if it's a genuinely new symptom. Include exact repro steps
   — "type X, observe Y" — the same way every existing entry in that file does.
3. **Commit and push.** Docs change in the same commit as the finding, same as every other commit
   this project has made. Don't leave a test result only in the chat transcript — the transcript
   is not durable, the repo is.
4. **If you found something *new* and unrelated while testing** (a different visual bug, a crash,
   anything not already tracked): file it the same way tonight's session did — either a
   `KNOWN-ISSUES.md` entry (if it's about unverified/in-progress code) or a GitHub issue (if it's a
   genuinely new, distinct piece of work), never just a chat message that evaporates.

**The standing rule this whole file exists to serve, from DEVELOPMENT.md §2:** if you did not run
it, say so, and hand off the exact steps. This file is that handoff, written down once so it
doesn't have to be reconstructed from a chat transcript every time.

# Contributing to Aura

Read this before your first PR. It is short, and most of it is about one thing:
Aura's product claim is a privacy invariant, and an invariant is only true if
something mechanical keeps it true.

---

## 0. The state of the repo, honestly

You are not joining a working codebase. As of this writing:

| | |
|---|---|
| Planning documentation | extensive, and the declared source of truth |
| Python classifier | real, tested, runs on Linux |
| Swift (keyboard + host app) | written, reviewed, **never compiled on any machine** |
| Xcode project | **does not exist** |
| Android | none |

There is no `.xcodeproj`, `.xcworkspace` or `Package.swift` in this repository.
The Swift sources are careful, but nothing has type-checked them. Treat every
Swift file as a design document that happens to be syntactically Swift, and say
so in your PR rather than implying it builds.

The primary development machine is Linux with no `pip`, no root, and no `make`.
That is why the Python tooling is stdlib-only and why `scripts/*.sh` — not the
`Makefile` — are the canonical entry points.

---

## 1. Setup

```sh
bash scripts/setup.sh          # or: make setup
```

It installs nothing. It tells you what you have, what you are missing, and what
is permanently unavailable on your platform.

Optionally install the pre-commit hook. **We do not install it for you** —
read the two files first:

```sh
cat .github/hooks/README.md
```

---

## 2. How to run everything

Every one of these works on Linux with nothing but `bash` and `python3`.

| Command | `make` equivalent | What it does |
|---|---|---|
| `bash scripts/check.sh` | `make check` | Everything verifiable on Linux. **Run this before opening a PR.** |
| `bash scripts/test.sh` | `make test` | All Python test suites |
| `bash scripts/classifier.sh` | `make classifier` | Regenerate, retrain, evaluate, check quality gates |
| `bash scripts/privacy-guard.sh` | `make privacy-guard` | The privacy invariant (self-tests first) |
| `bash scripts/lint.sh` | `make lint` | Workflows, whitespace, JSON, shell syntax |
| `python3 scripts/check_docs_links.py` | `make docs` | Internal markdown links and file references |
| `python3 scripts/check_dataset_determinism.py` | `make determinism` | Rebuild the dataset twice, diff |
| — | `make mac-check` | **Lists what Linux cannot verify.** Read it once. |

`make` is a thin wrapper over the scripts and is optional — the main dev box
does not have it.

### What a Mac is required for

`make mac-check` prints the current list. In summary: compiling anything Swift,
running XCTest, SwiftLint, the Swift half of the parity gate, the binary-level
network-egress proof, and every on-device measurement (memory under Jetsam,
Full Access behaviour, Screen Time shielding). None of it has run yet.

---

## 3. Branches, commits, PRs

**Branches.** `main` is protected. Branch from it:

```
<type>/<short-slug>        e.g.  privacy/lock-signal-schema
                                 classifier/fix-featurizer-parity
                                 ci/pin-actions-to-sha
```

**Commits.** `<type>[(scope)]: <summary>`, subject under 72 characters.

```
feat fix docs test ci chore refactor perf privacy classifier ios
```

Use `privacy:` for anything touching the ring buffer, the signal struct, the App
Group boundary, logging, or `scripts/privacy_guard*`. It makes the privacy
surface greppable in `git log`, which is the first thing an external auditor
will ask for.

The `commit-msg` hook checks this shape if you install it.

**PRs.** The template is not decoration — the privacy checklist and the §F scope
check are the two things a reviewer will actually hold you to. Small PRs. A PR
that touches the classifier *and* the keyboard *and* the docs will sit unmerged.

---

## 4. The scope rule

> **Every change is checked against `planning/00-v1-scope.md` §F.**

That document is the declared single source of truth for scope, and §F is four
questions:

1. Does it serve the one-line v1 (§D)? If no → defer.
2. Is it in §A? If no → defer.
3. Does it violate an anti-goal (§C)? If yes → reject.
4. Does it add a new model signal, permission, or platform API? If yes → high
   bar, default defer.

**The default answer to "can we also add X in v1?" is no.** Log it in §B and
revisit post-launch. This is not obstruction: this project's largest observable
failure mode so far is documentation sprawl — three competing build plans and
three competing task lists that contradict each other. Scope discipline is how
that stops.

If your change is out of scope and you want it anyway, say so in the PR and
argue for it. That is a legitimate move. Quietly slipping it in is not.

---

## 5. The privacy rules that will get a PR rejected

Full detail: `pre-flight/03-privacy-posture.md`, and the exact CI specification
in `docs/audits/privacy-security-audit.md` §4.1.

Aura's claim is:

> Aura reads what you type only on your phone, only in memory, and never stores
> it, uploads it, or shows it to anyone — including us.

That is only true because certain things are *absent from the code*. These are
those things. Each maps to a rule in `scripts/privacy_guard.py`, which runs on
every PR and is a required check.

**1. Nothing the user typed is ever written down.** Not to `UserDefaults`, not
to the Keychain, not to Core Data, not to a file, not to the App Group
container, not to a log. The RAM-only ring buffer is the only structure allowed
to hold typed text. *(PG004, PG006)*

**2. A hash of user text is user text.** So is a digest, a fingerprint, a
base64 encoding, or a length series. These are lossy *forms* of the text, not
different kinds of thing. This rule exists because the keyboard spike logged
`abs(sample.hashValue % 1000)`, called it "a derived signal — never the raw
text", and shipped a 10-bit fingerprint of what the user typed into the system
log. *(PG007)*

**3. The keyboard extension has no network capability.** Not "does not call the
network" — cannot. No networking import, no `URLSession`, no analytics SDK, no
third-party dependency at all. It is the only process that sees typed text, and
"we promise not to upload" is not a guarantee anyone can verify. *(PG003)*

**4. The keyboard logs constants or nothing.** No `%{public}`, no
`privacy: .public`, no format specifier of any kind, no string interpolation,
no `print()`, no interpolated assertion message. `%d` on an `Int` is not
redacted either, which is why the rule is "nothing dynamic" rather than "not
`%{public}`". The keyboard's log answers "did it load", not "what happened".
*(PG002, PG008)*

**5. `AuraSignal` gains no text-capable field.** It is text-free by
construction, and there is exactly one declaration of it. Adding a `String`,
`Data`, `Any` or array field to anything crossing the App Group boundary is a
rejection. If the schema changes at all, the same PR updates the inventory
table in `pre-flight/03-privacy-posture.md`. *(PG001, PG009)*

**6. No new entitlement, capability, or permission key** without an explicit
decision. This is a §F question-4 change and it alters the App Store review
story.

**7. No secrets, ever.** `.p8`, tokens, API keys. A secret in a repo is
compromised the moment it is pushed. *(PG005)*

### Suppressions

There is an escape hatch, and it is deliberately awkward:

```swift
// privacy-guard: allow PG004 the value is a UI tab index, not text
```

The reason is **mandatory** and must be a real sentence — a suppression without
one is itself a build failure (PG000). Every suppression is printed into the PR's
job summary, and the PR template requires you to list it. The point is that
switching off a privacy check should be a thing a reviewer argues with, not a
magic word that turns CI green.

`scripts/privacy_guard_config.json` is the same deal. Editing it loosens a check.
It is a reviewable diff on purpose.

### If you disagree with a finding

Say so in the PR. The guard is a static analyser with a shallow taint model; it
is wrong sometimes, and a false positive is a bug in the guard worth fixing
properly rather than suppressing. Open an issue against `scripts/privacy_guard.py`
and add a fixture to `scripts/tests/fixtures/` demonstrating the case.

---

## 6. Definition of done

A change is done when **all** of these are true.

- [ ] **It works, and you have output proving it.** Pasted into the PR. If it
      could not be run — Swift on Linux — say "not verified, cannot build here"
      explicitly. Never describe an unrun test as passing.
- [ ] **Tests exist and they fail without your change.** A test that passes
      before and after tests nothing.
- [ ] **`bash scripts/check.sh` passes.**
- [ ] **The privacy checklist in the PR template is genuinely ticked**, not
      ticked to make the template quiet.
- [ ] **The §F scope check is answered.**
- [ ] **Documentation that asserts something about this code is updated in the
      same PR.** In a repo that is mostly documentation, a doc describing the old
      behaviour is not stale — it is wrong, and someone will act on it.
- [ ] **`docs/KNOWN-ISSUES.md` reflects reality** if you fixed or created a
      known issue.
- [ ] **Nothing is left as an untracked `TODO`.** Either `TODO(#123)` with a
      filed issue, or a `deferred` issue, or do it now.
- [ ] **No new claim is made that the code does not support.** If your PR makes
      a doc say "never stores", the code must make that structurally true.

---

## 7. Evidence, not assertion

One house rule that applies to code, docs, issues and PRs alike:

**Do not accept a claim because it is written down.** This repository contains
planning documents asserting numbers — memory caps, model sizes, benchmark F1s,
market statistics — that were never checked. Some were wrong. The classifier's
v0 metrics were computed from a dataset that was not reproducible across
processes, so none of them meant anything until that was fixed.

If you cite a number, say where it came from. If you cannot verify something,
write "not verified" rather than rounding it up to true. If a doc and the code
disagree, the code is what ships — fix the doc in the same PR.

---

## 8. Filing issues

Templates: **bug**, **decision-needed**, **deferred-work**, **risk**
(`.github/ISSUE_TEMPLATE/`).

The one worth calling out is **deferred-work**. It has a required field asking
*what is untrue or unverified while this is deferred*. Deferring is normal and
usually correct; the danger is a gap nobody wrote down, which later reads as a
gap somebody considered. Fill that field honestly.

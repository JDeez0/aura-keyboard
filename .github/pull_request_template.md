<!--
Delete the sections that genuinely do not apply, but delete them deliberately —
an unticked box is information, a missing section is not.
-->

## What this changes

<!-- One paragraph. What is different after this merges, and why. -->

## How I verified it

<!--
Paste real output. On this project a lot of code CANNOT be run locally (no
Xcode, no Swift toolchain on Linux), so "reasoned about, not executed" is an
acceptable and useful answer — but say it. Do not describe an unrun test as
passing.
-->

```
```

- [ ] `bash scripts/check.sh` (or `make check`) passes locally
- [ ] Swift changes: **not compiled locally** — no toolchain on Linux. CI's macOS runner is the first machine to build this.

---

## Scope check — `planning/00-v1-scope.md` §F

That document is the declared single source of truth for scope. §F says to run
every change through these four questions, and that the default answer to "can
we also add X in v1?" is **no**.

1. **Does it serve the one-line v1 (§D)?**
   <!-- answer -->
2. **Is it in §A (the IN list)?**
   <!-- answer, or: "no — this is infrastructure/fix, not a feature" -->
3. **Does it violate an anti-goal (§C)?**
   <!-- answer -->
4. **Does it add a new model signal, permission, or platform API?**
   <!-- If yes: this is a high bar and the default is defer. Justify it. -->

- [ ] I ran the §F check and this change survives it
- [ ] This change is out of §A scope and I am proposing it anyway (explain above)

---

## Privacy review

Aura's entire pitch is *"we never see, store or send what you type."* That claim
is only true because specific things are absent from the code. This checklist is
how they stay absent.

Read `pre-flight/03-privacy-posture.md` if any box below is unclear.

- [ ] **No raw text is persisted.** Nothing the user typed reaches `UserDefaults`,
      Keychain, Core Data, a file, or the App Group container. The ring buffer is
      RAM-only and remains the only structure holding typed text.
- [ ] **No new `String`-ish field on `AuraSignal`** or on anything else crossing
      the App Group boundary. If the signal schema changed at all, this PR also
      updates the inventory table in `pre-flight/03-privacy-posture.md`.
- [ ] **Nothing derived from typed text is logged.** No `%{public}`, no
      `privacy: .public`, no `print()`, no interpolated `assert` message. In the
      **keyboard target**, no runtime value is logged at all — constants only.
      A hash, digest, length series or encoding of user text counts as user text.
- [ ] **No new network capability in the keyboard extension.** No networking
      import, no `URLSession`/`NWConnection`, no third-party SDK. The extension
      is the only process that can see typed text; it must remain incapable of
      egress, not merely well-behaved.
- [ ] **No new entitlement, capability, or `Info.plist` permission key.** If one
      was added, name it here and say why v1 cannot ship without it — this is a
      §F question 4 answer, and it changes the App Store review story.
- [ ] **No new third-party dependency** in any target.
- [ ] **`scripts/privacy_guard.py` passes**, and I did not add a suppression.
      If I did add one (`// privacy-guard: allow PGxxx <reason>`), it is called
      out below with its justification, because a reviewer must agree with the
      reason, not just see that CI is green.
- [ ] **I did not edit `scripts/privacy_guard_config.json`.** If I did, the diff
      loosens a privacy check and needs explicit sign-off — explain below.

**Suppressions or config changes added in this PR:**

<!-- "None." or list each one with its reason. -->

---

## Claims language

Applies to anything user-visible: UI copy, onboarding, App Store text, README,
landing page. See `docs/claims-language.md`.

- [ ] No RED-list language (`diagnoses`, `treats`, `clinical-grade`,
      `monitors your mental health`, any named condition, `FDA-approved`)
- [ ] Copy describes **the user's behaviour**, not an inferred psychological
      state — "you've been typing fast and intense", not "you're escalating"
- [ ] Any privacy claim in this copy is **literally true of the code as merged**,
      not of the code as intended
- [ ] N/A — this PR changes no user-visible copy

---

## Definition of done

- [ ] Tests exist for the new behaviour, and they fail without the change
- [ ] Docs that assert something about this code are updated in **this** PR
      (a doc that describes the old behaviour is now actively wrong)
- [ ] `docs/KNOWN-ISSUES.md` updated if this fixes or creates a known issue
- [ ] Anything deliberately left undone is filed as a `deferred` issue and
      linked here — not left as an untracked `TODO`

## Linked issues

<!-- Closes #N / Refs #N -->

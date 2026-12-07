# 18 — Feedback & Glitch-Report Pipeline

**Status:** Draft for founder ratification. Not yet in `03-build-plan.md` §8 as an OD.
**Filed:** 2026-10-22. **Provenance:** founder request 2026-10-22 — "record and send off our
notes about functionality, autocorrect, glitches, etc. … catch, describe, and report them in
real time"; later widened to "eventually more people than just me."

---

## 1. What this feature is

A pipeline that carries a *user-initiated* report of a keyboard problem (autocorrect miss,
prediction failure, layout glitch, reflect-card misfire) from the moment it is noticed on the
phone to a place the founder — later, the support/analysis loop — can act on it.

Three layers, each independently shippable:

| Layer | Process | Does | Must never do |
|---|---|---|---|
| L1 Capture | keyboard extension | one-tap flag + optional short typed note | touch the document proxy as a note source; write text to disk/UserDefaults; network |
| L2 Compose | host app | assemble report (flags + derived-signal context + free text; optional Foundation-Models narration) | send anything without an explicit user action |
| L3 Transport | host app → elsewhere | deliver queued reports | automatic/background telemetry |

**Non-goals:** automatic telemetry, crash reporting (separate `{{CRASH_PROVIDER}}` line in the
privacy policy), analytics, anything that fires without a user tap.

## 2. The constraints that actually decide the design

1. **PG001–PG010 guardrails** (`scripts/tests/fixtures/`): no text-capable fields on
   App-Group-serialized types (PG001), no keyboard network egress (PG003), no text in
   UserDefaults (PG004), no keyboard disk writes (PG006). A note typed *in the keyboard* is
   user-authored text flowing keyboard→host — a **new, audited exception** to the direction rule
   in `KeyboardBridgeTypes.swift` (precedent: `KeyboardConfig` carries `UserAuthoredText`
   host→keyboard). Requires its own PG-series test proving the note field is never fed from
   `UITextDocumentProxy`.
2. **Guideline 4.4.1** (`docs/compliance/app-store-review-readiness.md` §1.1): keyboards may
   "collect user activity only to enhance the functionality of the user's keyboard extension
   **on the iOS device**." A user-composed bug report the user explicitly submits is ordinary
   app behavior, not keyboard activity collection. **Automatic off-device transmission of
   anything derived from typing is the review risk and is out of scope by design.**
3. **Privacy policy** (`docs/compliance/privacy-policy-draft.md`): the draft already flags that
   a server round-trip is "the only feature that would change this policy" (line ~136).
   Because reports are user-initiated and user-authored, the honest framing is: *we transmit
   only what you explicitly choose to send us.* Policy amendment required before any L3 that
   leaves the device — including email.
4. **Full Access off ⇒ no capture.** App Group writes silently evaporate without Full Access
   (`SignalEmitter.isEnabled` gate; `FullAccessGate.swift`). Flags and in-keyboard notes
   therefore require Full Access. The keyboard must degrade gracefully: hide the flag control
   or tap-through to a "turn on Full Access to report" hint. The host app can always compose a
   report — capture-from-keyboard is the only gated part.
5. **Foundation Models device eligibility**: FM requires iPhone 15 Pro+; the founder's base
   iPhone 15 cannot run it. Conversational report-narration is therefore an *enhancement*;
   the typed form is the primary path and must stand alone.
6. **Keyboard memory budget** (CON1, <30 MB target): no report compilation, no queue
   management in the extension. The extension emits and flushes; everything else is host-side.

## 3. Design

### 3.1 Wire changes (minimal, allowlist-clean)

New closed types in `Shared/AuraSignalKit/`:

```swift
// New case on the existing SignalSourceTag enum:
case userFlag          // text-free; rides aura.recentSignals as-is

// New enum, text-free by construction:
public enum FlagCategory: String, Codable { case autocorrect, prediction, layout, reflectCard, other }

// New wire type, SEPARATE key — never merged into AuraSignal:
public struct UserAuthoredNote: Codable {
    public let bucket: Date        // 15-min rounded, same policy as AuraSignal
    public let category: FlagCategory
    public let text: String        // user's own words, hard cap 280 chars, enforced at construction
    // field allowlist strict; any unknown key fails decode → Diagnostics rejection counter
}
public static let recentNotesKey = "aura.recentNotes"   // new UserDefaults key, small ring (e.g. 20)
```

`UserAuthoredNote` is a deliberate sibling of `AuraSignal`, not a field on it — the fail-closed
decoder then *proves* signals stay text-free, and a regression that leaks text into signals is
caught by PG001 and by the host's rejection counter rather than silently shipped.

### 3.2 L1 — keyboard capture

- A flag control in the keyboard chrome (placement decision open, see OD-18.2). One tap →
  `SignalEmitter.emit(.userFlag, category:)`. Double-tap or a dedicated key opens the note
  field: a small SwiftUI sheet rendered by the keyboard, backed by a *separate*
  `@State` string, structurally unable to read the document proxy.
- Flush on dismissal alongside the existing `SignalSink.flush()`.
- No queue logic in the extension: the App Group *is* the queue, same as signals.

### 3.3 L2 — host compose

- New "Reports" surface (inside Settings → Diagnostics at first; promotion to its own screen
  later). Shows: recent flags joined to surrounding `AuraSignal`s by time bucket, the last
  autocorrect event reference from `RetroCorrector`/`AcceptedCorrections` (by ID, not text),
  and a free-text field.
- **Foundation Models narration (deferred, see §5 phasing):** talk-to-file, guided generation
  into the `ReportRecord` schema. Gated on FM availability; typed form is the fallback on
  iPhone 15.
- Output: `ReportRecord` (Codable) — schema version, timestamps (bucketed for keyboard-derived
  data; precise for the report itself, since the user authored it), category, signal context
  summary, free text, app/OS versions.

### 3.4 L3 — transport behind one protocol

```swift
public protocol ReportTransport {
    func submit(_ report: ReportRecord) async throws
    // Local queue in the host app's own container (JSONL). Opportunistic drain:
    // on foreground + BGTaskScheduler refresh. Never blocks the UI; failure = retry later.
}
```

Implementations, in the order they get built:

| Impl | Users | Backend | Verdict |
|---|---|---|---|
| **T1: Tailscale + JSONL endpoint** | founder only | ~100-line listener on the Linux dev box, appends one JSON line per report to an inbox directory on the Linux box, outside this repo, readable by pi directly or via a small MCP tool (`aura_reports`) | **v1.** Closest feedback loop: a flag made from the thumb lands in the dev agent's context. Requires Tailscale on phone + box. |
| **T0: share sheet / mailto** | any, zero infra | report serialized as JSON attachment | **Always-available fallback**, and the honest v1 fallback if Tailscale isn't set up. Scales to beta size fine; no aggregation. |
| **T2: hosted ingest** | beta and beyond | CloudKit public DB (zero-ops, Apple-native, Sign in with Apple free) or Supabase (richer queries) | **Deferred until >~20 beta reporters.** Decision OD-18.3. CloudKit private-DB-per-user keeps the "we can't read your data" story intact; public DB does not. |

Migrating T1→T2 is additive because both sit behind `ReportTransport` and the queue format is
the same JSONL.

## 4. Multi-user posture (the part that outlives v1)

- Every byte that leaves the phone was **typed or tapped by the user on purpose**. That is the
  line that keeps 4.4.1, the privacy policy, and the claims-language posture intact at any
  user count. No background sync of derived signals, ever, in this feature.
- The note channel needs the same scrutiny at scale as at n=1: the PG-style test that proves
  the note field is not a document-proxy straw is what makes "user-authored" a *verified*
  claim rather than a comment.
- Aggregate learning across users (e.g., "autocorrect flips X→Y for 12 users") is a **separate
  future feature** and would need its own consent, policy, and review analysis. Explicitly out
  of scope here.

## 5. Phasing (proposed tickets, Epic **FR**)

- **FR-1** `SignalSourceTag.userFlag` + `FlagCategory` + emitter path + tests (Epic S territory).
- **FR-2** Host: flag ingestion + Diagnostics "recent flags" strip joined to signal context (Epic A).
- **FR-3** Report compose UI (typed form) + `ReportRecord` + local JSONL queue.
- **FR-4** T1 transport: Linux endpoint (systemd service, token check, JSONL append) + opportunistic drain.
- **FR-5** T0 fallback: share-sheet export of the queue.
- **FR-6** (behind availability) FM conversational narration with guided generation.
- **FR-7** In-keyboard note field + `UserAuthoredNote` wire type + PG-test. **Largest privacy surface; do after FR-1..5 are proving value.**
- **FR-8** MCP tool on the Linux box surfacing reports to pi sessions.

Rough order of value per effort: FR-1/2/3/4 alone already close the loop end-to-end.

## 6. Open decisions

- **OD-18.1** — ratify this plan and the FR epic/namespace (README's ID list needs the new epic).
- **OD-18.2** — flag control placement in the keyboard chrome without breaking
  zero-dead-area/keyboard-craft rules (interacts with `top-bar-visual-spec.md`).
- **OD-18.3** — T2 backend choice when beta arrives (CloudKit public vs private vs Supabase).
- **OD-18.4** — whether in-keyboard notes (FR-7) ship before public beta or not at all.

## 7. Risks

| Risk | Mitigation |
|---|---|
| Note channel becomes an exfiltration path for typed text | FR-7 PG test: structural proof of no document-proxy dependency; fail-closed decoder |
| Reviewer reads flags as activity collection | Reports are user-initiated only; document in review notes; nothing automatic |
| Tailscale endpoint becomes a liability as users grow | It is founder-only by token check; T2 replaces it before anyone else's data touches it |
| FM unavailable on founder hardware | Typed form is primary, not fallback |

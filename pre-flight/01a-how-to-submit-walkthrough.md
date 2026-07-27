# How-To: Apple Developer Setup + Family Controls Entitlement (click-by-click)

**Companion to:** [`01-family-controls-entitlement-request.md`](01-family-controls-entitlement-request.md) (the *why* + justification text). This doc is the *how* — the exact clicks.
**Time:** ~20 min total. **Why now:** Apple publishes **no SLA** for this request and provides **no status UI**; 2026 forum reports run from days to more than two months. Submit early because the clock is Apple's.

> **Corrected 2026-07-26.** This line used to say the entitlement "gates both on-device Screen Time dev
> *and* App Store submission." **It does not gate on-device development.**
> `com.apple.developer.family-controls.development` is **self-serve** — you tick it in Xcode, no
> approval, no queue ([Apple — Requesting the Family Controls entitlement](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement),
> retrieved 2026-07-26) `[apple]`. Apple's manual grant is required **only for TestFlight and App Store
> distribution**. Also: the grant is **per App ID**, and each extension is its own App ID — approving
> `com.jasperdeen.aura` approves nothing else, so this walkthrough's §D must be repeated for
> `.deviceactivity`, `.shieldconfig` and `.shieldaction`. **Four requests, not one.**

---

## 0. Pick your bundle ID (decide once, before starting)

Convention: `com.<your-handle>.aura`. Must be globally unique; ideally a domain you control.
Default suggestion: **`com.jasperdeen.aura`** — confirm no other app of yours uses it.

Record it here once decided: `com.______________________.aura`

---

## A. Confirm Account Holder role (2 min)

Only the **Account Holder** can request Family Controls.

1. Sign in at **[developer.apple.com/account](https://developer.apple.com/account)**.
2. Top of page: your name shows a role badge.
   - **Account Holder** → ✅ proceed to B.
   - **Admin** → must transfer AH: **App Store Connect → Users and Access** → current AH reassigns to you.
3. **Membership tab** → confirm status is **Active** (not expired).

---

## B. Register the App ID (5 min)

1. **Account → Certificates, Identifiers & Profiles → Identifiers** (left nav).
2. **+** (top-left, under Identifiers heading).
3. Select **App** → Continue.
4. **Description:** `Aura`. **Bundle ID:** Explicit → `com.<your-handle>.aura`.
5. Capabilities list — check: **App Groups**, **Family Controls**.
6. **Continue → Register.**

### Add the App Group
1. **Identifiers → +** → select **App Groups**.
2. **Description:** `Aura shared`. **Identifier:** `group.com.<your-handle>.aura` → Continue → Register.
3. Back to your App ID → **App Groups → Edit** → check `group.com.<your-handle>.aura` → Save.

### Register the extension App IDs too — this IS needed for the entitlement request

Repeat §B for each of these, adding every one to the same App Group:

| Target | Bundle ID | Needs Family Controls (Distribution)? |
|---|---|---|
| Host app | `com.<your-handle>.aura` | ✅ |
| DeviceActivityMonitor extension | `com.<your-handle>.aura.deviceactivity` | ✅ |
| ShieldConfiguration extension | `com.<your-handle>.aura.shieldconfig` | ✅ |
| ShieldAction extension | `com.<your-handle>.aura.shieldaction` | ✅ |
| Keyboard extension | `com.<your-handle>.aura.keyboard` | ❌ deliberately not — see `01-…md` §4 |

> **Corrected 2026-07-26.** This step used to read *"Later, in Xcode: register keyboard/
> deviceactivity/shieldconfig/shieldaction as separate App IDs… **Not needed for the entitlement
> request.**"* That is backwards. **The grant is per App ID.** Approving the host app approves nothing
> else, and the documented 2026 failure mode is exactly this: the host app is approved, the extensions
> sit pending, and you cannot build a signed archive at all. Register all of them now and submit §C
> **four times**.

---

## B2. Add the *development* entitlement (2 min — do this before C)

In Xcode: target → **Signing & Capabilities → + Capability → Family Controls**. Xcode adds
`com.apple.developer.family-controls.development` to the entitlements file. **That is the whole
process — there is no approval step.** You can now build, run and debug shields on your own device,
including spike-2. Nothing below this line blocks that.

---

## C. Submit the Family Controls (Distribution) request — **repeat for all four App IDs** (10 min each)

1. **Identifiers** → click your App ID (`com.<your-handle>.aura`).
2. Find **Family Controls** in the capabilities list → click its link/Configure. (If you see "request needed," that's expected.)
3. You'll be routed to the **Capability Requests** tab. (Alt path: top-level **Certificates, Identifiers & Profiles → All Capability Requests / Capability Requests**.)
4. **Request** → **Family Controls (Distribution)**.
5. In the justification box, paste the tailored text from [`01-family-controls-entitlement-request.md`](01-family-controls-entitlement-request.md) §"What to write in the request" (swap in your bundle ID).
6. **Submit.** Confirmation email arrives at the Account Holder address.
7. **Log today's date** in the `01-…md` §5 submission log; **set a weekly calendar reminder**. There is no status UI and Apple does not chase you. **At three weeks of silence, file a [code-level support request](https://developer.apple.com/support/technical) with your Team ID** — that is the documented escalation path.
8. **Go back to step 1 and do it again for the next App ID.** Four in total.

---

## D. While you wait (don't block — and note how little is actually blocked)

- Send [`02-fda-lawyer-consult-briefing.md`](02-fda-lawyer-consult-briefing.md) to 2–3 digital-health attorneys (ask for a fixed-fee wellness memo).
- Run [`spike-1-keyboard-read/`](spike-1-keyboard-read/) on the iPhone 15 — independent of the entitlement. **Include the Full-Access-OFF read test** (KNOWN-7).
- Run **spike-2** on the development entitlement. It is not blocked and never was.
- Build scope §A-0 / §A-1 / §A-2 (offline keyboard, classifier, nudge). None need any entitlement.

---

## Report back (so docs get finalized)

1. Bundle ID chosen: `com.__________.aura`
2. Account role: Account Holder ✅ / Admin / other
3. Family Controls request submitted on: `____/____/____`

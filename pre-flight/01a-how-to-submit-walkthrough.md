# How-To: Apple Developer Setup + Family Controls Entitlement (click-by-click)

**Companion to:** [`01-family-controls-entitlement-request.md`](01-family-controls-entitlement-request.md) (the *why* + justification text). This doc is the *how* — the exact clicks.
**Time:** ~20 min total. **Why now:** Family Controls has **days-to-weeks** of Apple review lead time and gates both on-device Screen Time dev *and* App Store submission.

---

## 0. Pick your bundle ID (decide once, before starting)

Convention: `com.<your-handle>.aura`. Must be globally unique; ideally a domain you control.
Default suggestion: **`com.jasper.aura`** — confirm no other app of yours uses it.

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

> (Later, in Xcode: register keyboard/deviceactivity/shieldconfig/shieldaction as separate App IDs and add them to this same App Group. Not needed for the entitlement request.)

---

## C. Submit the Family Controls entitlement request (10 min — the time-critical one)

1. **Identifiers** → click your App ID (`com.<your-handle>.aura`).
2. Find **Family Controls** in the capabilities list → click its link/Configure. (If you see "request needed," that's expected.)
3. You'll be routed to the **Capability Requests** tab. (Alt path: top-level **Certificates, Identifiers & Profiles → All Capability Requests / Capability Requests**.)
4. **Request** → **Family Controls (Distribution)**.
5. In the justification box, paste the tailored text from [`01-family-controls-entitlement-request.md`](01-family-controls-entitlement-request.md) §"What to write in the request" (swap in your bundle ID).
6. **Submit.** Confirmation email arrives at the Account Holder address.
7. **Log today's date** in `01-...md` acceptance checklist; **set a weekly calendar reminder** to check status. Apple does not proactively chase you.

---

## D. While you wait (don't block)

- Send [`02-fda-lawyer-consult-briefing.md`](02-fda-lawyer-consult-briefing.md) to 2–3 digital-health attorneys (ask for a fixed-fee wellness memo).
- Run [`spike-1-keyboard-read/`](spike-1-keyboard-read/) on the iPhone 15 — independent of the entitlement.

---

## Report back (so docs get finalized)

1. Bundle ID chosen: `com.__________.aura`
2. Account role: Account Holder ✅ / Admin / other
3. Family Controls request submitted on: `____/____/____`

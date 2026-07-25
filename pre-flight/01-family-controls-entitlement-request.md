# Pre-flight 01 — Family Controls Entitlement Request

**Status:** 🔥 DO THIS FIRST. **Days-to-weeks Apple review time** and it gates both development-on-device AND App Store distribution. Every day delayed = a day added to launch.
**Owner:** Jasper (must be **Account Holder** role on the Apple Developer account — not just Admin).
**Estimated effort:** 15 min to submit; then wait.

---

## Why this is first

The Screen Time API (FamilyControls → DeviceActivity → ManagedSettings) is the **only production-legal way to restrict apps on iOS** (see `research/ios-rescope-investigation.md`). It requires the `com.apple.developer.family-controls` entitlement, which Apple grants **manually per app**. You cannot develop the shielding feature on your iPhone 15, nor submit to the App Store, without it.

- Verified process (July 2026): [Apple — Requesting the Family Controls entitlement](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement)
- [Apple — Configuring Family Controls (Xcode)](https://developer.apple.com/documentation/xcode/configuring-family-controls)

---

## Step-by-step

> ⚠️ **Only the Account Holder** can submit. Confirm your role at [developer.apple.com/account](https://developer.apple.com/account) → your name has "Account Holder" next to it. If not, you'll need the AH to do this, or transfer AH.

1. Sign in to [developer.apple.com](https://developer.apple.com) → **Account** → **Certificates, Identifiers & Profiles**.
2. **Identifiers** → select your App ID (register one first if needed — see "Register your App ID" below).
3. Go to the **Capability Requests** tab.
4. Find **Family Controls (Distribution)** → request it.
5. Apple reviews; you'll get an email at the Account Holder address. **Typical: a few days; can stretch to weeks.**
6. Once approved, in Xcode: target → **Signing & Capabilities** → **+ Capability** → **Family Controls**. Add it to **both** the host app AND each Screen Time extension target (DeviceActivityMonitor, ShieldConfiguration, ShieldAction).
7. In code: call `AuthorizationCenter.shared.requestAuthorization(for: .individual)` on first launch (`.individual` = the user authorizing their own device; `.child` = guardian flow, not v1).

---

## Register your App ID (if not done)

Bundle ID convention: `com.jasper.aura` (host app). Reserve these for later extensions:
- `com.jasper.aura.keyboard` (custom keyboard)
- `com.jasper.aura.deviceactivity` (DeviceActivityMonitor extension)
- `com.jasper.aura.shieldconfig` (ShieldConfiguration extension)
- `com.jasper.aura.shieldaction` (ShieldAction extension)

Enable an **App Group**: `group.com.jasper.aura` (shared keyboard↔app container — also needed for `flutter_secure_storage` Keychain Sharing).

---

## What to write in the request (copy-paste draft)

Apple asks for a justification. Keep it factual, specific, and non-medical (decision #1: wellness-only). Tailor the bracketed parts.

> **App name:** Aura
> **Bundle ID:** com.jasper.aura
>
> **Description of Family Controls use:**
> Aura is a wellness app that helps adults pause and reflect before sending text messages they may regret. The user configures, at onboarding, a small set of their own apps (for example, specific social or messaging apps) that they want temporarily restricted when they notice themselves escalating emotionally.
>
> We use the Screen Time API as follows:
> - **FamilyControls / FamilyActivityPicker:** the user explicitly selects which of *their own* apps and categories to include. Aura never selects apps on the user's behalf.
> - **DeviceActivity:** schedules a time-bounded cooldown window of **user-chosen length** (the user sets the duration per rule — from minutes up to a sane maximum) that begins when the user's self-defined trigger fires.
> - **ManagedSettings:** applies a shield to the user's pre-selected apps only during that cooldown, then automatically clears it.
> - **ShieldConfiguration / ShieldAction:** presents a custom, non-alarming shield UI with a supportive message and a way back to the host app.
>
> **This is a self-regulation tool for the device owner (`.individual` authorization), not parental control of another person's device.** The user is always in control: they pre-select the apps, set the sensitivity, and can dismiss or override any restriction at any time via iOS Settings (Screen Time → Apps with Screen Time Access), as designed by the platform.
>
> Aura makes no medical or diagnostic claims. It is a wellness/reflection aid.

---

## While you wait (don't block on this)

- You can still develop the **keyboard + classifier + reflect-card** spike (Pre-flight spike-1) *without* the entitlement — Screen Time is the only gated part.
- Draft the FDA-lawyer briefing (`02`) and privacy posture (`03`) in parallel.
- When the entitlement lands, do the **Screen Time spike** (apply/lift a shield on a pre-selected app for 5 min).

---

## Acceptance criteria for this task

- [ ] App ID(s) registered with the bundle-ID convention above
- [ ] App Group `group.com.<your-domain>.aura` created
- [ ] Family Controls (Distribution) request **submitted** — record the date: `_______`
- [ ] (Later) entitlement approved → added to host app + extension targets in Xcode

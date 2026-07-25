# Spike 2 — Screen Time Shield Apply/Lift (throwaway)

**Goal:** prove the **only production-legal iOS app-blocking primitive** works the way we need:
1. ✅ `FamilyActivityPicker` lets the user pick their own apps.
2. ✅ `ManagedSettings` applies a **shield** to those apps.
3. ✅ `DeviceActivity` + `DeviceActivityMonitor` can apply the shield on a **time-bounded cooldown** and **lift it automatically** after a user-chosen duration (minutes → a capped max; this proves the mechanism, including for long multi-hour windows).
4. ✅ `ShieldConfiguration` shows our custom shield UI.
5. ✅ The whole thing is **user-overridable** from Settings (by design — verify, don't fight it).

**Prerequisite:** 🔒 **Family Controls entitlement granted** (`pre-flight/01`). This spike cannot run without it. Do not start until approved.
**Time:** 2–4 hours at a Mac. **Throwaway.**
**Platform:** iOS, iPhone 15.

> This proves the deferred-shield half of the Aura loop (`planning/02-architecture.md` §1). The real-time half (keyboard detection) is proven by spike-1.

---

## What you're validating (and what you're not)

- **Validating:** that a shield can be applied to *pre-selected apps* and *auto-lifted after a short window*. This is the realistic Aura blocking mechanism.
- **NOT validating:** real-time content → dynamic app disable. That's confirmed impossible (`research/ios-rescope-investigation.md`). Don't try it here.

---

## Step 1 — Project setup

1. New Xcode project: **iOS App**, Swift, SwiftUI. Name `AuraSpike2`.
2. **Signing & Capabilities → + Capability → Family Controls** (only available once entitlement is granted). Add to the host app target.
3. Set bundle ID `com.[your-domain].auraspike2`, App Group `group.com.[your-domain].aura` (reuse the real one if it exists).

## Step 2 — Extensions (three targets)

Add **three** extension targets via File → New → Target:
- **Device Activity Monitor Extension** → `AuraDeviceActivity`
- **Shield Configuration Extension** → `AuraShieldConfig`
- **Shield Action Extension** → `AuraShieldAction`

Add the **Family Controls** capability to each (they each need it). Add each to the App Group.

## Step 3 — Host app: request authorization + pick apps + start a cooldown

`AuraSpike2App.swift` / a `Coordinator`:

```swift
import SwiftUI
import FamilyControls
import DeviceActivity
import ManagedSettings

// SPIKE ONLY — proves shield apply/lift. Throwaway.
struct ContentView: View {
    private let store = ManagedSettingsStore(named: .init("aura-cooldown"))
    private let center = DeviceActivityCenter()
    @State private var picker = FamilyActivityPicker()  // shown in a sheet
    @State private var selection = FamilyActivitySelection()
    @State private var status = "Idle"

    var body: some View {
        VStack(spacing: 20) {
            Text("Aura Spike 2 — Shield Apply/Lift").font(.headline)
            Text(status)
            Button("1) Pick apps") { showPicker = true }
            Button("2) Start 2-min cooldown") { startCooldown() }
            Button("3) Clear shield now") { clearShield() }
        }
        .sheet(isPresented: $showPicker) {
            FamilyActivityPicker(selection: $selection)
        }
    }
    @State private var showPicker = false

    func startCooldown() {
        guard !selection.applicationTokens.isEmpty else { status = "Pick apps first"; return }
        // Apply shield immediately
        store.shield.applications = selection.applicationTokens
        status = "Shielded for 2 min"

        // Schedule an automatic lift after 2 min via DeviceActivity
        var schedule = DeviceActivitySchedule(intervalStart: Date() + 120,
                                              intervalEnd: Date() + 121)
        let monitor = DeviceActivityMonitor()  // see extension below
        // (In production this lives in the DeviceActivityMonitor extension; the spike
        //  can also just clear via a Timer in the host for proof-of-concept.)
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) {
            store.clearAllSettings()
            status = "Shield lifted after 2 min"
        }
    }
    func clearShield() { store.clearAllSettings(); status = "Cleared manually" }
}
```

> Spike simplification: the auto-lift here uses a host-app `Timer`. In production this **must** move to the **DeviceActivityMonitor extension** so it works when the host app is backgrounded — that's the real test of the deferred-shield architecture. The extension pattern is below.

## Step 4 — DeviceActivityMonitor extension (the production pattern)

In the `AuraDeviceActivity` target, replace the monitor:

```swift
import DeviceActivity
import ManagedSettings

class Monitor: DeviceActivityMonitor {
    let store = ManagedSettingsStore(named: .init("aura-cooldown"))

    // Fires when a scheduled cooldown interval STARTS
    override func intervalDidStart(for activity: DeviceActivityName) {
        // Read the user's pre-selected apps (passed via shared App Group)
        if let tokens = loadSelectionFromAppGroup() {
            store.shield.applications = tokens
        }
    }

    // Fires when the cooldown ENDS → auto-lift
    override func intervalDidEnd(for activity: DeviceActivityName) {
        store.clearAllSettings()
    }

    private func loadSelectionFromAppGroup() -> Set<ApplicationToken>? {
        // Read the FamilyActivitySelection encoded by the host app
        // from the shared App Group container (UserDefaults(suiteName:)).
        // Implementation detail — decode the stored tokens.
        return nil
    }
}
```

## Step 5 — ShieldConfiguration extension (custom shield UI)

In `AuraShieldConfig`, return a calm, non-alarming shield:

```swift
import ManagedSettings
import ManagedSettingsUI
import SwiftUI

class ShieldConfig: ShieldConfigurationDataSource {
    override func configuration(shielding application: Application) -> ShieldConfiguration {
        ShieldConfiguration(
            backgroundBlurStyle: .systemMaterial,
            backgroundColor: UIColor.systemTeal.withAlphaComponent(0.2),
            icon: UIImage(systemName: "leaf"),
            title: ShieldConfiguration.Label(text: "Taking a breather", color: .label),
            subtitle: ShieldConfiguration.Label(text: "You asked Aura to pause this app for a few minutes.", color: .secondaryLabel),
            primaryButtonLabel: ShieldConfiguration.Label(text: "Open Aura", color: .white),
            primaryButtonBackgroundColor: .systemTeal,
            secondaryButtonLabel: nil
        )
    }
}
```

## Step 6 — Run on iPhone 15

1. Run the host app.
2. On first launch it must call `AuthorizationCenter.shared.requestAuthorization(for: .individual)` (do this in `init`) — accept the system prompt.
3. **1) Pick apps** → choose e.g. Twitter/Snapchat from the picker.
4. **2) Start 2-min cooldown** → switch to the picked app → confirm the **shield appears** with your custom UI.
5. Wait 2 min (or tap **3) Clear**) → confirm the shield **lifts** and the app opens normally.

---

## Acceptance criteria

- [ ] `requestAuthorization(for: .individual)` succeeds (the user authorizes *their own* device).
- [ ] `FamilyActivityPicker` lets the user select their own apps.
- [ ] Shield appears on a pre-selected app within ~1–2 s of `store.shield.applications = …`.
- [ ] Custom `ShieldConfiguration` renders (calm copy, "Open Aura" button).
- [ ] Shield auto-lifts after the cooldown (in the extension, not just host timer).
- [ ] User can override via **Settings → Screen Time → Apps with Screen Time Access** (verify, don't fight).
- [ ] No console errors about missing entitlements.

## If something fails

- **`requestAuthorization` errors / no prompt:** entitlement not granted on this target, or AH hasn't approved yet. Re-check `01`.
- **Shield doesn't appear:** most common cause is `applicationTokens` being empty — confirm the picker actually populated `selection.applicationTokens` (categories ≠ applications).
- **Auto-lift doesn't fire from background:** the host-`Timer` lift only works foregrounded; you **must** use the DeviceActivityMonitor extension for background reliability — this is the key thing the spike tests.
- **Extension not receiving callbacks:** the `DeviceActivitySchedule` / `startMonitoring` call must come from the host app; the monitor extension only receives the lifecycle callbacks.

---

## After the spike

- Record the actual apply/lift latency and any background-reliability caveats in `notes/spike-2-results.md`.
- This spike validates the `02-architecture.md` §2.3 iOS restriction layer. Once both spike-1 and spike-2 pass, **every hard iOS link in the Aura loop is proven**.

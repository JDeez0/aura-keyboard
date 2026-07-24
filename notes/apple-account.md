# Apple Developer Account — Confirmed Details

**Confirmed 2026-07-24** by Jasper (from developer.apple.com/account → Membership tab).

| Field | Value |
|---|---|
| **Name** | Jasper Holiman Deen |
| **Email** | jasperhdeen@gmail.com |
| **Entity type** | **Individual** (sole owner = Account Holder) |
| **Program** | Apple Developer Program |
| **Team ID** | `3X37886R5C` |
| **Renewal date** | April 13, 2027 |
| **Annual fee** | US$99 |

## Role clarification (why "Developer" label is not a blocker)

The **Profile** tab shows "Roles: Developer" — this is *profile-personalization metadata*, not a permission tier.

The **Membership** tab shows "Enrolled as: **Individual**" — this is what governs permissions. On an Individual account there is a single seat; the person who enrolled **is** the Account Holder with full powers.

✅ **Jasper can do everything required for Aura:**
- Request Family Controls entitlement
- Create certificates, identifiers, profiles
- Sign apps for device + distribution
- Submit to the App Store
- Accept legal agreements (Paid Applications already accessible)

## Implications for the build

- **Bundle ID** must be globally unique; default suggestion `com.jasper.aura` (or `com.jasperholimandeen.aura` if `jasper` could collide). Pick once — it's permanent after App Store ship.
- **App Group** will be `group.com.<chosen-bundle-stem>.aura`.
- **Signing:** "Team" in Xcode = "Personal Team (Jasper Holiman Deen)" / Team ID `3X37886R5C`.
- Since it's Individual, the **App Store seller name** will be "Jasper Holiman Deen" (personal name, not a company). Fine for beta/v1; revisit if a company entity is formed pre-launch (requires D-U-N-S + org account migration).

## Sensitive (do not commit publicly)
Phone and street address live on Apple's site, not in this repo. Not reproduced here.

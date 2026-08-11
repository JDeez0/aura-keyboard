# minimal-kbd — the KNOWN-12 control experiment

**Why this exists.** Three days of KNOWN-12 investigation compared Aura only against
Gboard — a different codebase, toolchain, SDK, signing chain, and install path all at
once. No experiment ever separated "Aura's code causes the severe variant" from "this
environment causes it." This probe is that experiment: Apple's stock keyboard template,
built and installed through the identical pipeline, under a fresh bundle identity.

**What it deliberately does NOT do:** no height constraint, no timers, no private-API
reads, no classifier/lexicon loading, no app-group access, `RequestsOpenAccess: false`,
root view untouched. The only addition is passive on-screen display + os_log of public
geometry (never text).

## Build & install (same pipeline as Aura)

1. On Linux (repo root), generate the project:
   `xcodegen generate --spec tools/minimal-kbd/project.yml --project tools/minimal-kbd`
   (same XcodeGen bootstrap as `tools/xcodeproj/generate.sh`; see
   `docs/ios-xcodeproj-generation.md`).
2. Sync `tools/minimal-kbd/` to the VM, build scheme `ProbeHost` the same way as Aura
   (GUI-session build per `docs/DEVICE-BRINGUP.md` §4.2, `AURA_DEVELOPMENT_TEAM`
   exported). Verify the built `.appex` with `strings` per the standing rule.
3. `tar` the `.app` back, `pymobiledevice3 apps install`, enable "KbdProbe" in
   Settings → General → Keyboard → Keyboards.

## Protocol (identical to the lockup repro)

Open the ProbeHost app, focus the text field, switch to the KbdProbe keyboard, then
dismiss/reopen the keyboard 6+ times in the same field. The host app shows every
system-reported `endHeight` on screen; the keyboard shows its own live `view`/`window`
heights on its face. Repeat the same burst in Safari/Notes for host-app parity with the
Aura repros. Run `pymobiledevice3 syslog live` filtered on `kbdprobe` if a capture is
wanted; the on-screen numbers alone are decisive for the main question.

## Reading the result

| Outcome | Meaning | Next step |
|---|---|---|
| Probe's container also grows / hits full screen / locks up | KNOWN-12 is **environmental** (toolchain SDK, install path, device/OS, or platform bug) — every Aura-code hypothesis is exonerated at once | Rebuild the probe with the iOS 26 SDK (Xcode 26) and repeat: if that heals it, the iOS 18.2-SDK-on-iOS-26.5 compatibility path is the root cause and Aura needs the same rebuild (mandatory for App Store since 2026-04-28 anyway). If it still fails on the new SDK: platform bug, file Feedback with this dramatically stronger evidence. |
| Probe behaves normally (settled height every cycle) | KNOWN-12 follows **Aura's code/config** | Binary-search Aura's differences on the same device: (1) diagnostics kill-switch build, (2) `useRootViewPositionFix`/`useCooperativeContainerFill` off, (3) classifier load stubbed, (4) per-appearance XPC stubbed, (5) `RequestsOpenAccess` parity arm on the probe. |
| Probe shows the mild, self-correcting flicker only | Matches the public reports — environment produces the common hiccup, Aura amplifies it | Same binary search, but the amplifier hunt is confirmed as the right frame. |

Fresh bundle IDs (`com.jasperdeen.kbdprobe*`) are deliberate: they double as the
"different bundle identity" test — per-identity host-side cached size state (the
`UIKeyboardUIService` slot-pool hypothesis) cannot apply to a first-ever identity.

This probe never ships and is excluded from release packaging (it lives outside
`app-host/`; nothing references it from `Aura.xcodeproj`).

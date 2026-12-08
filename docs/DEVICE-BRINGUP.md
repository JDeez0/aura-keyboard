# Getting Aura onto a real device

The other half of [DEVELOPMENT.md](DEVELOPMENT.md). That file says *how we
build*; this one says *how the code reaches a phone* — the machines involved,
the access you need, and the failures that look like something else.

As of 2026-08-02 the iOS chain is verified end to end — generate, build, sign,
install — on a physical iPhone. On-device *behaviour* is a separate question and
is not yet systematically measured; see §5.

**Doing an actual test pass — the runbook a fresh Claude session should follow, including what to
do if it can't reach the VM/phone directly — is [DEVICE-TEST-PASS.md](DEVICE-TEST-PASS.md).** This
file is the reference for the machines and the mechanics; that one is the procedure.

---

## 1. The machines

There is one shared setup. You work against it over the LAN.

```
   your laptop
        │  ssh
        ▼
   Linux host ──── USB ──── iPhone / Android phone
        │
        │  QEMU, port 2223 -> guest :22
        ▼
   macOS VM (Xcode 16.2, iPhoneOS 18.2 SDK)
```

Two consequences drive everything below:

- **Signing happens only on the VM.** `codesign` is Apple's, and there is no
  substitute. Everything *else* iOS — including generating `Aura.xcodeproj` —
  runs on Linux.
- **The phones are on the Linux host, not the VM.** The VM is a guest with no
  physical USB, so a build produced on the Mac is copied to Linux and installed
  from there.

### Getting access

Ask the project owner for:

| | |
|---|---|
| the Linux host's LAN address | e.g. `10.0.0.x` |
| your account + SSH key on the Linux host | Android work, and all device installs |
| your account + SSH key on the macOS VM | iOS builds |
| `AURA_DEVELOPMENT_TEAM` | the Apple Team ID, 10 chars — deliberately never in git |

QEMU forwards the VM's SSH to `0.0.0.0:2223` on the Linux host, so from anywhere
on the LAN the VM is a **direct** hop — you do not tunnel through Linux to reach
it.

```sh
# ~/.ssh/config
Host aura-mac
    HostName <linux-host-ip>
    Port 2223
    User <your-vm-user>
    IdentityFile ~/.ssh/<your-key>

Host aura-linux
    HostName <linux-host-ip>
    User <your-linux-user>
    IdentityFile ~/.ssh/<your-key>
```

The repo is already cloned on the VM at `~/aura-keyboard`.

The Team ID is a per-developer secret in this project: `project.yml` resolves it
from `$(AURA_DEVELOPMENT_TEAM)` precisely so it never lands in a committed file.
Export it in your shell; do not write it into the spec. Account details live in
`notes/apple-account.md`, which points at a gitignored `apple-account.local.md`
that is not distributed — ask, don't reconstruct.

### Jasper's own machine — direct VM access, no hop through the brother's account

As of 2026-08-07, Jasper's own machine has `aura-mac` configured for real (not a
placeholder to fill in) — a dedicated keypair (`~/.ssh/aura_macvm`), generated on
that machine and appended to the VM's `~/.ssh/authorized_keys`, with an
`aura-mac` entry in `~/.ssh/config` pointing straight at the brother's LAN IP,
port 2223. `ssh aura-mac` from Jasper's machine reaches the VM directly — no
password, and no need to shell into the brother's own account first. That's
just this doc's §1 diagram's "QEMU forwards to `0.0.0.0:2223`" point, exercised
for real: the VM has always been a direct hop from anywhere on the LAN, the
brother's account was only ever needed because earlier sessions didn't have a
key yet.

`idevice_id`, `pymobiledevice3` (in a venv at `~/opt/pmd3-venv`, matching the
convention already used on the brother's Linux host), and `usbmuxd` are also
installed on Jasper's machine now. So when the iPhone is plugged into **his own**
machine rather than his brother's:

```sh
ssh aura-mac 'cp ~/build.sh ~/build.command && chmod +x ~/build.command && open ~/build.command'
ssh aura-mac 'tail -f /tmp/aura-build.log'
# once BUILD SUCCEEDED:
ssh aura-mac 'cd /tmp/aura-device/Build/Products/Debug-iphoneos && tar cf - AuraHost.app' | tar xf -
idevice_id -l                                    # confirm the phone is seen locally
~/opt/pmd3-venv/bin/pymobiledevice3 apps install AuraHost.app
```

The brother's Linux host (`ldeen@10.0.0.135`, password-gated, the pty-based
workaround documented in DEVICE-TEST-PASS.md) is still the right path on any
*other* machine, or on any occasion the phone is plugged into the brother's
computer instead — it's not being retired, just no longer the only way in.

### Which machine for which job

| Task | Machine |
|---|---|
| Classifier train/eval/bias audit, privacy guard, `scripts/check.sh` | any Linux box |
| Android `:core` + `:classifier` tests | any Linux box, no SDK needed |
| Android `:app` build + install | Linux with an SDK; phone on USB |
| Generating `Aura.xcodeproj` | **Linux** — XcodeGen runs there (see §4.1) |
| `xcodebuild`, signing, XCTest | `aura-mac` |
| Installing the `.app` on the iPhone | Linux (§4.4) |
| Memory / thermal / battery numbers | **physical iPhone only** — see §6 |

---

## 2. Linux-only work (most of the repo)

No VM, no phone, no dependencies to install:

```sh
bash scripts/setup.sh      # hooks + local config
bash scripts/check.sh      # the full Linux gate — run before opening a PR
bash scripts/test.sh       # all Python suites
bash scripts/classifier.sh # regenerate, retrain, evaluate, quality gates
```

Python is **stdlib only, deliberately** — the primary dev box has no pip and no
root. If a change needs a third-party package, it runs on the Mac and the script
says so at the top.

Swift *can* be compiled on Linux here, but only the parts with no Apple
frameworks: `scripts/swift_bootstrap.sh` builds a sysroot and
`scripts/swift_test.sh` runs the classifier's XCTest suite (21 tests, one
skipped — CryptoKit is unavailable off-Apple, so the `model_sha256` check can
only run on the Mac). See [swift-on-linux.md](swift-on-linux.md). Anything
touching UIKit or the keyboard extension is Mac-only.

---

## 3. Android

### 3.1 Without an Android SDK

`android/settings.gradle.kts` includes `:app` **only if an SDK is present**.
That is not a convenience — applying the Android plugin without an SDK fails at
*configuration* time, which would take down `:core` too, and `:core` holds every
line of safety-critical logic (suppression gates, rule evaluator, lockout
clamp). Guarding the include keeps those testable on a bare Linux box.

```sh
bash scripts/android_bootstrap.sh    # JDK 21 + Gradle 8.14 into ~/.local, no root
source scripts/android_env.sh
cd android && gradle :core:test :classifier:test
```

**The failure mode to watch for:** running `gradle assemble` with no SDK, seeing
BUILD SUCCESSFUL, and believing an APK was produced. It wasn't — `:app` was
silently excluded. The `auraBuildScope` task prints the actual module list for
exactly this reason. Read it before trusting a green build.

### 3.2 With an SDK — building and installing the app

```sh
export ANDROID_HOME=~/Android/Sdk       # or set sdk.dir in android/local.properties
cd android && gradle :app:assembleDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

Application id is **`com.jasper.aura`** — note this is *not* the iOS bundle id
(`com.jasperdeen.aura`). They differ historically; don't "fix" one to match the
other, as the iOS App Group and provisioning are keyed to theirs.

`compileSdk`/`targetSdk` are pinned to **35** (Android 15), not 36, because AGP
8.7.x doesn't support 36 — bumping the target means bumping AGP first. Debug
builds deliberately do **not** use `applicationIdSuffix`, so a debug install
replaces the release one rather than sitting alongside it.

An Aura keyboard on Android is an **IME**: after install, enable it under
Settings → System → Languages & input → On-screen keyboard, then switch to it
from the keyboard picker. Installing alone does nothing visible.

---

## 4. iOS

### 4.1 Generate the project — on Linux

`Aura.xcodeproj` is generated by XcodeGen from `app-host/ios/project.yml`, and
XcodeGen runs on Linux (its own CI has a `run-linux` job; nothing in its
dependency graph is Apple-only).

```sh
bash tools/xcodeproj/generate.sh
python3 tools/xcodeproj/validate_pbxproj.py
```

The one obstacle is Yams' C target failing on a missing `stdlib.h` — this box
has no system libc headers. `scripts/swift_env.sh` exports `SDKROOT` pointing at
the hand-built sysroot and fixes it. Full account in
[ios-xcodeproj-generation.md](ios-xcodeproj-generation.md).

Never edit the project in Xcode's UI expecting it to survive — `project.yml` is
the source of truth and regeneration discards UI edits.

### 4.2 The code-signing trap — read this before building

**A build launched over SSH cannot code sign.** `codesign` needs the private key
from the login keychain, and an SSH session runs in its own security session
where that keychain is locked. You get:

```
/tmp/.../Aura.app: errSecInternalComponent
Command CodeSign failed with a nonzero exit code
```

and — misleadingly — `security find-identity -v -p codesigning` reports
**`0 valid identities found`** over SSH while reporting **1** in the GUI session.
The identity is fine. The session is the problem.

The fix is to launch the build *into* the VM's logged-in GUI session, where the
keychain is already unlocked. Write it as a `.command` file and `open` it:

```sh
ssh aura-mac 'cp ~/build.sh ~/build.command && chmod +x ~/build.command && open ~/build.command'
ssh aura-mac 'tail -f /tmp/aura-build.log'    # the script redirects its own output there
```

`open` goes via LaunchServices and needs no extra permission. Driving Terminal
with `osascript` also works, but the first attempt raises a TCC Automation
consent dialog **on the VM's screen** and blocks silently until someone clicks
Allow — which nobody sitting at their own laptop will see.

Do not run two builds against the same `-derivedDataPath` at once; they collide
on `build.db` and one dies with `database is locked`.

### 4.3 The build

```sh
cd ~/aura-keyboard
xcodebuild -project Aura.xcodeproj -scheme AuraHost \
  -configuration Debug -destination "generic/platform=iOS" \
  -derivedDataPath /tmp/aura-device \
  AURA_DEVELOPMENT_TEAM=<team-id> -allowProvisioningUpdates build
```

`-allowProvisioningUpdates` lets Xcode register the app ids and pull profiles
rather than failing on a missing one.

Before shipping a build, confirm the bundled model is the current one — the
keyboard silently scores against whatever `nb_v0.json` was in the bundle at
compile time:

```sh
python3 -c 'import json;print(json.load(open("app-host/keyboards/ios/nb_v0.json"))["scoring"])'
```

`min_matched_features` must be present and non-null. A `None` there means the
bundle predates the evidence floor and the keyboard will nudge on two-word
inputs — see [fixes/evidence-floor-fix.md](fixes/evidence-floor-fix.md).
`scripts/sync_classifier_model.py` is what keeps the two copies aligned.

### 4.3a Building without the VM — Codemagic, from this Linux host

`codemagic.yaml` defines one workflow, `ios-dev-sideload`, on a macOS 26 / Xcode
26.6 image. It has no `triggering:` block on purpose: a build starts only when
asked, so a push can never spend the free minutes. Both halves are available
from Linux.

The API token and app id are in `~/.config/planetc/codemagic.env` (user-local,
never in the repo). The Aura app id is **not** the one in that file's
`CODEMAGIC_APP_ID` — that file belongs to `planetc`; list the account's apps and
pick the one whose repository is `JDeez0/aura-keyboard`:

```sh
set -a; . ~/.config/planetc/codemagic.env; set +a
curl -s -H "x-auth-token: $CODEMAGIC_API_TOKEN" https://api.codemagic.io/apps |
  python3 -c 'import json,sys;[print(a["_id"], a["appName"]) for a in json.load(sys.stdin)["applications"]]'
# aura-keyboard is 6a7f5b0ca38b2a4b8fc7410e (as of 2026-12-07)

AURA_APP=6a7f5b0ca38b2a4b8fc7410e
curl -s -X POST -H "x-auth-token: $CODEMAGIC_API_TOKEN" \
     -H "Content-Type: application/json" \
     -d "{\"appId\":\"$AURA_APP\",\"workflowId\":\"ios-dev-sideload\",\"branch\":\"main\"}" \
     https://api.codemagic.io/builds          # -> {"buildId": "..."}

curl -s -H "x-auth-token: $CODEMAGIC_API_TOKEN" \
     https://api.codemagic.io/builds/<buildId>  # status + per-step buildActions
```

A failed step's log is `https://api.codemagic.io/builds/<buildId>/step/<actionId>`
with the same token; the compiler diagnostics are in there as HTML spans (strip
them before reading). The artifact URL is in the build's `artefacts` field and
downloads with the same header.

**This is the only type-check the keyboard target gets.** `AuraKeyboardController.swift`
is excluded from `Package.swift`, and `swift_parse_check.sh` is syntax-only — on
2026-12-07 the first build of `main` found a call to a method that had never
existed on the receiver, introduced three months earlier. Run this after any
controller change before trusting a green Linux gate.

### 4.4 Installing on the phone

The iPhone is on the **Linux** host, and its iOS is newer than the VM's Xcode
supports, so `xcrun devicectl` from the VM will not talk to it. Install from
Linux with `pymobiledevice3` over plain lockdown, which doesn't care about the
version gap.

```sh
# on the Linux host
idevice_id -l                         # confirm the phone is paired and visible
mkdir -p ~/builds && cd ~/builds
ssh aura-mac 'cd /tmp/aura-device/Build/Products/Debug-iphoneos && tar cf - Aura.app' | tar xf -
pymobiledevice3 apps install Aura.app
pymobiledevice3 apps list --userspace | grep jasperdeen   # note: --userspace, not --user
```

Use **tar over ssh**, not `scp -r` or `rsync`. tar preserves symlinks and
permission bits; breaking either invalidates the code signature, and the phone
then rejects the app with an error that points nowhere near the real cause.
(macOS also ships rsync 2.6.9, which rejects modern flags outright.)

**Verify the provisioning profile before uploading.** A failed install surfaces
as `ApplicationVerificationFailed ... 0xe8008015`, which reads like a signing
problem but almost always means *this phone is not in the profile*:

```sh
openssl smime -inform der -verify -noverify -in Aura.app/embedded.mobileprovision 2>/dev/null |
  plutil -extract ProvisionedDevices xml1 -o - -
# must contain the UDID from `ideviceinfo -k UniqueDeviceID`
```

If it doesn't, register the device at developer.apple.com → Devices and rebuild.
Two things to know: a UDID **cannot be edited** after registration, so a typo
means adding a second, correct entry; and Xcode caches profiles, so force a
fresh download by moving the cache aside (move, don't delete):

```sh
ssh aura-mac 'mkdir -p ~/profile-stash && mv ~/Library/Developer/Xcode/UserData/Provisioning\ Profiles/*.mobileprovision ~/profile-stash/'
```

### 4.5 First launch, and actually using the keyboard

Installing the app is not the same as having a keyboard. In order:

1. **Settings → General → VPN & Device Management** → trust the developer
   certificate. Nothing launches until you do.
2. **Settings → General → Keyboard → Keyboards → Add New Keyboard** → Aura.
3. **Allow Full Access** on that keyboard. Without it the extension cannot read
   text at all and must — by design and by App Store rule H1 — behave as an
   ordinary good keyboard. If Full Access looks enabled but no signals appear,
   suspect the App Group before suspecting the classifier.
4. A free Apple account expires the profile after **7 days**; a paid account
   lasts a year.

**The App Group is `group.com.jasper.aura`, on both targets.** A mismatch fails
**silently** — the keyboard writes signals nowhere and the host app reads an
empty store, with no error on either side. That is why K4/A6 require a startup
round-trip check. Archived docs mentioning `io.aura.apphost` / `group.io.aura`
are wrong; they came from a template.

---

## 5. What is verified and what is not

Be precise about this in commit messages and PRs — the project has been burned
by plausible-looking unverified Swift before.

| | Status |
|---|---|
| Python classifier, bias audit, privacy guard | verified on Linux, in CI |
| Kotlin `:core` + `:classifier` | verified on Linux (no SDK needed) |
| Swift classifier port | 21 tests pass on Linux; `model_sha256` skipped (no CryptoKit) |
| `Aura.xcodeproj` generation | verified on Linux |
| iOS build + sign + install on a physical iPhone | **verified 2026-08-02** |
| Keyboard extension behaviour on device | not systematically measured — §6 |
| Android `:app` on a device | not verified here |

The standing rule from DEVELOPMENT.md §2 applies: if you did not run it, say so,
and hand off the exact steps.

---

## 6. Measurements that only count on a device

The simulator does not enforce the keyboard extension's ~60–70 MB Jetsam cap, so
simulator memory numbers are worthless — a build that looks fine there gets
killed mid-sentence on a phone, which reads to the user as the keyboard
crashing. Measure on a physical iPhone over a 30-minute typing session, with a
target of **under 50 MB sustained**.

Same rule for thermal, battery, Screen Time (FamilyControls has no simulator
support at all) and the on-device LLM (MLX needs real Metal).

# Generating Aura.xcodeproj without a Mac

`app-host/ios/README.md` §7 says:

> There is no `.xcodeproj` here — one cannot be generated on this machine, and a
> hand-written `project.pbxproj` would be a liability. Create it on a Mac:

The first half of that is now false. `Aura.xcodeproj` is generated on this Linux box, by
XcodeGen, from `app-host/ios/project.yml`. The second half was never tested and is still
good advice — nothing here is hand-written.

**What that does and does not buy.** Combined with `.github/workflows/ios-build.yml`
(adapted from `goal-isle`'s working macOS-runner pipeline), the whole path from source to
TestFlight now exists without owning or renting a Mac. But **no Xcode has ever opened this
project and no `xcodebuild` has ever run against it.** Everything in §6 is unverified.
Read that section before believing anything else in this document.

---

## 1. Can a project file be generated on Linux? Yes, and the tool is officially tested there

A `project.pbxproj` is a plain-text OpenStep property list. Writing one is text
generation, not an Apple-only operation, and the generators that exist to avoid
hand-editing it are themselves ordinary Swift packages.

**XcodeGen supports Linux on purpose.** Its own CI workflow in the `yonaskolb/XcodeGen`
repository has a `run-linux` job — `runs-on: ubuntu-latest`,
`swift test --enable-test-discovery` — alongside its macOS matrix. Nothing in its
dependency graph is Apple-only: PathKit, Yams, JSONUtilities, Spectre, Rainbow,
SwiftCLI, Version, and `tuist/XcodeProj` are all cross-platform Swift. The
`platforms: [.macOS(.v11)]` line in its `Package.swift` is a *minimum macOS version* for
when it is built on macOS; it does not exclude Linux.

So the answer was not "fight a Mac-oriented tool" and not "hand-author the format". It was
"use the tool as intended on a platform it already supports".

### The one real obstacle, and the fix

XcodeGen built here on the first attempt for every Swift target and then failed on Yams'
C target:

```
/…/Yams/Sources/CYaml/include/yaml.h:18:10: fatal error: 'stdlib.h' file not found
   18 | #include <stdlib.h>
      |          ^~~~~~~~~~
```

This is not an XcodeGen problem and not a Linux problem. It is the same missing-C-toolchain
situation `docs/swift-on-linux.md` describes: this box has no system libc headers, and
`scripts/swift_env.sh` compensates by exporting `SDKROOT` to a hand-built sysroot.
swift-driver reads `SDKROOT` when compiling **Swift**, but SwiftPM does not forward it to
clang when compiling **C**. Aura's own `Package.swift` is pure Swift and never hits this,
which is why `swift_env.sh` did not already handle it.

One flag fixes it:

```sh
swift build -c release -Xcc --sysroot="$SDKROOT"
```

```
[24/25] Linking xcodegen
Build complete! (73.84s)
$ .build/release/xcodegen --version
Version: 2.46.0
```

Tuist was never needed. A hand-authored `.pbxproj` emitter was never needed.

---

## 2. Regenerating

```sh
tools/xcodeproj/generate.sh
```

`Aura.xcodeproj` is a **generated artifact**. Never hand-edit it — edit
`app-host/ios/project.yml` and re-run. If you edit it in Xcode's UI (adding a file,
changing a build setting), the next regeneration silently discards your change.

The script finds `xcodegen` on `PATH`, else in `~/.local/xcodegen/bin`, else clones tag
`2.46.0` and builds it with the sysroot flag above (~2 min, once). On macOS,
`brew install xcodegen` first and the script just calls it.

**Adding a `.swift` file needs no spec change** — sources are declared by directory — but
it does need a re-run, because Xcode compiles the file list baked into the project, not
the directory.

### Generation is deterministic

XcodeGen derives object IDs from content, not randomness. Two runs, from two
independently built copies of the binary, produced **byte-identical** `project.pbxproj`
output. That is what makes committing the generated project safe: a regeneration produces
either no diff or a diff that means something.

`Aura.xcodeproj` is committed so a Mac user can double-click it. CI regenerates it anyway,
so a stale committed project can never be what gets built; a divergence surfaces as a
warning in the "Report project drift" step.

### What else the spec generates

| Generated (do not hand-edit) | Hand-authored (referenced only) |
|---|---|
| `Aura.xcodeproj/**` | `app-host/ios/Config/*.entitlements` (all five) |
| `app-host/ios/Config/AuraHost-Info.plist` | `app-host/ios/Config/AuraDeviceActivityMonitor-Info.plist` |
| `app-host/ios/Config/AuraKeyboard-Info.plist` | `app-host/ios/Config/AuraShieldConfiguration-Info.plist` |
| | `app-host/ios/Config/AuraShieldAction-Info.plist` |

The three Screen Time `-Info.plist` files already existed and carry explanatory comments,
so the spec points `INFOPLIST_FILE` at them rather than regenerating them. The host and
keyboard plists did not exist; they are generated from the keys
`app-host/keyboards/ios/README.md` step 6 and `app-host/ios/README.md` §7.4 specify.

---

## 3. Project structure

Eight targets. Bundle IDs are exactly those already fixed in
`pre-flight/01-family-controls-entitlement-request.md` §4 and `AppGroup.swift:19-23` — none
were invented here.

| Target | Type | Bundle ID | Sources |
|---|---|---|---|
| `AuraSignalKit` | framework | `com.jasperdeen.aura.AuraSignalKit` | `Shared/AuraSignalKit/` (3) |
| `AuraSafetyKit` | framework | `com.jasperdeen.aura.AuraSafetyKit` | `Shared/AuraSafetyKit/` (1) |
| `AuraHost` | application | `com.jasperdeen.aura` | `app-host/ios/AuraHost/**` (46) |
| `AuraHostTests` | unit-test bundle | `com.jasperdeen.aura.AuraHostTests` | `app-host/ios/AuraHostTests/` (12) |
| `AuraKeyboard` | app-extension | `com.jasperdeen.aura.keyboard` | `app-host/keyboards/ios/*.swift` (16) + 2 resources |
| `AuraDeviceActivityMonitor` | app-extension | `com.jasperdeen.aura.deviceactivity` | own (1) + 7 shared |
| `AuraShieldConfiguration` | app-extension | `com.jasperdeen.aura.shieldconfig` | own (1) + 7 shared |
| `AuraShieldAction` | app-extension | `com.jasperdeen.aura.shieldaction` | own (1) + 7 shared |

**Coverage: 81 of 81 shipping Swift files.** Of the 100 `.swift` files in the tree, the 19
not in the project are `Package.swift` (a manifest), six privacy-guard lint fixtures under
`scripts/tests/fixtures/`, and the ten keyboard test files, which are Linux-only on
purpose — see §6. Nothing that ships is missing.

`AuraHost` embeds all four extensions into `PlugIns/` and both frameworks into
`Frameworks/`. The extensions link the frameworks without embedding them and reach them
via `@executable_path/../../Frameworks`, which XcodeGen's `app-extension` preset sets.

App Group `group.com.jasper.aura` is carried by the entitlements files, which already
existed and are unchanged. Deployment target iOS 17.0, Swift language mode 5 — both per
`app-host/ios/README.md` §7.5.

One shared scheme, `AuraHost`, with build/test/archive actions.

### Two deviations from `app-host/ios/README.md` §7.2, both deliberate

**1. `AuraSignalKit` and `AuraSafetyKit` are framework targets, not "file membership".**

The README says to add seven shared files to each extension target and let Xcode file
membership do the work. That cannot work as written. 44 files across the tree already say
`import AuraSignalKit` or `import AuraSafetyKit`:

```
$ grep -rn "^import Aura" app-host/ Shared/ | wc -l
44
```

An `import` needs a real module. Making them frameworks also makes the Xcode target graph
match `Package.swift` exactly, instead of being a second, silently divergent description
of the same code.

**2. The README's seven-file list for the Screen Time extensions is wrong.**

It omits `app-host/ios/AuraHost/Core/Shield/LockoutScheduler.swift`.
`AuraDeviceActivityMonitor.swift` calls `LockoutScheduler`, declared at
`Core/Shield/LockoutScheduler.swift:72`. Built from the README's list, that target cannot
compile. It also lists `Shared/AuraSignalKit/Identifiers.swift` as a loose file; that is
now inside the `AuraSignalKit` framework these targets link.

The corrected set (in the `ScreenTimeExtension` template in `project.yml`) is given to all
three extensions rather than tailored per-extension — the sets differ by a file or two, and
one unused struct is cheaper than three lists that drift. It remains closed under its own
dependencies and still excludes the reflection journal: an extension has no business being
able to read the user's written notes.

The README has not been edited — it is outside this work's file boundary. Both points are
filed as issues.

---

## 4. Validation, and exactly what it proves

No macOS here, so `plutil -lint` is unavailable. Python's `plistlib` is no help either: it
reads XML and binary plists, and a `project.pbxproj` is **OpenStep/ASCII**, which
`plistlib` cannot parse at all.

`tools/xcodeproj/validate_pbxproj.py` therefore contains an independent OpenStep parser
(stdlib only) plus structural checks. It shares no code with XcodeGen or XcodeProj, so a
generator bug that emits a well-formed-but-wrong graph still has a chance of being caught.

```
$ python3 tools/xcodeproj/validate_pbxproj.py Aura.xcodeproj
  ok    parses as an OpenStep property list (90401 bytes)
  ok    root keys present (archiveVersion=1, objectVersion=77)
  ok    objects table has 321 entries
  ok    every object has an `isa` (13 distinct types)
  ok    all 321 object references resolve
  ok    rootObject is a PBXProject
  ok    8 targets resolve: AuraDeviceActivityMonitor, AuraHost, AuraHostTests,
        AuraKeyboard, AuraSafetyKit, AuraShieldAction, AuraShieldConfiguration,
        AuraSignalKit
all 7 checks passed
```

A validator that cannot fail proves nothing, so it was tested against four deliberately
corrupted copies of a known-good project. All four were caught, all four exited non-zero:

| Corruption | Caught as |
|---|---|
| one hex digit changed in a `fileRef` | `dangling object reference: 96F65C661EF74FFA0ABD9CA7` |
| last 5 lines truncated | `OpenStep plist parse failed: unterminated dict` |
| an `isa = PBXSourcesBuildPhase;` deleted | `object AC49… has no isa` + `target 'Spike' has a bad build phase` |
| one `;` deleted | `expected ';' at offset 37 (line 4)` |

**The referential-integrity check earned its place immediately.** A first draft of the spec
set `group:` overrides on shared sources. XcodeGen responded by emitting the same file
reference under two parent groups with a from-root `path`. Since `sourceTree = "<group>"`
resolves relative to the enclosing group, one of the two parents yields a *doubled* path:

```
                       enclosing group path
                       ↓                                  ↓ the file's own path
app-host/ios/AuraHost/Core/Bridge/ + app-host/ios/AuraHost/Core/Bridge/AppGroup.swift
```

The project still parsed and still passed every syntactic check. It was found by dumping
per-target file membership and reading it. The spec now sets no `group:` anywhere, and the
tree has zero multi-parent nodes.

**What none of this proves:** that Xcode will open it, that it compiles, or that the build
settings are sane. Build settings can be complete nonsense and still parse.

---

## 5. CI

`.github/workflows/ios-build.yml`, on a GitHub-hosted `macos-26` runner. The signing,
keychain, export and TestFlight-upload structure is adapted from `goal-isle`'s working
workflow; the Flutter-specific parts are replaced with `xcodebuild archive` /
`-exportArchive`.

The build and test steps **need no secrets** and are the real signal: they are the first
thing that will ever compile Aura's UIKit/SwiftUI code. Signing and upload are gated on
signing material being present, and are *skipped* (not passed) when it is not — the same
reasoning as `.github/workflows/swift.yml`'s detect job.

### The difference from `goal-isle` that will bite

`goal-isle` has one bundle ID and one provisioning profile. **Aura has five signed
bundles.** `-exportArchive` with manual signing needs a profile for every one:

| Bundle ID | Needs Family Controls (Distribution)? |
|---|---|
| `com.jasperdeen.aura` | yes |
| `com.jasperdeen.aura.keyboard` | no |
| `com.jasperdeen.aura.deviceactivity` | yes |
| `com.jasperdeen.aura.shieldconfig` | yes |
| `com.jasperdeen.aura.shieldaction` | yes |

Approval is **per App ID** and does not inherit from the container app
(`pre-flight/01-family-controls-entitlement-request.md` §(b)). Four separate requests, with
no published SLA — plan in weeks.

Rather than hardcode five UUIDs that rot the day one is renewed, the workflow reads every
installed profile and builds the bundle-ID→UUID mapping from each profile's own
`Entitlements.application-identifier`. It fails with an explicit list if any of the five is
missing.

### Signing identity: fresh for Aura, not reused from `goal-isle`

`goal-isle` and Aura share an Apple Developer **account** (Team ID, per
`notes/apple-account.md`), but that does not mean they should share a **certificate**. An
Apple Distribution certificate signs everything under a team, so reusing `goal-isle`'s would
work mechanically — and would also mean a completely unrelated app's key material sits in
Aura's CI secrets, and revoking or rotating either project's certificate for a reason that
has nothing to do with the other one breaks both. Aura gets its own.

**Step 1 (done, 2026-07-26) — key pair + CSR generated.** Apple accepts any
standards-compliant PKCS#10 CSR; it does not need to come from Keychain Access:

```sh
openssl genrsa -out aura_distribution.key 2048
openssl req -new -key aura_distribution.key -out aura_distribution.certSigningRequest \
  -subj "/emailAddress=jasperhdeen@gmail.com/CN=Jasper Deen/C=US"
```

Verified well-formed (`openssl req -verify` — self-signature OK). **The private key and CSR
live at `~/.aura-signing/` on this machine — deliberately outside the git repository** (`git
check-ignore` confirms it's not even visible to git from inside `aura/`), because a Claude
Code session's scratchpad does not persist and the repo must never hold this in cleartext.
`aura_distribution.key` is `chmod 600`; back it up somewhere durable (a password manager,
not another git repo) before this machine's `~/.aura-signing/` is the only copy.

**Step 2 (founder) — get it signed.** Apple Developer portal → Certificates, Identities &
Profiles → Certificates → **+** → **Apple Distribution** → upload
`~/.aura-signing/aura_distribution.certSigningRequest` → download the resulting `.cer`.
Takes minutes; not the multi-week Family Controls queue.

**Step 3 (founder) — register the five App IDs**, if not already done, with the entitlements
each needs (`com.jasperdeen.aura` gets Family Controls directly; the three Screen Time
extensions need it requested per `pre-flight/01-family-controls-entitlement-request.md`;
`com.jasperdeen.aura.keyboard` needs none). **Step 4 — create five Distribution provisioning
profiles**, one per bundle ID, each using the certificate from Step 2. **Step 5 — build the
`.p12` and encrypt everything** per the commands below, using `~/.aura-signing/aura_distribution.key`
as `distribution.key`.

### Setup checklist (founder)

Secrets to create:

| Secret | What |
|---|---|
| `CERT_PASSWORD` | passphrase for the encrypted signing material |
| `APPLE_TEAM_ID` | Apple Developer Team ID (kept out of the repo per `notes/apple-account.md`) |
| `APPLE_CERT_NAME` | e.g. `Apple Distribution: NAME (TEAMID)` |
| `APP_STORE_CONNECT_ISSUER_ID` | App Store Connect API key issuer |
| `APP_STORE_CONNECT_KEY_ID` | App Store Connect API key ID |
| `APP_STORE_CONNECT_PRIVATE_KEY` | the `.p8` contents |

Encrypted files to commit (same scheme `goal-isle` uses — AES-256-CBC, decryptable only
with `CERT_PASSWORD`):

```sh
mkdir -p ci/ios
openssl enc -aes-256-cbc -in distribution.key -out ci/ios/key.enc -pass pass:"$PW"
openssl enc -aes-256-cbc -in distribution.cer -out ci/ios/cer.enc -pass pass:"$PW"

# all five profiles in one tarball
tar -cf profiles.tar *.mobileprovision
openssl enc -aes-256-cbc -in profiles.tar -out ci/ios/profiles.tar.enc -pass pass:"$PW"
```

Committing an encrypted private key is a deliberate tradeoff, inherited from `goal-isle`.
It is only as strong as `CERT_PASSWORD` and the repo being private. It has not been
security-reviewed for Aura.

---

## 6. What still absolutely requires a Mac

Nothing below has been verified. This box cannot run `xcodebuild`, cannot open Xcode, and
cannot execute an iOS binary.

**Unknown until the first CI run:**

1. **Whether any of it compiles.** This is the big one. The ~35% of the Swift tree that
   imports UIKit / SwiftUI / FamilyControls / ManagedSettings / DeviceActivity has never
   been seen by a compiler on any machine. Expect real errors on the first run. That is
   the workflow working, not the project being broken.
2. **Whether Xcode opens the project at all.** `objectVersion = 77` is what Xcode 16+
   writes and Xcode 26 reads, but "parses as a plist" is not "Xcode accepts it".
3. **The framework-vs-file-membership split.** A keyboard extension has a hard memory
   budget; two dynamic frameworks should be cheap, but that is reasoning, not a
   measurement.
4. **`AuraHostTests` under Xcode.** It compiles and passes on Linux via SwiftPM for the
   `Core/` subset. In Xcode it is hosted by the full app target, including the SwiftUI
   files, which is a different compilation.
5. **`$(AURA_DEVELOPMENT_TEAM)` resolving.** It is deliberately empty in the committed
   project; CI overrides `DEVELOPMENT_TEAM` on the `xcodebuild` command line.
6. Everything already listed in `app-host/ios/README.md` §9 — device behaviour, Full
   Access, App Group round-trip, Screen Time authorization.

**Known-missing, will fail at a specific point:**

- **No app icon.** There is no `Assets.xcassets` anywhere in the repo. The build will
  succeed with a warning; the App Store Connect *upload* will fail — a 1024pt icon is
  mandatory. `ASSETCATALOG_COMPILER_APPICON_NAME` is already set to `AppIcon`, so adding
  `Assets.xcassets` with an `AppIcon` set is all that is needed.
- **No launch screen storyboard.** `UILaunchScreen: {}` in the generated host plist is the
  modern replacement and is correct for iOS 17+, but has not been seen to render.

**Not wired, deliberately:**

- **`AuraKeyboardTests` and `AuraClassifierTests` are not Xcode targets.** They run on
  Linux under `swift test`. Wiring them into Xcode is genuinely awkward: they say
  `@testable import AuraKeyboard`, and `AuraKeyboard` is an *app-extension* module living
  in a `.appex`, not something a unit-test bundle hosted by the app can import. The
  options are to restructure the keyboard's pure sources into a framework the way
  `app-host/keyboards/ios/README.md` itself suggests, or to leave them Linux-only. Adding
  an unverifiable and probably-broken test target to make the project *look* complete
  would have been worse than leaving it out. Filed as an issue.

---

## 7. Files

| Path | Role |
|---|---|
| `app-host/ios/project.yml` | the spec — single source of truth |
| `tools/xcodeproj/generate.sh` | regeneration + XcodeGen bootstrap |
| `tools/xcodeproj/validate_pbxproj.py` | OpenStep parser + structural checks |
| `Aura.xcodeproj/` | generated; committed for convenience |
| `.github/workflows/ios-build.yml` | macOS-runner build / sign / TestFlight |

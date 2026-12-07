# Getting Xcode 26 / iOS 26 SDK builds without new hardware

*Researched 2026-08-13. Every load-bearing claim tagged [verified] (checked against a
primary source during this research) or [reasoned] (inferred; check before relying on
it). Context: current setup is a macOS 14.8 Sonoma VM (KVM/QEMU on the brother's
x86-64 Debian host, Xcode 16.2), builds driven over ssh with GUI-session codesigning
(`DEVICE-BRINGUP.md` §4.2), installs via pymobiledevice3 from the Linux host. The VM
can't be upgraded in place; paid GitHub runners are out.*

## Why this matters at all

- **Since April 28, 2026, App Store Connect uploads must be built with Xcode 26 or
  later using the iOS 26 SDK** [verified —
  https://developer.apple.com/news/upcoming-requirements/]. Device-only dev builds
  don't care, but any TestFlight/App Store step now does.

## The decisive fact: where Intel support actually ends

This changes the whole calculus, so it goes first.

- **Xcode 26.0 through 26.1.1 shipped as `Universal.xip`** (x86_64 + arm64) and
  require only **macOS Sequoia 15.6+** [verified — Apple download filenames via the
  xcodereleases.com dataset: `Xcode_26_Universal.xip` (Sep 15 2025) …
  `Xcode_26.1.1_Universal.xip` (Nov 11 2025); Apple's Xcode 26 release notes: "Xcode
  26 requires a Mac running macOS Sequoia 15.6 or later"].
- **Every Xcode from 26.2 on is `Apple_silicon.xip` only** [verified — same dataset:
  26.2 (Dec 2025) through 26.6 (Jun 2026) all Apple-silicon-only; the Mac App Store
  listing for Xcode 26.6 says "Requires macOS 26.2 or later and a Mac with Apple M1
  chip or later"].
- So on any x86-64 machine — including a KVM/QEMU macOS VM — **the ceiling is
  forever Xcode 26.1.1 / iOS 26.1 SDK**. That *does* satisfy the April 2026 "Xcode
  26 or later" requirement today [verified — requirement says "Xcode 26 or later"],
  but nothing newer will ever run on x86.
- **macOS 26 Tahoe is the final macOS for Intel Macs** [verified — Apple's WWDC25
  announcement, reflected in Wikipedia/macOS Tahoe and 2026 reporting; only 4 Intel
  models are Tahoe-eligible]. Rosetta 2 is being phased out after macOS 27
  [reasoned — Apple statement widely reported; exact terms not re-verified].
- **Xcode 27 will be Apple-silicon-only** [reasoned, high confidence — 26.2+ already
  is, and GitHub's `xcode-27` preview runner images exist only as arm64
  [verified — actions/runner-images README]].

Consequence: an x86 VM is a *bridge*, not a destination. The durable free path has
to be Apple-silicon CI.

## Path A — GitHub Actions, `macos-26` runner (fastest free path)

**Runner images** [verified — actions/runner-images README + current macos-26 image
manifest]:

- `macos-26` / `macos-latest` (arm64, GA) — **Xcode 26.0.1–26.6 installed, 26.6
  default**, iOS 26.x SDKs/simulators. `macos-26-intel` (x64) also GA.
- `macos-15` (GA) — Xcode 16.x only (policy: one Xcode major per macOS image).
- `xcode-27` preview labels exist, **arm64 only**.
- `macos-14` deprecated (removal through late 2026) [verified — README badge;
  timeline [reasoned]].

**Free-tier math** [verified unless noted — GitHub billing docs, incl. the docs
source markdown]:

- Private repos, Free plan: **2,000 included minutes/month**; resets monthly; over
  quota with no payment method on file = usage blocked, so cost can't run away.
- macOS eats included minutes at roughly **10×** — GitHub's Oct 2025 docs rework
  replaced the explicit "10× multiplier" with per-SKU rates (macOS $0.062/min vs
  Linux $0.006/min ≈ 10.3×) [verified rates; the 10× drain factor on *included*
  minutes is [reasoned] — third-party sources still describe it as 10×].
- Net: **~200 real macOS minutes/month ≈ thirteen 15-minute device builds** on a
  private repo. Enough for the batch-device-test cadence, not for CI-on-every-push.
- **Public repo: standard GitHub-hosted runners are free, no minute cap**
  [verified — "The use of standard GitHub-hosted runners is free: in public
  repositories"]. `macos-26` arm64 is a standard runner. Going public is a founder
  decision (the Team ID is already kept out of git by design; secrets stay in
  Actions secrets either way).

**Cost:** $0 (public) or $0 for ~13 builds/mo (private). **Founder effort:** export
signing material once (§ Signing below), add one workflow file. **Time to first
iOS 26 SDK build:** an afternoon. **Durability:** best of all options — arm64
runners, Xcode 26.6 today, Xcode 27 preview already visible.

**Device-install flow** (replaces the tar-over-ssh copy, keeps the pymobiledevice3
step): build dev-signed `AuraHost.app` on the runner → **tar the .app before
`upload-artifact`** (artifact zips can mangle permission bits — same signature trap
as `scp -r`, see DEVICE-BRINGUP.md §4.4) [reasoned] → download, untar, install with
pymobiledevice3 as today. XcodeGen runs fine on the runner (brew) or keep
generating on Linux [reasoned — project already runs XcodeGen on Linux].

## Path B — Codemagic (best free minutes on real Apple-silicon)

[verified — codemagic.io/pricing + docs.codemagic.io Xcode 26.6 spec page]:

- Free personal plan: **500 Mac mini M2 minutes/month, refilled monthly**, wall-clock
  (no multiplier), 1 concurrency, unlimited apps, single user.
- Build images: **Xcode 26.6 on macOS 26.5.1** available now; fastlane etc.
  preinstalled. Overage $0.095/min (M2) — but the free plan just stops, you opt into
  paying.
- Signing: same .p12 + profile upload as GitHub (Codemagic has a signing-management
  UI), YAML config.

**Cost:** $0 for ~33 fifteen-minute builds/mo — 2.5× GitHub's private allowance,
without going public. **Effort:** similar to Path A, one more vendor account.
**Durability:** good (M-series fleet). Sensible as the private-repo default or as
overflow alongside Path A.

## Path C — New Sequoia/Tahoe VM + Xcode 26.1.1 Universal (keeps the local workflow)

Worth doing *in addition to* CI if the ssh + GUI-codesign + pymobiledevice3 loop and
minute-cap-free iteration matter. Ceiling: **iOS 26.1 SDK, forever** (see decisive
fact). Not a path to Xcode 26.2+ or 27, ever.

**OSX-KVM status** [verified — kholia/OSX-KVM master, commit "Support for macOS
Tahoe" 2026-01-26]:

- `fetch-macOS-v2.py` menu now includes **8. Sequoia (15)** and **9. Tahoe (26)**.
- README: **"A CPU with AVX2 support is required for >= macOS Ventura"** — applies
  to Sequoia and Tahoe.
- `OpenCore-Boot.sh` ships a commented line: `-cpu
  Skylake-Client,-hle,-rtm,kvm=on,vendor=GenuineIntel,+invtsc,vmware-cpuid-freq=on,…`
  marked **"Enable this line for macOS Sequoia and Tahoe"** (default Penryn line is
  for older macOS).
- Tahoe support is new (Jan 2026, derived from LongQT-sea/OpenCore-ISO); zero
  Tahoe-tagged issues in the repo so far [verified — GitHub issue search], which
  cuts both ways: no known blockers, little battle-testing.

**Prerequisite check on the brother's host (do this first):**

```sh
ssh aura-linux 'grep -o -m1 avx2 /proc/cpuinfo && echo OK || echo "NO AVX2 - path C is dead"'
# plus: ~80 GB free disk for a second VM, and RAM for both VMs if run concurrently
```

**Standing up the new VM alongside the old one (not touching it):**

1. `git clone https://github.com/kholia/OSX-KVM.git ~/OSX-KVM-sequoia` (separate dir
   = separate `mac_hdd_ng.img`, `OpenCore.qcow2`, NVRAM).
2. OSX-KVM's fetch-macOS-v2.py → choose **Sequoia (15)**; then
   `dmg2img -i BaseSystem.dmg BaseSystem.img`.
3. `qemu-img create -f qcow2 mac_hdd_ng.img 160G`.
4. Edit `OpenCore-Boot.sh`: enable the **Skylake-Client** `-cpu` line; change the
   ssh hostfwd to a fresh port (e.g. `2224` since the Sonoma VM owns `2223`); give
   the NIC a different MAC.
5. Boot, install macOS from the recovery installer (Disk Utility → erase the QEMU
   disk, install; "let it sit if slow" per README). Update to **15.6+** (Software
   Update) — Xcode 26.1.1's floor [verified].
6. Download **`Xcode_26.1.1_Universal.xip`** from developer.apple.com/download/all
   (Apple ID required; still listed) [verified — xcodereleases links to
   download.developer.apple.com], `xip -x`, first-launch to install platforms.
7. Recreate the signing setup: sign into Xcode with the Apple ID, or import the
   existing dev certificate + key from the old VM (§ Signing export, same .p12).
   Same GUI-session `open ~/build.command` trick applies — the
   `errSecInternalComponent`-over-ssh behavior is a macOS security-session property,
   not a Sonoma quirk [reasoned].

**Sequoia vs Tahoe for the guest:** Sequoia 15.6+ is sufficient for Xcode 26.1.1 and
is the more proven guest; Tahoe buys a longer security-update runway (~2028 for
Intel-eligible Macs [reasoned]) and iOS-26-era UI for chrome-matching eyeballing,
but is the newest, least-tested OSX-KVM target and has known Tahoe-on-hackintosh
rough edges (audio kext removal; WhateverGreen connector issues for GPU passthrough)
[reasoned — Dortania/community reports via research pass]. For a headless-ish build
box: **Sequoia**.

**Performance:** no GPU acceleration without passthrough — Xcode's *IDE* is sluggish,
but this workflow only opens a Terminal window for `xcodebuild`, which is exactly
what the current Sonoma VM already does acceptably [verified by two years of use].

**Cost:** $0. **Effort:** highest (a day+ of VM bring-up on someone else's machine).
**Time to first build:** 1–2 days. **Durability:** poor — iOS 26.1 SDK ceiling,
nothing beyond.

## Path D — Xcode Cloud

[verified — developer.apple.com/xcode-cloud + Apple docs unless noted]:

- **Free tier: 25 compute hours/month** with the (already-held) Developer Program
  membership. Paid: 100 h/$49.99 etc. (One research source claimed 200 h/mo — wrong;
  Apple's page says 25 [verified today].)
- **First workflow must be created from Xcode**: "Use Xcode to initially configure
  your project… After you complete your first build, use either Xcode or App Store
  Connect" [verified — Apple, *Configuring your first Xcode Cloud workflow*]. There
  is no web-only bootstrap. A Path-C VM running Xcode 26.1.1 could perform this
  one-time setup [reasoned — untested whether 26.1.1 is accepted for it].
- Needs an App Store Connect app record + repo grant (GitHub OK).
- Xcode version per workflow is selectable in the environment settings, current
  26.x available [reasoned — workflow reference documents version selection; exact
  list not verified].
- **Artifacts:** builds and artifacts are downloadable from App Store Connect and
  via the API (`ciArtifacts`) [verified endpoint exists]. Whether a
  **development-signed, pymobiledevice3-installable .ipa** can be produced (vs the
  designed TestFlight-internal route, which installs via the TestFlight app and
  needs no beta review) is **unconfirmed — treat as an experiment**, not a plan
  [reasoned].

**Cost:** $0 (25 h ≈ 100 fifteen-minute builds — the biggest free quota). **Effort:**
medium-high (app record, bootstrap-from-Xcode catch, artifact-flow unknowns).
**Durability:** excellent (Apple's own arm64 fleet). Best revisited once *some*
local Xcode 26 exists to bootstrap with.

## Non-options

- **CircleCI**: no macOS on the free plan at all (M4 Pro classes are
  Performance-plan-and-up) [verified — circleci.com/pricing].
- **Bitrise**: free Hobby tier ≈ 300 credits/min-equivalent per month, 1 private
  app [verified tier exists; exact machine specs unverified — pricing page is
  Cloudflare-walled]. Strictly worse than Codemagic here.
- **Upgrading the Sonoma VM in place**: ruled out by constraints; also pointless —
  Sonoma 14.x can't run any Xcode 26 (floor is 15.4/15.6) [verified].

## Signing in CI — what to export from the current VM, once

The GUI-codesign dance exists because ssh sessions can't unlock the login keychain.
CI runners solve this properly: a throwaway keychain is created *inside* the build
session. Official recipe [verified — GitHub docs, "Installing an Apple certificate
on macOS runners…"]:

**On the VM (GUI session, once):**

1. Keychain Access → My Certificates → `Apple Development: <name> (<id>)` → expand,
   select cert **and** private key → Export 2 items → `aura-dev.p12` with a strong
   password. (Or: `security export -k login.keychain -t identities -f pkcs12 -o
   aura-dev.p12` in the GUI session.)
2. Grab the device provisioning profile — either from
   `~/Library/Developer/Xcode/UserData/Provisioning Profiles/` (pick the one whose
   `security cms -D -i <f>` shows the AuraHost app id + the iPhone's UDID) or
   download it from developer.apple.com. It must include every test device's UDID
   [verified — dev-signed installs require it]. The keyboard extension needs its
   profile too if signing manually — one per bundle id [reasoned — standard for
   app-extension apps].
3. Base64 each: `base64 -i aura-dev.p12 | pbcopy` → GitHub secrets
   `BUILD_CERTIFICATE_BASE64`, `P12_PASSWORD`, `BUILD_PROVISION_PROFILE_BASE64`
   (one per profile), `KEYCHAIN_PASSWORD` (any random string).

**In the workflow** (GitHub's documented step, condensed) [verified]:

```sh
CERT=$RUNNER_TEMP/cert.p12; KC=$RUNNER_TEMP/app-signing.keychain-db
echo -n "$BUILD_CERTIFICATE_BASE64" | base64 --decode -o "$CERT"
security create-keychain -p "$KEYCHAIN_PASSWORD" "$KC"
security set-keychain-settings -lut 21600 "$KC"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KC"
security import "$CERT" -P "$P12_PASSWORD" -A -t cert -f pkcs12 -k "$KC"
security set-key-partition-list -S apple-tool:,apple: -k "$KEYCHAIN_PASSWORD" "$KC"
security list-keychain -d user -s "$KC"
mkdir -p ~/Library/MobileDevice/Provisioning\ Profiles
echo -n "$BUILD_PROVISION_PROFILE_BASE64" | base64 --decode \
  -o ~/Library/MobileDevice/Provisioning\ Profiles/aura.mobileprovision
```

then the usual `xcodebuild … -destination "generic/platform=iOS"
AURA_DEVELOPMENT_TEAM=$TEAM_ID build` — with manual signing
(`CODE_SIGN_STYLE=Manual`, `PROVISIONING_PROFILE_SPECIFIER`) or keep automatic
signing by adding an **App Store Connect API key** and `-allowProvisioningUpdates
-authenticationKeyPath/-authenticationKeyID/-authenticationKeyIssuerID`
[verified — xcodebuild supports ASC-key auth; this also auto-registers profiles as
the current VM flow does]. **fastlane match** (cert storage in an encrypted repo) is
the team-scale version of the same thing — overkill for one developer with one
cert; manual secrets are the right size here [reasoned].

Note `AURA_DEVELOPMENT_TEAM` stays out of git per project policy — it becomes a CI
secret/variable, same discipline.

## Ranking

| Path | $ | Founder effort | Time to first 26-SDK build | Durability (Xcode 27 era) |
|---|---|---|---|---|
| **A. GitHub Actions `macos-26`** | 0 (public: uncapped; private: ~13 builds/mo) | Low (cert export + 1 workflow) | **Hours** | **Best** — arm64, Xcode 27 preview already up |
| **B. Codemagic free** | 0 (~33 builds/mo, private OK) | Low-med | ~1 day | Good — M-series fleet |
| **D. Xcode Cloud** | 0 (25 h/mo ≈ 100 builds) | Med-high (Xcode-bootstrap catch, artifact unknowns) | Days (needs a local Xcode 26 first) | Excellent |
| **C. New Sequoia VM + Xcode 26.1.1** | 0 | High (VM bring-up) | 1–2 days | **Dead end** — iOS 26.1 SDK ceiling, no Xcode 27 ever |
| Bitrise / CircleCI | 0 / n.a. | — | — | Not competitive / no free macOS |

## Recommended plan

1. **Now (fastest free):** Path A. Export the .p12 + profile from the Sonoma VM
   (one GUI session), add the workflow, build `AuraHost.app` with Xcode 26.6 on
   `macos-26`, tar-artifact it, install via pymobiledevice3 exactly as today. If
   the repo stays private, ~13 builds/month is enough for batched device passes;
   add **Path B (Codemagic, 500 min/mo)** as free overflow, or make the repo
   public for uncapped minutes — founder's call.
2. **Durable second (this quarter):** stand up **Xcode Cloud** (Path D) once any
   Xcode 26 is locally available to bootstrap the first workflow — 25 h/month is
   the largest free quota and it's immune to the Apple-silicon transition. Verify
   the dev-signed-artifact question by experiment; TestFlight-internal is the
   fallback install path.
3. **Optional bridge:** Path C (Sequoia VM + Xcode 26.1.1 Universal) *only if* the
   local no-minute-cap loop or Xcode-Cloud bootstrapping justifies a day of VM
   work — check AVX2 on the brother's host first. Know it's frozen at iOS 26.1.
4. **Next year:** Xcode 27 will not run on any x86 machine [reasoned, high
   confidence]. Paths A/B/D carry over unchanged; that's the reason they rank
   above C despite C matching the current workflow best.

## Sources

- Apple, Upcoming requirements — https://developer.apple.com/news/upcoming-requirements/
- Apple, Xcode 26 release notes — https://developer.apple.com/documentation/xcode-release-notes/xcode-26-release-notes
- Mac App Store, Xcode listing (26.6 requirements) — https://apps.apple.com/us/app/xcode/id497799835
- xcodereleases.com dataset (versions, min-macOS, Universal vs Apple-silicon XIPs) — https://xcodereleases.com/data.json
- kholia/OSX-KVM (README, `fetch-macOS-v2.py`, `OpenCore-Boot.sh`, Jan 2026 Tahoe commit) — https://github.com/kholia/OSX-KVM
- actions/runner-images (image matrix; macos-26 manifest; xcode-27 preview) — https://github.com/actions/runner-images
- GitHub billing docs + docs source (included minutes, SKU rates, public-repo free) — https://docs.github.com/en/billing/concepts/product-billing/github-actions
- GitHub docs, Installing an Apple certificate on macOS runners — https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications
- Apple, Xcode Cloud (pricing/tiers) — https://developer.apple.com/xcode-cloud/
- Apple, Configuring your first Xcode Cloud workflow — https://developer.apple.com/documentation/xcode/configuring-your-first-xcode-cloud-workflow
- Apple, App Store Connect API `ciArtifacts` — https://developer.apple.com/documentation/appstoreconnectapi
- Codemagic pricing + Xcode 26.6 machine spec — https://codemagic.io/pricing/ , https://docs.codemagic.io/specs-macos/xcode-26-6/
- CircleCI pricing — https://circleci.com/pricing/ ; Bitrise — https://bitrise.io/pricing
- Wikipedia, macOS Tahoe (final Intel release; supported Intel models) — https://en.wikipedia.org/wiki/MacOS_Tahoe
- pi-research synthesis pass (secondary corroboration; two of its claims — "200 free
  Xcode Cloud hours", "web-only Xcode Cloud setup" — were checked against Apple's
  pages and corrected above)

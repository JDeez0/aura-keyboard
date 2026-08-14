#!/usr/bin/env python3
"""App Store Connect signing, driven entirely from Linux.

Aura's signing private key lives in a Mac VM keychain we cannot export from
(`security export` needs a GUI click nobody is sitting in front of). This
script sidesteps that: we generate the keypair ourselves with openssl and ask
Apple to certify it over REST, so the private key is ours by construction and
no Mac is ever involved.

    check   read-only: prove the API key works, print certs/devices/bundle IDs
    mint    create a DEVELOPMENT certificate + IOS_APP_DEVELOPMENT profiles

Credentials come from the environment, never from this file:

    ASC_KEY_ID      10-char key ID (also the AuthKey_<ID>.p8 filename)
    ASC_ISSUER_ID   issuer UUID, shown above the key list in App Store Connect
    ASC_KEY_PATH    path to the .p8   (default ~/.aura-signing/AuthKey_$ID.p8)

Apple caps token lifetime at 20 minutes, and Team keys (not Individual keys)
are the only kind allowed to touch the provisioning endpoints.
"""

from __future__ import annotations

import base64
import json
import os
import subprocess
import sys
import time
from pathlib import Path

import jwt
import requests

API = "https://api.appstoreconnect.apple.com"
SIGNING_DIR = Path.home() / ".aura-signing"

# The host app plus its four extensions. Every one needs its own profile:
# -exportArchive signs each embedded bundle separately and fails on the first
# one it cannot match.
BUNDLE_IDS = os.environ.get("AURA_BUNDLE_IDS", ",".join([
    "com.jasperdeen.aura",
    "com.jasperdeen.aura.keyboard",
    "com.jasperdeen.aura.deviceactivity",
    "com.jasperdeen.aura.shieldconfig",
    "com.jasperdeen.aura.shieldaction",
])).split(",")

# Profile names are namespaced so `mint` only ever deletes and recreates its own,
# and so the minimal-kbd control experiment cannot clobber Aura's five.
PROFILE_PREFIX = os.environ.get("AURA_PROFILE_PREFIX", "Aura Dev ")

# Registering a bundle ID is only wanted deliberately (the control experiment
# needs two new ones); minting for Aura should never invent identifiers.
CREATE_MISSING_BUNDLE_IDS = os.environ.get("AURA_CREATE_BUNDLE_IDS") == "1"

# Device UDIDs are deliberately NOT hardcoded here — this repo keeps Apple account
# identifiers out of version control (see app-host/ios/project.yml on DEVELOPMENT_TEAM).
# Every enabled iOS device already registered on the account goes into the profiles,
# which is what Xcode's own automatic signing does. Register a new device once in the
# portal (or with `AURA_EXTRA_UDIDS=udid1,udid2`) and re-run `mint`.
EXTRA_UDIDS = [u for u in os.environ.get("AURA_EXTRA_UDIDS", "").split(",") if u]


def token() -> str:
    key_id = os.environ["ASC_KEY_ID"]
    issuer = os.environ["ASC_ISSUER_ID"]
    path = Path(os.environ.get("ASC_KEY_PATH", SIGNING_DIR / f"AuthKey_{key_id}.p8"))
    now = int(time.time())
    return jwt.encode(
        {"iss": issuer, "iat": now, "exp": now + 19 * 60, "aud": "appstoreconnect-v1"},
        path.read_text(),
        algorithm="ES256",
        headers={"kid": key_id, "typ": "JWT"},
    )


class ASC:
    def __init__(self) -> None:
        self.s = requests.Session()
        self.s.headers["Authorization"] = f"Bearer {token()}"

    def _call(self, method: str, path: str, **kw):
        r = self.s.request(method, f"{API}{path}", timeout=60, **kw)
        if r.status_code >= 400:
            # Apple's errors are genuinely informative; surface them verbatim
            # rather than a bare status code.
            try:
                for e in r.json().get("errors", []):
                    print(f"  API {r.status_code}: {e.get('title')} — {e.get('detail')}",
                          file=sys.stderr)
            except ValueError:
                print(f"  API {r.status_code}: {r.text[:400]}", file=sys.stderr)
            r.raise_for_status()
        return r.json() if r.content else {}

    def get_all(self, path: str) -> list:
        """Follow Apple's cursor pagination to the end."""
        out, url = [], f"{path}{'&' if '?' in path else '?'}limit=200"
        while url:
            page = self._call("GET", url)
            out += page.get("data", [])
            nxt = page.get("links", {}).get("next")
            url = nxt[len(API):] if nxt else None
        return out

    def post(self, path: str, payload: dict) -> dict:
        return self._call("POST", path, json=payload,
                          headers={"Content-Type": "application/json"})


def cmd_check(asc: ASC) -> int:
    """Read-only. Proves the key authenticates before anything is created."""
    certs = asc.get_all("/v1/certificates")
    print(f"certificates ({len(certs)}):")
    for c in certs:
        a = c["attributes"]
        print(f"  {a['certificateType']:<14} {a.get('displayName','?'):<44} "
              f"expires {a.get('expirationDate','?')[:10]}  id={c['id']}")

    devices = asc.get_all("/v1/devices")
    print(f"\ndevices ({len(devices)}):")
    for d in devices:
        a = d["attributes"]
        print(f"  {a.get('udid','?')}  {a.get('status','?'):<8} {a.get('name','?')}")

    bundles = asc.get_all("/v1/bundleIds")
    known = {b["attributes"]["identifier"]: b["id"] for b in bundles}
    print(f"\nbundle IDs ({len(bundles)}) — needed ones marked:")
    for b in bundles:
        ident = b["attributes"]["identifier"]
        print(f"  {'*' if ident in BUNDLE_IDS else ' '} {ident}")
    missing = [b for b in BUNDLE_IDS if b not in known]
    if missing:
        print("\nMISSING bundle IDs (must exist before profiles can be made):")
        for m in missing:
            print(f"  - {m}")

    profiles = asc.get_all("/v1/profiles")
    print(f"\nprofiles ({len(profiles)}):")
    for p in profiles:
        a = p["attributes"]
        print(f"  {a['profileType']:<22} {a['profileState']:<8} {a['name']}")
    return 0


def cmd_mint(asc: ASC) -> int:
    csr = (SIGNING_DIR / "aura_development.certSigningRequest").read_text()

    # 1. Certificate. Apple caps how many Apple Development certs a team may
    #    hold; the cap is real but undocumented, so reuse before creating.
    existing = [c for c in asc.get_all("/v1/certificates")
                if c["attributes"]["certificateType"] == "DEVELOPMENT"]
    print(f"existing DEVELOPMENT certificates: {len(existing)}")

    # Reuse before creating. Apple caps development certificates at a small,
    # undocumented number and hard-fails once it is reached, so minting a second
    # time (for the control-experiment bundle IDs, say) must not burn a slot.
    # A certificate is "ours" iff it certifies the public half of our key.
    def modulus_of(pem_or_der: bytes, form: str) -> str:
        r = subprocess.run(["openssl", "x509", "-inform", form, "-noout", "-modulus"],
                           input=pem_or_der, stdout=subprocess.PIPE)
        return r.stdout.decode().strip()

    key_mod = subprocess.run(
        ["openssl", "rsa", "-in", str(SIGNING_DIR / "aura_development.key"),
         "-noout", "-modulus"],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL).stdout.decode().strip()

    cert = None
    for c in existing:
        der = base64.b64decode(c["attributes"]["certificateContent"])
        if modulus_of(der, "DER") == key_mod:
            cert = c
            print(f"reusing existing certificate {c['attributes'].get('displayName')}")
            break

    if cert is None:
        print("creating DEVELOPMENT certificate from our own CSR...")
        cert = asc.post("/v1/certificates", {
            "data": {"type": "certificates",
                     "attributes": {"certificateType": "DEVELOPMENT", "csrContent": csr}}
        })["data"]

    cert_id = cert["id"]
    der = base64.b64decode(cert["attributes"]["certificateContent"])
    (SIGNING_DIR / "aura_development.cer").write_bytes(der)
    print(f"  -> {cert['attributes'].get('displayName')}  id={cert_id}")
    print(f"  -> saved {SIGNING_DIR / 'aura_development.cer'}")

    # 2. Devices. Registering an already-known UDID is an error, not a no-op, so add
    #    only what is genuinely new and then use every enabled device.
    devices = asc.get_all("/v1/devices")
    have = {d["attributes"].get("udid", "").upper(): d["id"] for d in devices}
    for udid in EXTRA_UDIDS:
        if udid.upper() in have:
            continue
        d = asc.post("/v1/devices", {
            "data": {"type": "devices",
                     "attributes": {"name": f"device-{udid[-6:]}",
                                    "platform": "IOS", "udid": udid}}
        })["data"]
        devices.append(d)
        print(f"registered device: ...{udid[-6:]}")

    device_ids = [d["id"] for d in devices
                  if d["attributes"].get("status") == "ENABLED"]
    print(f"devices going into the profiles: {len(device_ids)}")
    if not device_ids:
        print("no enabled devices — profiles would install nowhere", file=sys.stderr)
        return 1

    # 3. Profiles, one per bundle ID.
    bundles = {b["attributes"]["identifier"]: b["id"]
               for b in asc.get_all("/v1/bundleIds")}
    if CREATE_MISSING_BUNDLE_IDS:
        for bid in BUNDLE_IDS:
            if bid in bundles:
                continue
            b = asc.post("/v1/bundleIds", {
                "data": {"type": "bundleIds",
                         "attributes": {"identifier": bid, "name": bid.replace(".", " "),
                                        "platform": "IOS"}}
            })["data"]
            bundles[bid] = b["id"]
            print(f"registered bundle ID: {bid}")

    out_dir = SIGNING_DIR / ("profiles" if PROFILE_PREFIX == "Aura Dev "
                             else PROFILE_PREFIX.strip().lower().replace(" ", "-"))
    out_dir.mkdir(exist_ok=True)

    # A profile name is not a key, so stale same-named profiles accumulate and
    # -exportArchive may pick the wrong one. Delete ours before recreating.
    for p in asc.get_all("/v1/profiles"):
        if p["attributes"]["name"].startswith(PROFILE_PREFIX):
            asc._call("DELETE", f"/v1/profiles/{p['id']}")
            print(f"removed stale profile: {p['attributes']['name']}")

    made = 0
    for bid in BUNDLE_IDS:
        if bid not in bundles:
            print(f"SKIP {bid}: no such bundle ID registered", file=sys.stderr)
            continue
        prof = asc.post("/v1/profiles", {
            "data": {
                "type": "profiles",
                "attributes": {"name": f"{PROFILE_PREFIX}{bid}",
                               "profileType": "IOS_APP_DEVELOPMENT"},
                "relationships": {
                    "bundleId": {"data": {"type": "bundleIds", "id": bundles[bid]}},
                    "certificates": {"data": [{"type": "certificates", "id": cert_id}]},
                    "devices": {"data": [{"type": "devices", "id": i}
                                         for i in device_ids]},
                },
            }
        })["data"]
        content = base64.b64decode(prof["attributes"]["profileContent"])
        dest = out_dir / f"{bid}.mobileprovision"
        dest.write_bytes(content)
        made += 1
        print(f"  profile {bid} -> {dest.name} "
              f"(expires {prof['attributes']['expirationDate'][:10]})")

    print(f"\n{made}/{len(BUNDLE_IDS)} profiles written to {out_dir}")
    if made != len(BUNDLE_IDS):
        print("Not every bundle needs its own profile? It does — export will fail.",
              file=sys.stderr)
        return 1
    return 0


def main() -> int:
    cmd = sys.argv[1] if len(sys.argv) > 1 else "check"
    for var in ("ASC_KEY_ID", "ASC_ISSUER_ID"):
        if not os.environ.get(var):
            print(f"missing {var}", file=sys.stderr)
            return 2
    if cmd not in ("check", "mint"):
        print(f"unknown command {cmd!r}; use check or mint", file=sys.stderr)
        return 2
    try:
        asc = ASC()
        return cmd_check(asc) if cmd == "check" else cmd_mint(asc)
    except requests.HTTPError as exc:
        # The per-error detail is already on stderr; a traceback adds nothing.
        code = exc.response.status_code if exc.response is not None else "?"
        if code == 401:
            print("\n401 — check ASC_ISSUER_ID, and that this is a Team key, "
                  "not an Individual key.", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())

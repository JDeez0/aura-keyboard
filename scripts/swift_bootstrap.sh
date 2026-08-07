#!/usr/bin/env bash
#
# swift_bootstrap.sh — install a working Swift toolchain on a Linux box with no root.
#
# This box (Debian 13 trixie) has NO C toolchain: no gcc, no clang, no ld, no libc
# headers. The swift.org tarball alone is not enough — swiftc compiles but cannot link.
# This script fixes that by assembling a userspace sysroot out of Debian .deb files,
# which dpkg-deb can unpack without root.
#
# Idempotent. Safe to re-run. Everything lands under ~/.local/swift.
#
# Usage: scripts/swift_bootstrap.sh

set -euo pipefail

SWIFT_VERSION="${SWIFT_VERSION:-6.2}"
UBUNTU="${UBUNTU:-ubuntu24.04}"
UBUNTU_PATH="${UBUNTU_PATH:-ubuntu2404}"

ROOT="${AURA_SWIFT_ROOT:-$HOME/.local/swift}"
TOOLCHAIN="$ROOT/swift-${SWIFT_VERSION}-RELEASE-${UBUNTU}"
SYSROOT="$ROOT/sysroot"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$ROOT"

# ---------------------------------------------------------------------------
# 1. The toolchain
# ---------------------------------------------------------------------------
if [ -x "$TOOLCHAIN/usr/bin/swiftc" ]; then
    echo "==> toolchain already present: $TOOLCHAIN"
else
    URL="https://download.swift.org/swift-${SWIFT_VERSION}-release/${UBUNTU_PATH}/swift-${SWIFT_VERSION}-RELEASE/swift-${SWIFT_VERSION}-RELEASE-${UBUNTU}.tar.gz"
    echo "==> downloading $URL"
    curl -fL --retry 3 -o "$WORK/swift.tar.gz" "$URL"
    echo "==> unpacking into $ROOT"
    tar xzf "$WORK/swift.tar.gz" -C "$ROOT"
fi

# ---------------------------------------------------------------------------
# 2. The sysroot — libc headers, crt*.o, libgcc, binutils
# ---------------------------------------------------------------------------
# Without these, swiftc reports:
#   warning: libc not found for 'x86_64-unknown-linux-gnu'; C stdlib may be unavailable
#   error: 'sys/param.h' file not found
#   clang: error: unable to execute command: Executable "ld" doesn't exist!
if [ -e "$SYSROOT/usr/include/stdio.h" ] && [ -e "$SYSROOT/usr/lib/x86_64-linux-gnu/crt1.o" ]; then
    echo "==> sysroot already present: $SYSROOT"
else
    echo "==> downloading Debian dev packages"
    mkdir -p "$WORK/debs" "$SYSROOT"
    ( cd "$WORK/debs" && apt-get download \
        libc6-dev linux-libc-dev libgcc-14-dev \
        binutils-x86-64-linux-gnu libbinutils )
    echo "==> unpacking into $SYSROOT (no root needed)"
    for d in "$WORK"/debs/*.deb; do dpkg-deb -x "$d" "$SYSROOT"; done
fi

# ---------------------------------------------------------------------------
# 3. Stitch the sysroot together
# ---------------------------------------------------------------------------
# The .debs supply only the *development* half of libc. The runtime .so files live in
# the real /usr/lib/x86_64-linux-gnu, so symlink anything the sysroot is missing.
echo "==> linking runtime libraries into the sysroot"
mkdir -p "$SYSROOT/usr/lib/x86_64-linux-gnu" "$SYSROOT/bin"
linked=0
for f in /usr/lib/x86_64-linux-gnu/*; do
    b="$(basename "$f")"
    # `-e` follows symlinks and is FALSE for a dangling one — and libc6-dev's own
    # extracted symlinks (e.g. `libanl.so -> libanl.so.1`) are exactly that until this
    # loop supplies the runtime target, so `-e` alone re-attempts `ln -s` on a path that
    # already exists and fails with "File exists". `-L` catches the symlink itself.
    if [ ! -e "$SYSROOT/usr/lib/x86_64-linux-gnu/$b" ] && [ ! -L "$SYSROOT/usr/lib/x86_64-linux-gnu/$b" ]; then
        ln -s "$f" "$SYSROOT/usr/lib/x86_64-linux-gnu/$b"
        linked=$((linked + 1))
    fi
done
echo "    linked $linked libraries"

ln -sfn /usr/lib64 "$SYSROOT/lib64" 2>/dev/null || true
[ -e "$SYSROOT/lib" ] || ln -sfn usr/lib "$SYSROOT/lib"

# Swift's own runtime has to be findable *inside* the sysroot, because -sdk makes the
# driver resolve swiftrt.o relative to it.
ln -sfn "$TOOLCHAIN/usr/lib/swift" "$SYSROOT/usr/lib/swift"
[ -d "$TOOLCHAIN/usr/lib/swift_static" ] && ln -sfn "$TOOLCHAIN/usr/lib/swift_static" "$SYSROOT/usr/lib/swift_static"

# The linker. ld.lld ships inside the toolchain and, unlike GNU ld from binutils, needs
# no LD_LIBRARY_PATH for libbfd.
ln -sf "$TOOLCHAIN/usr/bin/ld.lld" "$SYSROOT/bin/ld"
for t in ar ranlib as; do
    [ -e "$SYSROOT/usr/bin/x86_64-linux-gnu-$t" ] && ln -sf "$SYSROOT/usr/bin/x86_64-linux-gnu-$t" "$SYSROOT/bin/$t"
done

# ---------------------------------------------------------------------------
# 4. Verify
# ---------------------------------------------------------------------------
echo "==> verifying"
# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/swift_env.sh"

swift --version

probe="$WORK/probe.swift"
printf 'import Foundation\nprint("swift-linux-ok", Date().timeIntervalSince1970 > 0)\n' > "$probe"
swiftc "$probe" -o "$WORK/probe"
"$WORK/probe"

echo
echo "Swift is installed and can compile, link and RUN."
echo "  toolchain: $TOOLCHAIN"
echo "  sysroot:   $SYSROOT"
echo
echo "Use it with:  . scripts/swift_env.sh"
echo "Then:         scripts/swift_build.sh  /  scripts/swift_test.sh"

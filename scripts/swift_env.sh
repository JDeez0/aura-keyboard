#!/usr/bin/env bash
#
# swift_env.sh — put a working Swift compiler on PATH on this Linux box.
#
# Source this, don't execute it:  . scripts/swift_env.sh
#
# Why this file exists: the dev box (Debian 13) has the Swift toolchain unpacked under
# ~/.local/swift but NO system C toolchain — no gcc, no clang, no ld, no libc headers,
# and no root to install them. Swift cannot link without those. The fix is a userspace
# sysroot assembled from Debian .deb files with dpkg-deb -x (no root required) plus the
# toolchain's own ld.lld as the linker.
#
# See docs/swift-on-linux.md for how the sysroot was built and how to rebuild it.

AURA_SWIFT_ROOT="${AURA_SWIFT_ROOT:-$HOME/.local/swift}"
AURA_SWIFT_TOOLCHAIN="${AURA_SWIFT_TOOLCHAIN:-$AURA_SWIFT_ROOT/swift-6.2-RELEASE-ubuntu24.04}"
AURA_SWIFT_SYSROOT="${AURA_SWIFT_SYSROOT:-$AURA_SWIFT_ROOT/sysroot}"

# CI case: an official swift container (or any box with a normal C toolchain) already has
# swift and libc headers on the system. Use them as-is and set nothing.
if command -v swiftc >/dev/null 2>&1 && [ -e /usr/include/stdio.h ]; then
    :
elif [ -x "$AURA_SWIFT_TOOLCHAIN/usr/bin/swiftc" ] && [ -e "$AURA_SWIFT_SYSROOT/usr/include/stdio.h" ]; then
    # This dev box: private toolchain + hand-built sysroot, no root, no system C toolchain.
    #
    # The sysroot's bin/ holds `ld` -> the toolchain's ld.lld. GNU ld from binutils also
    # works but needs LD_LIBRARY_PATH for libbfd; lld has no such dependency.
    export PATH="$AURA_SWIFT_SYSROOT/bin:$AURA_SWIFT_TOOLCHAIN/usr/bin:$PATH"

    # swift-driver and clang both read SDKROOT as the sysroot on Linux. Without it the
    # compiler reports: warning: libc not found for 'x86_64-unknown-linux-gnu'
    export SDKROOT="$AURA_SWIFT_SYSROOT"
else
    echo "swift_env.sh: no usable Swift toolchain." >&2
    echo "  Looked for a system swiftc + /usr/include/stdio.h, then for" >&2
    echo "    toolchain: $AURA_SWIFT_TOOLCHAIN" >&2
    echo "    sysroot:   $AURA_SWIFT_SYSROOT" >&2
    echo "  Install both with: scripts/swift_bootstrap.sh" >&2
    return 1 2>/dev/null || exit 1
fi

#!/usr/bin/env bash
#
# generate.sh — regenerate Aura.xcodeproj from app-host/ios/project.yml.
#
# Run from anywhere:   tools/xcodeproj/generate.sh
#
# `Aura.xcodeproj` is a GENERATED artifact. Never hand-edit it — edit
# `app-host/ios/project.yml` and re-run this. Adding a .swift file to the tree needs no
# spec change at all (sources are declared by directory), but it DOES need a re-run,
# because Xcode compiles the file list baked into the project, not the directory.
#
# Full rationale: docs/ios-xcodeproj-generation.md
#
# Works on Linux and on macOS:
#   macOS  — `brew install xcodegen` (or mint); this script just calls it.
#   Linux  — XcodeGen is pure Swift and builds here. If no `xcodegen` is on PATH this
#            script builds it from source into ~/.local/xcodegen, using the toolchain
#            from scripts/swift_env.sh. That takes ~2 min once, then it is cached.
#
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT"

SPEC="app-host/ios/project.yml"

# Pinned so that a `brew upgrade` cannot silently change the generated project. Bump
# deliberately, regenerate, and review the diff.
XCODEGEN_VERSION="2.46.0"
XCODEGEN_PREFIX="${XCODEGEN_PREFIX:-$HOME/.local/xcodegen}"

find_xcodegen() {
    if command -v xcodegen >/dev/null 2>&1; then
        echo "xcodegen"
    elif [ -x "$XCODEGEN_PREFIX/bin/xcodegen" ]; then
        echo "$XCODEGEN_PREFIX/bin/xcodegen"
    fi
}

build_xcodegen_from_source() {
    echo "==> no xcodegen found; building $XCODEGEN_VERSION from source" >&2

    if [ "$(uname -s)" = "Darwin" ]; then
        echo "    on macOS, prefer: brew install xcodegen" >&2
    fi

    # shellcheck source=/dev/null
    . "$REPO_ROOT/scripts/swift_env.sh"

    local src="$XCODEGEN_PREFIX/src"
    rm -rf "$src"
    mkdir -p "$src"
    git clone --depth 1 --branch "$XCODEGEN_VERSION" \
        https://github.com/yonaskolb/XcodeGen.git "$src"

    # -Xcc --sysroot is required on this box and ONLY for XcodeGen, not for Aura's own
    # Package.swift. XcodeGen depends on Yams, which has a C target (CYaml). swift-driver
    # reads SDKROOT for Swift compilation, but SwiftPM does not forward it to clang when
    # compiling C sources, so CYaml fails with:
    #     yaml.h:18:10: fatal error: 'stdlib.h' file not found
    # Passing the sysroot to clang explicitly fixes it. Aura's package is pure Swift and
    # never hits this path, which is why scripts/swift_env.sh does not already handle it.
    local extra=()
    if [ -n "${SDKROOT:-}" ]; then
        extra=(-Xcc --sysroot="$SDKROOT")
    fi

    ( cd "$src" && swift build -c release "${extra[@]}" )

    mkdir -p "$XCODEGEN_PREFIX/bin"
    cp "$src/.build/release/xcodegen" "$XCODEGEN_PREFIX/bin/xcodegen"

    # XcodeGen loads its build-setting presets (SettingPresets/) from a resource bundle
    # that must sit next to the binary. SwiftPM names it `.resources` on Linux and
    # `.bundle` on macOS; copy whichever exists.
    local copied=0
    for b in "$src"/.build/release/XcodeGen_XcodeGenKit.resources \
             "$src"/.build/release/XcodeGen_XcodeGenKit.bundle; do
        if [ -e "$b" ]; then
            rm -rf "$XCODEGEN_PREFIX/bin/$(basename "$b")"
            cp -R "$b" "$XCODEGEN_PREFIX/bin/"
            copied=1
        fi
    done
    if [ "$copied" -eq 0 ]; then
        echo "    WARNING: no XcodeGen_XcodeGenKit resource bundle found next to the" >&2
        echo "    binary. Generation will fail to find its build-setting presets." >&2
    fi

    echo "    installed -> $XCODEGEN_PREFIX/bin/xcodegen" >&2
}

XCODEGEN="$(find_xcodegen)"
if [ -z "$XCODEGEN" ]; then
    build_xcodegen_from_source
    XCODEGEN="$XCODEGEN_PREFIX/bin/xcodegen"
fi

echo "==> $("$XCODEGEN" --version | tr -d '\n')"
echo "==> spec: $SPEC"

# --project-root . makes every path in the spec relative to the repository root rather
# than to the spec's own directory, so the spec reads the same way the repo does.
"$XCODEGEN" generate --spec "$SPEC" --project . --project-root .

echo "==> validating"
python3 tools/xcodeproj/validate_pbxproj.py Aura.xcodeproj

cat <<'EOF'

Generated Aura.xcodeproj and, from the same spec:
    app-host/ios/Config/AuraHost-Info.plist
    app-host/ios/Config/AuraKeyboard-Info.plist
(The other Config/*.plist and all *.entitlements are hand-authored and only referenced.)

This machine cannot open Xcode. "Valid" above means the project file parses and is
internally consistent — NOT that it compiles. See docs/ios-xcodeproj-generation.md.
EOF

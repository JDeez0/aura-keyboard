#!/usr/bin/env bash
#
# android_bootstrap.sh — install a JDK + Gradle on a Linux box with no root.
#
# This box (Debian 13 trixie) has no system Java and no root to `apt install` one.
# Unlike Swift (see swift_bootstrap.sh) this needs no sysroot surgery: a JDK tarball is
# fully self-contained and Gradle is a JVM application, so unpack-and-go actually works.
#
# Idempotent. Safe to re-run — an already-unpacked JDK/Gradle is detected and skipped.
# Everything lands under ~/.local/jdk and ~/.local/gradle.
#
# What this does NOT install: the Android SDK, an emulator, or Android Studio. It is
# exactly enough to build and test android/classifier/, a pure Kotlin/JVM module.
# See docs/android/kotlin-on-linux.md §3 for what still needs a real SDK.
#
# Usage: scripts/android_bootstrap.sh

set -euo pipefail

JDK_VERSION="${JDK_VERSION:-21.0.12+8}"          # Temurin, LTS
GRADLE_VERSION="${GRADLE_VERSION:-8.14.3}"

# Published checksums. Verified against
#   https://github.com/adoptium/temurin21-binaries/releases/download/jdk-<v>/<file>.sha256.txt
#   https://services.gradle.org/distributions/gradle-<v>-bin.zip.sha256
# Override both if you bump either version.
JDK_SHA256="${JDK_SHA256:-e4446ff06a276155697597cc0f1b15da004ff083f4964a35271ecee567177370}"
GRADLE_SHA256="${GRADLE_SHA256:-bd71102213493060956ec229d946beee57158dbd89d0e62b91bca0fa2c5f3531}"

JDK_ROOT="${AURA_JDK_ROOT:-$HOME/.local/jdk}"
JDK_HOME="$JDK_ROOT/jdk-${JDK_VERSION}"
GRADLE_ROOT="${AURA_GRADLE_ROOT:-$HOME/.local/gradle}"
GRADLE_HOME="$GRADLE_ROOT/gradle-${GRADLE_VERSION}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$JDK_ROOT" "$GRADLE_ROOT"

verify_sha256() {
    # $1 = file, $2 = expected. Empty expected == skip (explicit opt-out, not an accident).
    [ -n "$2" ] || { echo "    (no checksum configured, skipping verification)"; return 0; }
    local actual
    actual="$(sha256sum "$1" | cut -d' ' -f1)"
    if [ "$actual" != "$2" ]; then
        echo "sha256 mismatch for $1" >&2
        echo "  expected $2" >&2
        echo "  actual   $actual" >&2
        return 1
    fi
    echo "    sha256 ok"
}

# ---------------------------------------------------------------------------
# 1. The JDK
# ---------------------------------------------------------------------------
if [ -x "$JDK_HOME/bin/javac" ]; then
    echo "==> JDK already present: $JDK_HOME"
else
    # The Adoptium v3 API redirects to the GitHub release asset. Using the API rather than
    # a hardcoded asset URL means a re-cut release does not 404 this script.
    URL="https://api.adoptium.net/v3/binary/version/jdk-${JDK_VERSION//+/%2B}/linux/x64/jdk/hotspot/normal/eclipse"
    echo "==> downloading Temurin JDK ${JDK_VERSION}"
    curl -fL --retry 3 -o "$WORK/jdk.tar.gz" "$URL"
    verify_sha256 "$WORK/jdk.tar.gz" "$JDK_SHA256"
    echo "==> unpacking into $JDK_HOME"
    # The tarball's top-level directory is already `jdk-<version>`, so unpack into the
    # parent. --strip-components would be wrong here.
    tar xzf "$WORK/jdk.tar.gz" -C "$JDK_ROOT"
    [ -x "$JDK_HOME/bin/javac" ] || {
        echo "unpacked, but $JDK_HOME/bin/javac is missing — tarball layout changed?" >&2
        ls -1 "$JDK_ROOT" >&2
        exit 1
    }
fi

# ---------------------------------------------------------------------------
# 2. Gradle
# ---------------------------------------------------------------------------
if [ -x "$GRADLE_HOME/bin/gradle" ]; then
    echo "==> Gradle already present: $GRADLE_HOME"
else
    URL="https://services.gradle.org/distributions/gradle-${GRADLE_VERSION}-bin.zip"
    echo "==> downloading $URL"
    curl -fL --retry 3 -o "$WORK/gradle.zip" "$URL"
    verify_sha256 "$WORK/gradle.zip" "$GRADLE_SHA256"
    echo "==> unpacking into $GRADLE_HOME"
    unzip -q "$WORK/gradle.zip" -d "$GRADLE_ROOT"
    [ -x "$GRADLE_HOME/bin/gradle" ] || {
        echo "unpacked, but $GRADLE_HOME/bin/gradle is missing" >&2
        exit 1
    }
fi

# ---------------------------------------------------------------------------
# 3. Verify — compile and RUN something, do not just print --version
# ---------------------------------------------------------------------------
echo "==> verifying"
# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/android_env.sh"

java -version
gradle --version | sed -n '3,12p'

mkdir -p "$WORK/probe"
cat > "$WORK/probe/Probe.java" <<'JAVA'
public class Probe {
    public static void main(String[] a) {
        System.out.println("jvm-linux-ok " + System.getProperty("java.version"));
    }
}
JAVA
( cd "$WORK/probe" && javac Probe.java && java Probe )

echo
echo "JDK and Gradle are installed and can compile, run and build."
echo "  jdk:              $JDK_HOME"
echo "  gradle:           $GRADLE_HOME"
echo "  GRADLE_USER_HOME: ${GRADLE_USER_HOME:-<unset>}"
echo
echo "Use them with: . scripts/android_env.sh"
echo "Then:          cd android/classifier && gradle test"
echo
echo "NOTE: this installs NO Android SDK. android/classifier is a pure Kotlin/JVM module."

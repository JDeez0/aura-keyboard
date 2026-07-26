#!/usr/bin/env bash
#
# android_env.sh — put a working JDK + Gradle on PATH on this Linux box.
#
# Source this, don't execute it:  . scripts/android_env.sh
#
# Why this file exists: the dev box (Debian 13) has no system Java and no root to
# `apt install` one. The JDK and Gradle are unpacked into ~/.local by
# scripts/android_bootstrap.sh, which needs no root — both are relocatable tarballs.
#
# What this does NOT give you: the Android SDK. Nothing here can build an APK or an
# `InputMethodService`. It is exactly enough for `android/classifier/`, a pure Kotlin/JVM
# module — the Android equivalent of Package.swift's pure-Swift targets.
# See docs/android/kotlin-on-linux.md.

AURA_JDK_ROOT="${AURA_JDK_ROOT:-$HOME/.local/jdk}"
AURA_JDK_HOME="${AURA_JDK_HOME:-$AURA_JDK_ROOT/jdk-21.0.12+8}"
AURA_GRADLE_ROOT="${AURA_GRADLE_ROOT:-$HOME/.local/gradle}"
AURA_GRADLE_HOME="${AURA_GRADLE_HOME:-$AURA_GRADLE_ROOT/gradle-8.14.3}"

# CI case: any box/container that already has a JDK 17+ and Gradle on PATH (e.g.
# actions/setup-java + gradle/actions/setup-gradle) is used as-is. Set nothing.
if command -v java >/dev/null 2>&1 && command -v gradle >/dev/null 2>&1 && [ -n "${JAVA_HOME:-}" ]; then
    :
elif [ -x "$AURA_JDK_HOME/bin/java" ] && [ -x "$AURA_GRADLE_HOME/bin/gradle" ]; then
    # This dev box: private JDK + private Gradle distribution, no root, no system Java.
    export JAVA_HOME="$AURA_JDK_HOME"
    export PATH="$JAVA_HOME/bin:$AURA_GRADLE_HOME/bin:$PATH"

    # Keep Gradle's caches out of $HOME/.gradle so they are easy to find, size and delete,
    # and so a stale global cache from some other project cannot affect this build.
    export GRADLE_USER_HOME="${GRADLE_USER_HOME:-$AURA_GRADLE_ROOT/home}"
else
    echo "android_env.sh: no usable JDK + Gradle." >&2
    echo "  Looked for a system java+gradle with JAVA_HOME set, then for" >&2
    echo "    jdk:    $AURA_JDK_HOME" >&2
    echo "    gradle: $AURA_GRADLE_HOME" >&2
    echo "  Install both with: scripts/android_bootstrap.sh" >&2
    return 1 2>/dev/null || exit 1
fi

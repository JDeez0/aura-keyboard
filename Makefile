# Aura — developer entry points.
#
# ---------------------------------------------------------------------------
# READ THIS FIRST: make is a thin wrapper here, on purpose.
# ---------------------------------------------------------------------------
# Every target below delegates to a script in scripts/. That is not laziness —
# `make` is NOT INSTALLED on the primary development machine (Debian 13, no
# root, no package manager access), so a Makefile that contained the real logic
# would be a Makefile the main developer cannot run. The scripts are the
# canonical entry points and work with nothing but bash and python3:
#
#     bash scripts/check.sh          ==  make check
#     bash scripts/test.sh           ==  make test
#     bash scripts/privacy-guard.sh  ==  make privacy-guard
#
# If you have make, use make. If you do not, you lose nothing.
#
# ---------------------------------------------------------------------------
# WHAT RUNS WHERE
# ---------------------------------------------------------------------------
# Linux (this box, and ubuntu-latest in CI): Python tooling, the classifier,
# the privacy guard, workflow validation, docs checks.
#
# macOS only: anything involving Swift. There is no Swift toolchain, no Xcode
# and no simulator on Linux, so the Swift sources in app-host/ have never been
# compiled anywhere. `make mac-check` lists exactly what that leaves unverified.

SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

.PHONY: help check test classifier privacy-guard lint docs \
        determinism workflows mac-check setup hooks clean

## help: list the targets
help:
	@echo "Aura — make targets"
	@echo
	@sed -n 's/^## //p' $(MAKEFILE_LIST) | awk -F': ' '{t=$$1; $$1=""; sub(/^ /,""); printf "  %-14s %s\n", t, $$0}'
	@echo
	@echo "  Everything above runs on Linux except 'mac-check', which only"
	@echo "  documents what a Mac is required for."

## check: everything verifiable on Linux (run this before opening a PR)
check:
	@bash scripts/check.sh

## test: all Python test suites
test:
	@bash scripts/test.sh

## classifier: regenerate, retrain, evaluate, and check the quality gates
classifier:
	@bash scripts/classifier.sh

## privacy-guard: enforce the no-raw-text invariant (self-tested first)
privacy-guard:
	@bash scripts/privacy-guard.sh

## lint: workflows, whitespace, JSON, shell syntax, Python bytecode
lint:
	@bash scripts/lint.sh

## docs: check internal markdown links and file references
docs:
	@python3 scripts/check_docs_links.py

## determinism: rebuild the dataset twice under different hash seeds and diff
determinism:
	@python3 scripts/check_dataset_determinism.py

## workflows: validate .github/workflows YAML and Actions rules
workflows:
	@python3 scripts/validate_workflows.py

## setup: bootstrap a new machine (honest about the Linux/Mac split)
setup:
	@bash scripts/setup.sh

## hooks: print how to install the git pre-commit hook (does not install it)
hooks:
	@cat .github/hooks/README.md

## clean: remove Python bytecode and local scratch output
clean:
	@find . -name '__pycache__' -type d -prune -exec rm -rf {} + 2>/dev/null || true
	@find . -name '*.pyc' -delete 2>/dev/null || true
	@echo "cleaned"

## mac-check: list what cannot be verified on Linux and needs a Mac
mac-check:
	@echo "Everything below requires macOS + Xcode. None of it has ever run."
	@echo
	@echo "  BLOCKED ON AN XCODE PROJECT EXISTING"
	@echo "    There is no .xcodeproj/.xcworkspace. There IS a Package.swift,"
	@echo "    which compiles and tests the pure-logic subset on Linux —"
	@echo "    'make check' runs it. See docs/swift-on-linux.md for the"
	@echo "    file-by-file list of what that subset excludes and why."
	@printf  "    Swift sources present: "
	@find . -name '*.swift' -not -path './.git/*' -not -path './.build/*' | wc -l
	@echo "    The UIKit/SwiftUI/Screen-Time half has never been compiled."
	@echo
	@echo "  1. Compile the UIKit/SwiftUI half of the keyboard extension and host app"
	@echo "       xcodebuild -scheme AuraKeyboard -destination 'generic/platform=iOS' build"
	@echo "     -> .github/workflows/swift.yml runs this once a project exists."
	@echo "     The Foundation-only half already builds here: 'make check'."
	@echo
	@echo "  2. Run the XCTest suites"
	@echo "       xcodebuild test -scheme AuraKeyboard \\"
	@echo "         -destination 'platform=iOS Simulator,name=iPhone 16'"
	@echo
	@echo "  3. The Swift half of the Python<->Swift parity gate"
	@echo "     The Python half runs here ('make classifier'). The Swift half"
	@echo "     must load classifier/tests/fixtures/parity_cases.json and"
	@echo "     reproduce it. Until it does, KNOWN-1 (silent stub fallback)"
	@echo "     cannot be detected. See .github/workflows/parity.yml."
	@echo
	@echo "  4. SwiftLint"
	@echo "       brew install swiftlint && swiftlint lint --strict"
	@echo "     Config is in .swiftlint.yml. Not installable on this box."
	@echo
	@echo "  5. Binary-level network-egress proof (privacy audit CI-3b)"
	@echo "       otool -L <AuraKeyboard.appex/AuraKeyboard>"
	@echo "       nm -u  <AuraKeyboard.appex/AuraKeyboard> | grep -i 'socket\\|CFNetwork'"
	@echo "     scripts/privacy_guard.py proves this at the SOURCE level only."
	@echo
	@echo "  6. On-device measurements that no static check can substitute for"
	@echo "     - keyboard memory under Jetsam (<50 MB, 00-v1-scope.md section E)"
	@echo "     - Full Access on/off behaviour"
	@echo "     - Screen Time / Family Controls shielding"
	@echo "     - the manual privacy gates in pre-flight/03-privacy-posture.md section 7"

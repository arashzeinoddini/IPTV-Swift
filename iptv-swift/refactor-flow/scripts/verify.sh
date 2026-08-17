#!/usr/bin/env bash
# Build + test gate for the tvOS refactor.
# Usage (from apps/iptv-swift root):
#   bash refactor-flow/scripts/verify.sh          # full: package tests + tvOS build
#   bash refactor-flow/scripts/verify.sh --fast   # package tests only
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PKG_DIR="$REPO_ROOT/ZebraIPTV/Packages/ZebraKit"
APPLE_DIR="$REPO_ROOT/ZebraIPTV/appleApp"
WORKSPACE="appleApp.xcworkspace"
SCHEME="appleApp-tvOS"
LOG="$REPO_ROOT/xcodebuild-verify.log"

FAST=0
[[ "${1:-}" == "--fast" ]] && FAST=1

fail() { echo ""; echo "VERIFY: FAILED — $1"; exit 1; }

# ---------- 1. Swift package tests (host-runnable targets) ----------
if [[ -d "$PKG_DIR" ]]; then
  echo "── swift test (ZebraKit) ──────────────────────────────"
  if ! (cd "$PKG_DIR" && swift test 2>&1 | tail -40); then
    fail "swift test (see output above)"
  fi
else
  echo "── ZebraKit package not created yet — skipping swift test ──"
fi

if [[ $FAST -eq 1 ]]; then
  echo ""; echo "VERIFY: PASSED (fast mode — package tests only)"; exit 0
fi

# ---------- 2. tvOS app build (simulator) ----------
echo "── xcodebuild ($SCHEME → tvOS Simulator) ──────────────"
[[ -d "$APPLE_DIR/$WORKSPACE" ]] || fail "workspace not found: $APPLE_DIR/$WORKSPACE"

(
  cd "$APPLE_DIR"
  xcodebuild \
    -workspace "$WORKSPACE" \
    -scheme "$SCHEME" \
    -destination 'generic/platform=tvOS Simulator' \
    -configuration Debug \
    build
) >"$LOG" 2>&1
BUILD_STATUS=$?

if [[ $BUILD_STATUS -ne 0 ]]; then
  echo ""
  echo "────── Compile errors (de-duplicated, from $LOG) ──────"
  grep -E '(^|[[:space:]])(error|fatal error): ' "$LOG" | sort -u | head -40
  echo "────────────────────────────────────────────────────────"
  echo "Full log: $LOG"
  fail "xcodebuild"
fi

echo ""
echo "VERIFY: PASSED (package tests + tvOS build green)"

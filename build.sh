#!/bin/bash
# Builds ClaudeBar.app and the self-test binary with clang.
# No Xcode required — the Command Line Tools are enough.
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="ClaudeBar"
BUILD_DIR="build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"
MACOS_DIR="$APP_DIR/Contents/MacOS"

CFLAGS=(
  -fobjc-arc
  -fmodules
  -Wall
  -Wno-unused-variable
  -O2
  -mmacosx-version-min=10.14
)

FRAMEWORKS=(
  -framework AppKit
  -framework Foundation
  -framework ApplicationServices
  # Private framework providing the Control Strip entry points.
  -F /System/Library/PrivateFrameworks
  -framework DFRFoundation
)

# Logic sources, shared between the app and the tests.
CORE_SRC=(
  src/CBModels.m
  src/CBUsage.m
  src/CBFormat.m
  src/CBTranscript.m
  src/CBSessions.m
  src/CBCommands.m
  src/CBConfig.m
)

# UI sources, app only.
APP_SRC=(
  src/main.m
  src/CBAppDelegate.m
  src/CBTouchBarController.m
  src/CBMascotView.m
  src/CBTyper.m
)

rm -rf "$BUILD_DIR"
mkdir -p "$MACOS_DIR"

echo "==> Building $APP_NAME.app"
clang "${CFLAGS[@]}" "${FRAMEWORKS[@]}" \
  "${CORE_SRC[@]}" "${APP_SRC[@]}" \
  -o "$MACOS_DIR/$APP_NAME"

cp Info.plist "$APP_DIR/Contents/Info.plist"

# Ad-hoc signature. Accessibility permission is keyed to the signature, so an
# unsigned rebuild would silently lose the grant.
echo "==> Signing (ad-hoc)"
codesign --force --deep --sign - "$APP_DIR"

echo "==> Building self-tests"
clang "${CFLAGS[@]}" -framework Foundation -framework AppKit \
  "${CORE_SRC[@]}" tests/test_main.m \
  -o "$BUILD_DIR/claudebar-selftest"

echo
echo "Built:"
echo "  $APP_DIR"
echo "  $BUILD_DIR/claudebar-selftest"
echo
echo "Run tests:  ./$BUILD_DIR/claudebar-selftest"
echo "Run app:    open $APP_DIR"

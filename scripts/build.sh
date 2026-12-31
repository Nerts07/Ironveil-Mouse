#!/bin/bash
# Builds "build/Ironveil Mouse.app".
# It is signed with the certificate "Ironveil Signing" when this Mac has it. macOS then knows the next version as the same app and
# keeps the permission "Accessibility". Without it, each new build is a stranger, and the player has to allow it again.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
certificate="Ironveil Signing" signer=-
if security find-certificate -c "$certificate" >/dev/null 2>&1; then signer="$certificate"; fi
swift build -c release --product IronveilMouse
app="build/Ironveil Mouse.app" next="build/next/Ironveil Mouse.app"
rm -rf "$next"
mkdir -p "$next/Contents/MacOS" "$next/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/IronveilMouse" "$next/Contents/MacOS/IronveilMouse"
cp Info.plist "$next/Contents/Info.plist"
cp Icon.icns "$next/Contents/Resources/Helmet.icns"
# Without this, the program would tell everybody the folders and the user name of the Mac that built it.
strip -S -x "$next/Contents/MacOS/IronveilMouse"
if grep -rqaF "$HOME/" "$next"; then echo "the app still contains paths of this Mac" >&2; exit 1; fi
codesign --force --sign "$signer" "$next" 2>/dev/null
codesign --verify --deep --strict "$next"
if pgrep -qf "$PWD/$app/Contents/MacOS/IronveilMouse"; then
  echo "built $next. The old one is running, so quit it and run this again"
else
  rm -rf "$app"
  mv "$next" "$app"
  echo "built $app, signed with: $signer"
fi

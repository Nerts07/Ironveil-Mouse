#!/bin/bash
# Publishes a new version on GitHub. Every Ironveil Mouse finds it there by itself.
# A normal "git push" changes nothing for the players. Only this does, and it cannot be taken back from those who updated.
# Usage: scripts/release.sh 0.2 "What is new"
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
fail() { echo "$1" >&2; exit 1; }
version="${1:-}" notes="${2:-}" zip=build/Ironveil-Mouse.zip info=Info.plist app="build/release/Ironveil Mouse.app"

[[ "$version" =~ ^[0-9]+(\.[0-9]+)+$ && -n "$notes" ]] || fail 'Usage: scripts/release.sh 0.2 "What is new"'
[ "$(git branch --show-current)" = main ] || fail "Releases are made from the branch main."
[ -z "$(git status --porcelain)" ] || fail "Commit your changes first. A release is made of what is committed."
# With another signer, no installed copy would take the update.
security find-certificate -c "Ironveil Signing" >/dev/null 2>&1 || [ "${UNSIGNED:-}" = yes ] || fail 'The certificate "Ironveil Signing" is not on this Mac.'
git fetch --quiet --tags origin
git merge-base --is-ancestor origin/main HEAD || fail "GitHub has changes that are missing here. Get them first with git pull."
last="$(git tag --list 'v*' | sed 's/^v//' | sort -V | tail -1)"
if [ -n "$last" ]; then
  [ "$version" != "$last" ] && [ "$(printf '%s\n' "$last" "$version" | sort -V | tail -1)" = "$version" ] ||
    fail "The last version is $last, so the new one needs a higher number."
fi

mkdir -p build
swift test >build/release-tests.log 2>&1 || fail "The unit tests failed, see build/release-tests.log"
trap 'git restore "$info"' EXIT  # until the new number is committed
plutil -replace CFBundleShortVersionString -string "$version" "$info"
plutil -replace CFBundleVersion -string "$(date +%Y%m%d.%H%M%S)" "$info"
scripts/build.sh | tail -1
rm -rf build/release "$zip"
mkdir -p build/release
if [ -d "build/next/Ironveil Mouse.app" ]; then cp -R "build/next/Ironveil Mouse.app" "$app"; else cp -R "build/Ironveil Mouse.app" "$app"; fi
[ "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$version" ] || fail "The app has the wrong version."
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" "$zip"

git commit --quiet -m "Release $version" "$info"
trap - EXIT
git push --quiet origin main
# Players see it only when the file is complete: gh makes a draft, uploads, and publishes then.
gh release create "v$version" "$zip" --target "$(git rev-parse HEAD)" --latest --title "Ironveil Mouse $version" --notes "$notes"
# The app installs only a file with this checksum.
[ "$(gh api 'repos/{owner}/{repo}/releases/latest' --jq '.assets[] | select(.name == "Ironveil-Mouse.zip") | .digest')" = "sha256:$(shasum -a 256 "$zip" | cut -d' ' -f1)" ] ||
  fail "Published, but GitHub shows no matching checksum, so nobody can update. Look at the release on GitHub."
echo "Ironveil Mouse $version is out."

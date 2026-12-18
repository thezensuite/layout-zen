#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export LC_ALL=C
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
name="LayoutZen-$version-arm64.dmg"
test "$(uname -m)" = arm64
case "${1:-release}" in
    release)
        out=dist/release
        ./notarize.sh verify-image "$out/$name"
        ;;
    dev) out=dist ;;
    *) echo "Usage: ./sign-release.sh [dev|release]" >&2; exit 2 ;;
esac
(cd "$out" && shasum -a 256 -c "$name.sha256")
tools=$(dirname "$(find .build/artifacts -name generate_appcast -type f -print -quit)")
account=$(plutil -extract CFBundleIdentifier raw Info.plist)
expected=$(plutil -extract SUPublicEDKey raw Info.plist)
test "$("$tools/generate_keys" --account "$account" -p)" = "$expected"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cp "$out/$name" "$stage/"
base="https://github.com/thezensuite/layout-zen/releases/download/v$version"
"$tools/generate_appcast" --account "$account" --download-url-prefix "$base/" "$stage"
grep -Fq "$base/$name" "$stage/appcast.xml"
grep -Fq "<sparkle:bundleIdentifier>$account</sparkle:bundleIdentifier>" "$stage/appcast.xml"
grep -q 'sparkle:edSignature=' "$stage/appcast.xml"
signature=$(sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p' "$stage/appcast.xml")
"$tools/sign_update" --account "$account" --verify "$stage/appcast.xml"
"$tools/sign_update" --account "$account" --verify "$stage/$name" "$signature"
mv "$stage/appcast.xml" "$out/appcast.xml"

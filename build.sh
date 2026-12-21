#!/bin/bash
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")"
name=LayoutZen
mode=${1:-dev}
out=dist
case "$mode" in
    dev) ;;
    release)
        [[ "$(uname -m)" == arm64 ]] || { echo "Release on Apple silicon" >&2; exit 1; }
        ./notarize.sh check
        out=dist/release
        ;;
    *) echo "Usage: ./build.sh [dev|release]" >&2; exit 2 ;;
esac
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
app="$stage/image/$name.app"
mkdir -p "$app/Contents/"{MacOS,Resources} "$stage/AppIcon.iconset" "$out"
cp Info.plist "$app/Contents"
# Preserve each slice before SwiftPM reuses its products directory.
product=LayoutZen
exe="$app/Contents/MacOS/$product"
for arch in arm64 x86_64; do
    swift build -c release --arch "$arch"
    bin=$(swift build -c release --arch "$arch" --show-bin-path)
    cp "$bin/$product" "$stage/$arch"
done
lipo -create "$stage/arm64" "$stage/x86_64" -output "$exe"
for arch in arm64 x86_64; do
    lipo "$exe" -verify_arch "$arch"
done
sparkle=$(find .build/artifacts -type d -name Sparkle.xcframework -print -quit)
test -n "$sparkle"
mkdir -p "$app/Contents/Frameworks"
ditto "$sparkle/macos-arm64_x86_64/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
cp "$(dirname "$sparkle")/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE.txt"
# Copy only the text. A hidden checkout flag becomes FinderInfo on HFS+ images.
cat .build/checkouts/zen-kit/LICENSE > "$app/Contents/Resources/ZenKit-LICENSE.txt"
chmod 0644 "$app/Contents/Resources/ZenKit-LICENSE.txt"
install -m 0644 LICENSE "$app/Contents/Resources/LICENSE.txt"
install -m 0644 NOTICE "$app/Contents/Resources/NOTICE.txt"
cp Resources/MenuBarTemplate*.png "$app/Contents/Resources/"
for s in 16 32 128 256 512; do
    sips -z "$s" "$s" Resources/AppIcon.png --out "$stage/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
    sips -z "$((s*2))" "$((s*2))" Resources/AppIcon.png --out "$stage/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$stage/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
xattr -cr "$app"
if [[ "$mode" == release ]]; then
    ./notarize.sh sign-app "$app"
else
    codesign --force --sign - "$app"
    codesign --verify --deep --all-architectures --strict "$app"
fi
ln -s /Applications "$stage/image/Applications"
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
name="LayoutZen-$version.dmg"
hdiutil create -quiet -volname LayoutZen -srcfolder "$stage/image" -format UDZO "$stage/$name"
if [[ "$mode" == release ]]; then
    ./notarize.sh sign-image "$stage/$name"
fi
hdiutil verify -quiet "$stage/$name"
mv "$stage/$name" "$out/"
if [[ -e "$out/LayoutZen.app" ]]; then mv "$out/LayoutZen.app" "$stage/old.app"; fi
mv "$app" "$out/"
(cd "$out" && shasum -a 256 "$name" > "$name.sha256")

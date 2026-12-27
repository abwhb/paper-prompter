#!/bin/sh
set -eu
name=$(/usr/libexec/PlistBuddy -c 'Print CFBundleName' Resources/Info.plist)
bin=$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' Resources/Info.plist)
stage=$(mktemp -d "${TMPDIR:-/tmp}/universal.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/$name.app"
ditto --norsrc --noextattr "build/$name.app" "$app"
for arch in arm64 x86_64; do
    xcrun swiftc -target "$arch-apple-macosx14.0" -swift-version 5 -Osize -whole-module-optimization Sources/*.swift -o "$stage/$arch"
done
xcrun lipo -create "$stage/arm64" "$stage/x86_64" -output "$app/Contents/MacOS/$bin"
xcrun lipo "$app/Contents/MacOS/$bin" -verify_arch arm64 x86_64
if [ -n "${DEVELOPER_ID:-}" ]; then
    : "${NOTARY_PROFILE:?Supply a saved notarytool profile for distribution}"
    set -- --options runtime --timestamp --sign "$DEVELOPER_ID"
    if [ -f Resources/Capture.entitlements ]; then set -- "$@" --entitlements Resources/Capture.entitlements; fi
    codesign --force "$@" "$app"
    ditto -c -k --keepParent "$app" "$stage/submit.zip"
    xcrun notarytool submit "$stage/submit.zip" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
    spctl --assess --type execute -v "$app"
else
    echo 'Local preview only. No Developer ID or notarization.'
    codesign --force --sign - --timestamp=none "$app"
fi
codesign --verify --deep --strict --verbose=2 "$app"
# Keep AppleDouble entries out of Contents. Some ZIP tools extract them as extra
# files inside the signed bundle, which breaks strict signature verification.
ditto -c -k --sequesterRsrc --keepParent "$app" "$stage/$bin-macOS.zip"
ditto -x -k "$stage/$bin-macOS.zip" "$stage/check"
codesign --verify --deep --strict "$stage/check/$name.app"
if [ -n "${DEVELOPER_ID:-}" ]; then xcrun stapler validate "$stage/check/$name.app"; fi
mkdir -p build/release
mv "$stage/$bin-macOS.zip" build/release/
cd build/release
shasum -a 256 "$bin-macOS.zip" > SHA256SUMS
cat SHA256SUMS

#!/bin/zsh
# Builds Sorta Arc as a universal (Apple silicon + Intel) Mac app and command-line tool.
#
#   ./scripts/build.sh
#       Ad-hoc signed. Fine for your own Mac.
#
#   SIGN_ID="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE=sorta-arc ./scripts/build.sh
#       Signed and notarized, so downloads open without Gatekeeper warnings.
#       Create the profile once with: xcrun notarytool store-credentials sorta-arc
set -euo pipefail
cd "${0:A:h}/.."
ROOT=$PWD
VERSION=$(sed -n 's/^let appVersion = "\(.*\)"/\1/p' Sources/Core/Library.swift)
OUT=build
REL=$OUT/release
APP="$REL/Sorta Arc.app"

rm -rf "$REL"
mkdir -p "$REL"

# -file-prefix-map keeps this machine's paths out of the binaries.
FLAGS=(-swift-version 5 -O -gnone -file-prefix-map "$ROOT=." -debug-prefix-map "$ROOT=.")
for arch in arm64 x86_64; do
    mkdir -p "$OUT/$arch"
    swiftc $FLAGS -target $arch-apple-macos12 Sources/Core/*.swift Sources/CLI/main.swift -o "$OUT/$arch/sorta-arc"
    swiftc $FLAGS -parse-as-library -target $arch-apple-macos12 Sources/Core/*.swift Sources/App/*.swift -o "$OUT/$arch/SortaArc"
done

lipo -create "$OUT/arm64/sorta-arc" "$OUT/x86_64/sorta-arc" -output "$REL/sorta-arc"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "$OUT/arm64/SortaArc" "$OUT/x86_64/SortaArc" -output "$APP/Contents/MacOS/SortaArc"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
sed "s/__VERSION__/$VERSION/g" Resources/Info.plist > "$APP/Contents/Info.plist"

# Nothing from the build machine may end up in a published binary.
for bin in "$REL/sorta-arc" "$APP/Contents/MacOS/SortaArc"; do
    if strings -a "$bin" | grep -E -i -q "/Users/|$USER"; then
        echo "Refusing to ship: build machine paths in $bin"
        strings -a "$bin" | grep -E -i "/Users/|$USER" | head
        exit 1
    fi
done

if [[ -n "${SIGN_ID:-}" ]]; then
    codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$REL/sorta-arc"
    codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
else
    codesign --force --sign - "$REL/sorta-arc"
    codesign --force --sign - "$APP"
fi

(cd "$REL" && ditto -c -k --keepParent "Sorta Arc.app" "Sorta-Arc.zip")

if [[ -n "${SIGN_ID:-}" && -n "${NOTARY_PROFILE:-}" ]]; then
    xcrun notarytool submit "$REL/Sorta-Arc.zip" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$APP"
    rm "$REL/Sorta-Arc.zip"
    (cd "$REL" && ditto -c -k --keepParent "Sorta Arc.app" "Sorta-Arc.zip")
    (cd "$REL" && ditto -c -k sorta-arc sorta-arc-cli.zip)
    xcrun notarytool submit "$REL/sorta-arc-cli.zip" --keychain-profile "$NOTARY_PROFILE" --wait
    rm "$REL/sorta-arc-cli.zip"
fi

(cd "$REL" && shasum -a 256 Sorta-Arc.zip sorta-arc > SHA256SUMS.txt)
echo "Built Sorta Arc $VERSION in $REL:"
ls -la "$REL"

#!/bin/zsh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
version="${1:-2.4.2}"
derived="$root/dist/DerivedData"
app="$derived/Build/Products/Release/MacPower.app"
stage="$root/dist/dmg-root"
dmg="$root/dist/MacPower-${version}.dmg"

cd "$root"
mkdir -p "$root/dist"

xcodebuild \
  -project MacPower.xcodeproj \
  -scheme MacPower \
  -configuration Release \
  -destination 'platform=macOS' \
  -derivedDataPath "$derived" \
  build

# Apple Development signatures are not trusted on other Macs and often surface
# as “app is damaged” after download. Re-sign ad-hoc for the public DMG.
# Sign inside out. --deep would stamp the app entitlements onto the helper and
# drop disable-library-validation, so the helper cannot load its own dylibs.
for lib in "$app/Contents/Frameworks/MobileBattery/"*.dylib; do
  codesign --force --sign - --options runtime --timestamp=none "$lib"
done
codesign --force --sign - \
  --options runtime \
  --entitlements "$root/helpers/MobileBattery/helper.entitlements" \
  --timestamp=none \
  "$app/Contents/Helpers/MacPowerMobileBattery"
codesign --force --sign - \
  --options runtime \
  --entitlements "$root/MacPower/MacPower.entitlements" \
  --timestamp=none \
  "$app"
codesign -d --entitlements - "$app/Contents/Helpers/MacPowerMobileBattery" 2>&1 \
  | grep -q 'disable-library-validation'
"$app/Contents/Helpers/MacPowerMobileBattery" >/dev/null

rm -rf "$stage"
mkdir -p "$stage"
ditto "$app" "$stage/MacPower.app"
ln -s /Applications "$stage/Applications"

rm -f "$dmg"
hdiutil create \
  -volname "MacPower" \
  -srcfolder "$stage" \
  -ov \
  -format UDZO \
  "$dmg"

zip="$root/dist/MacPower-${version}.zip"
rm -f "$zip"
ditto -c -k --keepParent "$stage/MacPower.app" "$zip"
checksum="$(shasum -a 256 "$zip" | awk '{print $1}')"

echo "Created $dmg"
echo "Created $zip"
echo "<!-- macpower-sha256"
echo "$checksum"
echo "-->"
codesign -dv --verbose=2 "$stage/MacPower.app" 2>&1 | head -20

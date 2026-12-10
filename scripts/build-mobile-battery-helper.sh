#!/bin/bash
# Builds the iPhone / Apple Watch helper and copies it into an app bundle.
# The helper dynamically links LGPL libimobiledevice and its siblings.
# Usage: scripts/build-mobile-battery-helper.sh path/to/MacPower.app/Contents
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONTENTS="${1:-}"
if [[ -z "$CONTENTS" ]]; then
    echo "usage: $0 path/to/MacPower.app/Contents" >&2
    exit 1
fi

if ! command -v brew >/dev/null 2>&1; then
    echo "error: Homebrew is required to build the mobile battery helper." >&2
    exit 1
fi

prefix_for() {
    brew --prefix "$1" 2>/dev/null
}

IDEVICE="$(prefix_for libimobiledevice)"
PLIST="$(prefix_for libplist)"
USBMUXD="$(prefix_for libusbmuxd)"
for dir in "$IDEVICE" "$PLIST" "$USBMUXD"; do
    if [[ ! -d "$dir/lib" || ! -d "$dir/include" ]]; then
        echo "error: missing $dir. Install with: brew install libimobiledevice" >&2
        exit 1
    fi
done

CLANG=(xcrun --sdk macosx clang)
SDKROOT_PATH="$(xcrun --sdk macosx --show-sdk-path)"
STAGE="$ROOT/build/mobile-battery"
mkdir -p "$STAGE"
HELPER="$STAGE/MacPowerMobileBattery"
SOURCE="$ROOT/helpers/MobileBattery/main.m"

"${CLANG[@]}" -isysroot "$SDKROOT_PATH" -fobjc-arc -O2 -mmacosx-version-min=14.0 \
    -I"$IDEVICE/include" -I"$PLIST/include" -I"$USBMUXD/include" \
    "$SOURCE" \
    -L"$IDEVICE/lib" -L"$PLIST/lib" -L"$USBMUXD/lib" \
    -limobiledevice-1.0 -lusbmuxd-2.0 -lplist-2.0 \
    -framework Foundation -framework CoreFoundation \
    -Wl,-headerpad_max_install_names \
    -Wl,-rpath,@executable_path/../Frameworks/MobileBattery \
    -o "$HELPER"

python3 - "$HELPER" "$STAGE/dylibs" <<'PY'
import os, shutil, subprocess, sys

helper, dest = sys.argv[1], sys.argv[2]
if os.path.isdir(dest):
    shutil.rmtree(dest)
os.makedirs(dest)

def otool(path):
    out = subprocess.check_output(["otool", "-L", path], text=True)
    deps = []
    for line in out.splitlines()[1:]:
        line = line.strip()
        if not line:
            continue
        deps.append(line.split(" (", 1)[0])
    return deps

copied = {}

def consider(path):
    real = os.path.realpath(path)
    if real in copied:
        return
    name = os.path.basename(real)
    target = os.path.join(dest, name)
    shutil.copy2(real, target)
    os.chmod(target, 0o755)
    copied[real] = name
    for dep in otool(real):
        if dep.startswith("/opt/homebrew/") or dep.startswith("/usr/local/"):
            if os.path.exists(dep):
                consider(dep)

for dep in otool(helper):
    if dep.startswith("/opt/homebrew/") or dep.startswith("/usr/local/"):
        if os.path.exists(dep):
            consider(dep)

def rewrite(path):
    for dep in otool(path):
        base = os.path.basename(dep)
        if base in set(copied.values()) and dep != f"@rpath/{base}":
            subprocess.check_call(["install_name_tool", "-change", dep, f"@rpath/{base}", path])
    if path != helper:
        ident = f"@rpath/{os.path.basename(path)}"
        subprocess.check_call(["install_name_tool", "-id", ident, path])
        subprocess.check_call(["install_name_tool", "-add_rpath", "@loader_path", path])

rewrite(helper)
for name in copied.values():
    rewrite(os.path.join(dest, name))
PY

HELPERS="$CONTENTS/Helpers"
FRAMEWORKS="$CONTENTS/Frameworks/MobileBattery"
LICENSES="$CONTENTS/Resources/MobileBatteryLicenses"
mkdir -p "$HELPERS" "$FRAMEWORKS" "$LICENSES"
cp "$HELPER" "$HELPERS/MacPowerMobileBattery"
chmod 755 "$HELPERS/MacPowerMobileBattery"
rm -f "$FRAMEWORKS"/*.dylib
cp "$STAGE/dylibs/"*.dylib "$FRAMEWORKS/"
rm -rf "$LICENSES"
mkdir -p "$LICENSES"
cp -R "$ROOT/helpers/MobileBattery/ThirdPartyNotices/." "$LICENSES/"

sign_identity() {
    local identity="${EXPANDED_CODE_SIGN_IDENTITY:-}"
    if [[ -z "$identity" ]]; then
        identity="${CODE_SIGN_IDENTITY:-"-"}"
    fi
    case "$identity" in
        ""|"-"|"Apple Development"|"Apple Distribution"|"Developer ID Application")
            printf '%s' "-"
            ;;
        *)
            printf '%s' "$identity"
            ;;
    esac
}

IDENTITY="$(sign_identity)"
# Public hardened-runtime switch so the helper can load the bundled LGPL dylibs.
# It is not an Apple private entitlement.
codesign --force --sign "$IDENTITY" --options runtime --timestamp=none \
    --entitlements "$ROOT/helpers/MobileBattery/helper.entitlements" \
    "$HELPERS/MacPowerMobileBattery"
for lib in "$FRAMEWORKS"/*.dylib; do
    codesign --force --sign "$IDENTITY" --options runtime --timestamp=none "$lib"
done

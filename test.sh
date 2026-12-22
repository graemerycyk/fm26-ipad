#!/bin/bash
# Non-device tests. Only synthetic inputs and the installed Xcode SDKs are used.
set -euo pipefail
umask 077
cd "$(dirname "$0")"
tmp=$(mktemp -d /private/tmp/fm26-check.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
export CLANG_MODULE_CACHE_PATH="$tmp/Cache"
xcrun --sdk macosx clang -O1 -Wall -Werror -Ishim/overrides tests/test_assets.c -o "$tmp/paths"
"$tmp/paths"
xcrun --sdk macosx clang -O1 -fobjc-arc -DFM_COMPUTER_NAME_TEST -framework Foundation \
    shim/overrides/SystemConfiguration.m -o "$tmp/computer-name"
"$tmp/computer-name"

for file in ./*.sh; do bash -n "$file"; done
plutil -lint shim/Info-ios.plist shim/entitlements.plist
/usr/bin/python3 -I -B tests/test_tools.py
/usr/bin/python3 -I -B tests/test_transfer.py
/usr/bin/python3 -I -B tests/test_compare.py

xcrun --sdk macosx clang -Ishim/overrides -O2 -Wall -Wextra -Werror -std=c99 \
    tests/test_bc.c -o "$tmp/texture"
"$tmp/texture"
xcrun --sdk macosx clang -O1 -arch arm64 -mcpu=apple-m1 -DVECTOR_TEST \
    shim/overrides/AppKit_Vector.m -o "$tmp/vector"
"$tmp/vector"
xcrun --sdk macosx clang -O1 -fobjc-arc -framework Foundation tests/test_keyboard.m \
    shim/overrides/Carbon.m shim/overrides/CoreServices.m -o "$tmp/keys"
"$tmp/keys"
xcrun --sdk macosx clang -O1 -fobjc-arc -framework Foundation tests/test_frames.m -o "$tmp/frames"
"$tmp/frames"
xcrun --sdk macosx clang -fobjc-arc -framework Foundation tools/macinfo.m -o "$tmp/macinfo"
xcrun --sdk iphoneos clang -target arm64-apple-ios17 -mcpu=apple-a12 \
    -fobjc-arc -O1 -fsyntax-only shim/overrides/*.m
if [[ "${1:-}" == "--metal" ]]; then
    xcrun --sdk macosx clang -Ishim/overrides -O2 -Wall -Wextra -Werror -fobjc-arc \
        -framework Foundation -framework Metal tests/test_metal.m -o "$tmp/metal"
    "$tmp/metal"
fi
xcrun --sdk macosx clang -arch arm64 -fobjc-arc -Wall -Wextra -Werror tests/semaphores.m -o "$tmp/semaphores"
"$tmp/semaphores" 2>"$tmp/countertest.log"
echo "Source checks passed."

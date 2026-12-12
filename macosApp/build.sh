#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $(uname -s) != Darwin || $(uname -m) != arm64 ]]; then
    echo "Goodtime requires Apple Silicon and Xcode to build." >&2
    exit 1
fi

./gradlew :shared:linkDebugFrameworkMacosArm64
frameworks="$PWD/shared/build/bin/macosArm64/debugFramework"
app="$PWD/macosApp/build/Goodtime.app"
mkdir -p "$app/Contents/MacOS"
plutil -lint macosApp/Info.plist
cp macosApp/Info.plist "$app/Contents/Info.plist"
flags=(-parse-as-library -target arm64-apple-macos13.0 -sdk "$(xcrun --sdk macosx --show-sdk-path)"
       -F "$frameworks" -framework GoodtimeKit -lsqlite3 -lc++)
xcrun swiftc "${flags[@]}" macosApp/Goodtime.swift -o "$app/Contents/MacOS/Goodtime"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
if [[ ${1:-} == --test ]]; then
    xcrun swiftc "${flags[@]}" macosApp/SmokeTest.swift -o macosApp/build/SmokeTest
    macosApp/build/SmokeTest
fi
echo "Built $app"

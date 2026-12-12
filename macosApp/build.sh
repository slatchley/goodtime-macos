#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $(uname -s) != Darwin || $(uname -m) != arm64 ]]; then
    echo "Goodtime requires Apple Silicon and Xcode to build." >&2
    exit 1
fi

build="$PWD/macosApp/build"
app="$build/Goodtime.app"
sqlite="${SQLITE_PREFIX:-/opt/homebrew/opt/sqlite}"
# Sign outside synced folders: Finder can attach metadata that blocks codesign.
derived="${TMPDIR:-/tmp}/Goodtime-$(pwd | shasum | cut -c1-16)"
xcodebuild -quiet -project macosApp/Goodtime.xcodeproj -scheme Goodtime \
    -configuration Debug -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath "$derived" SQLITE_PREFIX="$sqlite" build
product="$derived/Build/Products/Debug/Goodtime.app"
codesign --verify --deep --strict "$product"
mkdir -p "$build"
stage=$(mktemp -d "$build/.goodtime.XXXXXX")
trap 'rm -rf "$stage"' EXIT
ditto --noextattr --norsrc "$product" "$stage/Goodtime.app"
# Synced folders may immediately restore FinderInfo on the copy. The original
# passed strict verification above; verify the copied signature and resources.
codesign --verify --deep "$stage/Goodtime.app"
if [[ ${1:-} == --test ]]; then
    xcrun swiftc -parse-as-library -target arm64-apple-macos13.0 -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
        -F "$PWD/shared/build/bin/macosArm64/debugFramework" -framework GoodtimeKit \
        "$sqlite/lib/libsqlite3.a" -Xlinker -dead_strip -lc++ \
        macosApp/Sources/{AlarmSound,SessionSummary}.swift macosApp/SmokeTest.swift -o "$build/SmokeTest"
    "$build/SmokeTest" "$stage/Goodtime.app"
fi
# Swap on the same volume so a failed install leaves the previous build intact.
if [[ -e "$app" ]]; then
    xcrun swift -e '
        import Darwin
        if renamex_np(CommandLine.arguments[1], CommandLine.arguments[2], UInt32(RENAME_SWAP)) != 0 {
            perror("Could not replace Goodtime.app")
            exit(1)
        }
    ' "$stage/Goodtime.app" "$app"
else
    mv "$stage/Goodtime.app" "$app"
fi
echo "Built $app"

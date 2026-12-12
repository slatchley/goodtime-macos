#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $(uname -s) != Darwin || $(uname -m) != arm64 ]]; then
    echo "Goodtime requires Apple Silicon and Xcode to build." >&2
    exit 1
fi

build="$PWD/macosApp/build"
app="$build/Goodtime.app"
configuration=Debug
case "${1:-}" in
    --dmg) configuration=Release ;;
    --test|"") ;;
    *) echo "Usage: $0 [--test|--dmg]" >&2; exit 1 ;;
esac
sqlite="${SQLITE_PREFIX:-/opt/homebrew/opt/sqlite}"
# Sign outside synced folders: Finder can attach metadata that blocks codesign.
derived="${TMPDIR:-/tmp}/Goodtime-$(pwd | shasum | cut -c1-16)"
xcodebuild -quiet -project macosApp/Goodtime.xcodeproj -scheme Goodtime \
    -configuration "$configuration" -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath "$derived" SQLITE_PREFIX="$sqlite" build
product="$derived/Build/Products/$configuration/Goodtime.app"
codesign --verify --deep --strict "$product"
mkdir -p "$build"
root="$build"
if [[ $configuration == Release ]]; then root="$derived"; fi
stage=$(mktemp -d "$root/.goodtime.XXXXXX")
cleanup() {
    if [[ -n ${mounted:-} ]]; then hdiutil detach "$stage/mount" || return; fi
    rm -rf "$stage"
}
mounted=
trap cleanup EXIT
mkdir "$stage/payload"
staged="$stage/payload/Goodtime.app"
ditto --noextattr --norsrc "$product" "$staged"
# Synced folders may immediately restore FinderInfo on the copy. The original
# passed strict verification above; verify the copied signature and resources.
codesign --verify --deep "$staged"
if [[ $configuration == Release ]]; then
    ln -s /Applications "$stage/payload/Applications"
    hdiutil create -volname Goodtime -srcfolder "$stage/payload" -fs HFS+ -format UDZO "$stage/Goodtime.dmg"
    hdiutil verify "$stage/Goodtime.dmg"
    mkdir "$stage/mount"
    hdiutil attach -readonly -nobrowse -mountpoint "$stage/mount" "$stage/Goodtime.dmg"
    mounted=yes
    staged="$stage/mount/Goodtime.app"
    codesign --verify --deep --strict "$staged"
    [[ $(readlink "$stage/mount/Applications") == /Applications ]]
    binary="$staged/Contents/MacOS/Goodtime"
    [[ -x "$binary" ]]
    otool -L "$binary" | awk 'NR > 1 && $1 !~ /^\/(System\/Library|usr\/lib)\// {
        print "Unexpected runtime dependency: " $1 > "/dev/stderr"; bad=1
    } END { exit bad }'
fi
if [[ ${1:-} == --test || $configuration == Release ]]; then
    framework=$(echo "$configuration" | tr '[:upper:]' '[:lower:]')
    xcrun swiftc -parse-as-library -target arm64-apple-macos13.0 -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
        -F "$PWD/shared/build/bin/macosArm64/${framework}Framework" -framework GoodtimeKit \
        "$sqlite/lib/libsqlite3.a" -Xlinker -dead_strip -lc++ \
        macosApp/Sources/{AlarmSound,SessionSummary}.swift macosApp/SmokeTest.swift -o "$build/SmokeTest"
    "$build/SmokeTest" "$staged"
fi
if [[ $configuration == Release ]]; then
    mv -f "$stage/Goodtime.dmg" "$build/Goodtime.dmg"
    echo "Built $build/Goodtime.dmg"
    exit 0
fi
# Swap on the same volume so a failed install leaves the previous build intact.
if [[ -e "$app" ]]; then
    xcrun swift -e '
        import Darwin
        if renamex_np(CommandLine.arguments[1], CommandLine.arguments[2], UInt32(RENAME_SWAP)) != 0 {
            perror("Could not replace Goodtime.app")
            exit(1)
        }
    ' "$staged" "$app"
else
    mv "$staged" "$app"
fi
echo "Built $app"

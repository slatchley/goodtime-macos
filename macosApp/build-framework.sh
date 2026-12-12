#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Finder-launched Xcode doesn't inherit shell startup files.
if [[ -z "${JAVA_HOME:-}" ]]; then
    export JAVA_HOME=$(/usr/libexec/java_home -F -v 21 2>/dev/null || echo /opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home)
fi
if [[ ! -f "$SQLITE_PREFIX/lib/libsqlite3.a" ]]; then
    echo "error: Install SQLite with brew install sqlite or set SQLITE_PREFIX."
    exit 1
fi
./gradlew ":shared:link${CONFIGURATION}FrameworkMacosArm64"

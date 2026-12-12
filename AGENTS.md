# Goodtime macOS

- `macosApp/build.sh` builds the same `Goodtime.xcodeproj` target as Xcode. Put app code and assets under the synchronized `macosApp/Sources/` group. Keep `SmokeTest.swift` outside it: it has its own `@main` and compiles separately.
- In `Sources/GoodtimeApp.swift`, the window and `MenuBarExtra` share one app-owned `TimerModel`. Keep `MacTimer` commands and callbacks on the main queue. Render `MacSnapshot`; Kotlin handles countdown, expiry and restoration.
- `shared/src/macosArm64Main/.../MacTimer.kt` exposes the engine through the static `GoodtimeKit` framework. Put cross-platform logic and tests in `commonMain`/`commonTest`. `mobileMain`/`mobileTest` feed Android and iOS only.

## Verification from the repo root

- Mac builds target Apple Silicon, macOS 13+. Select Xcode, use JDK 21 and install `brew install sqlite`. Both native links use `$SQLITE_PREFIX/lib/libsqlite3.a` (prefix defaults to `/opt/homebrew/opt/sqlite`).
- Mac CI runs `./gradlew :shared:macosArm64Test` then `macosApp/build.sh --test`. The script links the debug framework, builds and ad hoc signs `macosApp/build/Goodtime.app`, then tests the Swift bridge with temporary storage.
- The smoke test also compiles `Sources/SessionSummary.swift` and `Sources/AlarmSound.swift`, and takes the built app path to check bundled audio. Xcode includes `iosApp/iosApp/Sounds/` directly. For expiry, notifications and quit/relaunch recovery, follow `macosApp/README.md`. The app uses live data in `~/Library/Application Support/Goodtime/`.
- Mac projects are shared labels (`""` maps to the built-in label). `MacLibrary.kt` supplies history separately from per-second timer snapshots and defines the versioned JSON archive.
- Focused shared test: `./gradlew :shared:testAndroidHostTest --tests '*TimerStateRestorationTest'`. Android CI runs `./gradlew :shared:testAndroidHostTest :androidApp:check` then `./gradlew spotlessCheck`. iOS CI uses JDK 25 for `./gradlew :shared:iosSimulatorArm64Test`.
- Room exports schemas to `shared/schemas/`. Gradle stages them into ignored `shared/src/androidHostTest/assets/` for migration tests; edit neither the staged copies nor generated KSP implementations.
- `./gradlew :shared:spotlessApply` applies ktlint and repository license headers to shared Kotlin sources. Spotless does not check Swift.

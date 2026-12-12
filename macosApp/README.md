# Goodtime for Apple Silicon

This development build targets macOS 13 or newer. It uses SwiftUI, Swift Charts, and the static Kotlin/Native framework GoodtimeKit. The window and menu bar share one timer. The desktop app supports countdown focus sessions, breaks, pause, resume, reset, adjustable durations, a seven-day chart, and optional completion notifications. Purchases, mobile backups, and Intel builds are outside this version.

## Build and test

Use an Apple Silicon Mac with Xcode selected, JDK 21, and the Android SDK configured for the Gradle project (API 37 and Build Tools 36). From the repository root run

```sh
./gradlew :shared:macosArm64Test
macosApp/build.sh --test
open macosApp/build/Goodtime.app
```

The script compiles the debug framework, builds an ad hoc signed app with the Xcode Swift compiler, and optionally exercises the Swift bridge using a temporary data directory. This local build has no distribution certificate or notarization.

For a manual check, set a one-minute focus session, start it from the menu bar, and pause it in the window. Resume and quit while running. Reopen the app to check restoration. Allow notifications and verify one alert at expiry, a new minute on today's chart, and the transition to a break. Reset discards an unfinished session. Closing the window leaves the menu bar active.

Room and DataStore use `~/Library/Application Support/Goodtime/`. The database uses the existing shared schema and migrations. There is no automatic data transfer from mobile.

## Development on Linux

With the same JDK and Android SDK, cross-compile the Kotlin libraries and run the host checks with

```sh
./gradlew -Pkotlin.native.enableKlibsCrossCompilation=true \
  :shared:compileKotlinMacosArm64 :shared:compileTestKotlinMacosArm64 \
  :shared:compileKotlinIosSimulatorArm64 :shared:compileTestKotlinIosSimulatorArm64
./gradlew :shared:testAndroidHostTest :androidApp:check spotlessCheck
```

Kotlin library compilation checks the platform code and generated Room implementations. Framework linking, Swift compilation, and native test execution require macOS.

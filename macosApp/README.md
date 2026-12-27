# Goodtime for Apple Silicon

This development build targets macOS 13 or newer. It uses SwiftUI, Swift Charts, and the static Kotlin/Native framework GoodtimeKit. The window and menu bar share one timer. The desktop app supports countdown focus sessions, breaks, pause, resume, reset, adjustable durations, a seven-day chart, and optional completion notifications. Purchases, mobile backups, and Intel builds are outside this version.

## Build and test

Use an Apple Silicon Mac with Xcode 16 or newer selected and JDK 21. The AndroidX SQLite bindings reference `sqlite3_load_extension`, which Apple's SQLite omits. The native tests and app link Homebrew's static SQLite library. From the repository root run

```sh
brew install sqlite
export SQLITE_PREFIX="$(brew --prefix sqlite)"
./gradlew :shared:macosArm64Test
macosApp/build.sh --test
open macosApp/build/Goodtime.app
```

The script builds the Goodtime Debug scheme with `xcodebuild`, verifies the local signature, and with `--test` runs `SmokeTest.swift` separately against a temporary data directory. This local build has no distribution certificate or notarization.

### Test on another Apple Silicon Mac

Run `macosApp/build.sh --dmg` to create `macosApp/build/Goodtime.dmg` from the Release configuration. The script verifies the disk image, checks the mounted app's signature and dependencies, and runs the smoke test against the Release framework. The Debug app stays in place.

Transfer the DMG as a single file, open it on the other Mac, and drag Goodtime to Applications. This test build is ad hoc signed and not notarized. If macOS blocks a trusted copy, check **System Settings → Privacy & Security → Open Anyway** after the first launch attempt.

### Working in Xcode

Open `macosApp/Goodtime.xcodeproj`, select **Goodtime → My Mac**, and press ⌘R. The **Build GoodtimeKit** phase runs Gradle for the selected configuration before Swift compilation. When `JAVA_HOME` is unset it looks for a registered JDK 21, then Homebrew's `openjdk@21`. For a custom SQLite installation, override `SQLITE_PREFIX` in the target build settings.

Xcode automatically includes files under `Sources/`. Open `Sources/Views/FocusChart.swift` for a preview with sample data. Xcode builds in DerivedData; the script writes `macosApp/build/Goodtime.app`. Both use the same live data directory, so quit one before running the other.

### Timer controls

Click the menu bar countdown to control the same timer as the main window. The picture-in-picture button in either view opens a draggable floating timer that stays above other windows. Close it with × without interrupting the session.

Open Settings with ⌘, to edit durations while the timer is idle, enable launch at login, or turn on global shortcuts. Control–Option–Space starts, pauses, resumes or advances the timer. Control–Option–M toggles the floating timer. Both shortcuts are off by default. Enable launch at login from the copy you intend to keep; macOS may require approval in Login Items.

For a manual check, save a one-minute focus session in Settings, start it from the menu bar, and pause it in the window. Resume and quit while running. Reopen the app to check restoration. Allow notifications and verify one alert at expiry, a new minute on today's chart, and the transition to a break. Reset discards an unfinished session. Closing the window leaves the menu bar active.

For recovery testing on a disposable data directory, start a countdown, reboot, and reopen after the deadline. Verify the timer is complete and history contains exactly one session. Repeat with a paused countdown; its remaining time should be unchanged, and the reboot downtime should not be credited as focus time. The completion journal replays an interrupted Room insert under the same row ID. Run only one copy of Goodtime against the data directory at a time.

### Alarm sounds

Open **Settings → Sounds** (⌘,) to pick a completion sound for each session type. The defaults are Positive Chime for focus, Harp Chime for breaks and Marimba for long breaks. **Same as break** follows the break choice. Play buttons preview the sounds locally; **Test notification** uses macOS notification delivery for the selected phase without replacing a running alarm.

Use **Silent** to keep only the banner. Turning banners off as well disables that alarm. Sound changes apply to the current countdown. If previews work but notifications are quiet, check System Settings → Notifications → Goodtime and the active Focus mode.

For a delivery check, change the focus sound during a one-minute countdown, send a break test notification, and verify the focus alarm still plays once at the original deadline. Repeat across sleep and quit/relaunch. The automated smoke test decodes the bundled recordings without playing them.

### Projects, profiles and history

While idle, choose **No project → New Project…** in the main window to create and select a colored label. Use the smile button to insert emoji into its name. Select a project and a countdown profile independently in the window or menu bar; the profile menu spells out its minutes, e.g. `Focus 25 min · Rest 5 min · Long rest 15 min every 4 sessions`. Settings saves reusable profiles; `25/5 · 15 every 4` means 25 focus minutes, a 5-minute break and a 15-minute long break after four focus sessions.

Open **Manage Projects** with ⌘L, from either timer's project menu, or from Settings → Projects. Double-click a row to rename or recolor it. Drag rows to reorder them with search cleared. Starred projects appear first in the timer menu. The selected project is protected until the timer is reset.

Use the row menu to archive a project, hiding it from timer menus while keeping its sessions in Statistics. Restore it from the Archived tab. Deleting a project keeps its sessions under **No project** by default; you can instead move them to another active project or confirm permanent removal of the sessions.

Click the weekly chart or press ⌘Y to open **Statistics**. The project filter applies to both tabs.

- **Overview:** switch between focus time and session counts. Group the history chart by day, week, month or year, use the arrows to page through older periods, and hover for exact values. Totals use the local completion date and exclude breaks.
- **Productive hours:** each tile represents one local hour of the day. Recent sessions contribute more to color intensity. Hover for unweighted minutes over the past year. Focus minutes are counted backward from completion and split across hours.
- **Timeline:** filter sessions by period and optionally hide breaks. The current streak counts consecutive local focus days ending today or yesterday for the chosen project, independent of the period filter.

**Export** writes a version 2 JSON archive of active and archived projects, colors, favorites, ordering, countdown profiles and all sessions, including notes, regardless of filters. **Import** merges version 1 or 2 Mac archives while idle, keeping existing project settings and skipping duplicate sessions. It does not restore app preferences, the selected profile or a running timer.

Room and DataStore use `~/Library/Application Support/Goodtime/`. The database uses the existing shared schema and migrations. There is no automatic data transfer from mobile.

## Development on Linux

With JDK 21 and the Android SDK (API 37 and Build Tools 36), cross-compile the Kotlin libraries and run the host checks with

```sh
./gradlew -Pkotlin.native.enableKlibsCrossCompilation=true \
  :shared:compileKotlinMacosArm64 :shared:compileTestKotlinMacosArm64 \
  :shared:compileKotlinIosSimulatorArm64 :shared:compileTestKotlinIosSimulatorArm64
./gradlew :shared:testAndroidHostTest :androidApp:check spotlessCheck
```

Kotlin library compilation checks the platform code and generated Room implementations. Framework linking, Swift compilation, and native test execution require macOS.

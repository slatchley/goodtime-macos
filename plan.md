# Goodtime for macOS roadmap

Keep the interface native to macOS with SwiftUI and Swift Charts. Reuse the shared Kotlin engine through `GoodtimeKit` for timer behavior, persistence and statistics.

## 1. Establish the development build

- [x] Build the app locally and verify that it launches.
- [x] Run `./gradlew :shared:macosArm64Test` (96 passed) and `macosApp/build.sh --test` (build, signing and Swift bridge smoke test passed).
- [x] Verify the one-minute session in `macosApp/README.md`: window and menu bar controls stayed in sync, the running timer survived relaunch, and expiry produced one alert and one added focus minute.
- [x] Verify recovery with the timer process suspended across expiry. Both the normal and suspended runs restored at 57 seconds, saved exactly one session, and transitioned to a break on request.
- [x] Verify expiry during Mac sleep. On wake, the session was complete, with exactly one alert and one added focus minute.

## 2. Organize the native client

- [x] Split the client into `GoodtimeApp`, `TimerModel`, views and `SessionNotifications` under `macosApp/Sources/`. The window and menu bar share one app-owned timer.
- [x] Update `macosApp/build.sh` to build the Xcode target and compile the Swift smoke test separately.
- [x] Add `Goodtime.xcodeproj` for debugging, previews, assets and local signing. Verified the Debug build directly with `xcodebuild` and through `macosApp/build.sh --test`.

## 3. Improve the Mac experience

- [x] Refine the timer window and add an interactive menu bar popover with a shared countdown dial.
- [x] Add native Settings (`⌘,`), opt-in global shortcuts and launch at login. Shortcut registration verified; actual launch after login still needs a user-session check.
- [x] Add a compact floating timer with playback and reset controls. Verified panel open and close.
- [x] Create a mint hourglass app icon and check the window, popover and Settings in light and dark appearances.
- [x] Spell out focus, rest and long-break minutes in the timer profile menu instead of the "25/5" shorthand.

## 4. Expand timer and history features

- [x] Expose project labels, reusable countdown profiles and long breaks through the Kotlin bridge.
- [x] Add History (`⌘Y`) with project and period filters, session details, focus statistics and daily streaks.
- [x] Add JSON export and transactional merge import for projects, profiles and sessions. Tested invalid data and duplicate imports with temporary storage.

## 4.1. Detailed statistics

- [x] Open Statistics from the timer chart or ⌘Y. Share the project filter across Overview and Timeline.
- [x] Show focus time or session counts for today, this week, this month and all time.
- [x] Add a mint area chart with hover details and paging by day, week, month or year.
- [x] Show productive hours, streaks, active days, average session length, best day and project totals.
- [x] Verify light and dark layouts and test calendar boundaries, missing periods and hourly splits.

## 4.2. Alarm sounds

- [x] Bundle six existing WAV sounds and add Settings → Sounds with previews, System Default and Silent.
- [x] Save separate focus, break and long-break choices, including Same as break, and a banner preference.
- [x] Replace the active alarm when preferences change and keep test notifications separate.
- [x] Check bundled audio decoding, silent and inherited choices, and settings changes during countdown.
- [ ] Confirm audible notification delivery on the Mac, including after sleep and relaunch.

## 4.3. Project management

- [x] Add Manage Projects (⌘L), searchable active and archived lists and focus totals. Reorder by dragging the grip handle with a drop-position highlight, since SwiftUI List row dragging never took effect on macOS; the order saves automatically.
- [x] Create, rename and recolor projects with emoji in the name and favorites pinned in the timer menus.
- [x] Show one project identity everywhere: NSMenu flattens tinted SF Symbols to the label color, so the timer menus, Manage Projects rows and the editor preview share pre-drawn colored dots.
- [x] Archive and restore without hiding history. Offer reassignment or separately confirmed deletion of sessions.
- [x] Export version 2 project metadata and import both archive versions. Exercise project changes with temporary storage.

## 5. Prepare for distribution

- [x] Package a Release app and a Goodtime.dmg with `macosApp/build.sh --dmg`: ad hoc signed, verified in the script (signature, mount, runtime dependencies) and smoke tested. Not notarized.
- [ ] Build a release version and configure Developer ID signing.
- [ ] Notarize the DMG, then verify installation on a clean Mac.
- [ ] Add automatic updates.

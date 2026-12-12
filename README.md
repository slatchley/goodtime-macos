# Goodtime for macOS

This repository is an independent fork of [Goodtime](https://github.com/adrcotfas/goodtime), the open-source productivity timer created by Adrian Cotfas. It adds a native SwiftUI app for Apple Silicon Macs and uses Goodtime’s shared Kotlin timer engine.

## Using the Mac app

Start a focus session from the menu bar or the main window. Both control the same timer, so you can close the window and keep working. When the session ends, start a break whenever you’re ready.

- Set your own focus and break durations.
- Pause, resume, or reset a session.
- Get optional notifications when a session ends.
- Review the last seven days of focus time in a chart.

The app stores your settings and session history locally in `~/Library/Application Support/Goodtime/`. It doesn’t import data from the mobile apps.

## Build and run

This development build requires **macOS 13 or later on Apple Silicon**. Follow the [macOS build and test guide](macosApp/README.md) to set up Xcode, JDK 21, and the Android SDK required by the shared Gradle project.

Once the prerequisites are installed, run these commands from the repository root.

```sh
macosApp/build.sh --test
open macosApp/build/Goodtime.app
```

## Original project and license

For the Android and iOS apps, visit the [original Goodtime project](https://github.com/adrcotfas/goodtime). Thanks to Adrian Cotfas and the Goodtime contributors for the timer engine and mobile apps.

This fork is licensed under the [GNU General Public License v3.0 or later](COPYING.md).

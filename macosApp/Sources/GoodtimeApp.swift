// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

@main
struct GoodtimeApp: App {
    @StateObject private var model = TimerModel()

    var body: some Scene {
        Window("Goodtime", id: "timer") {
            TimerPanel(model: model)
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(after: .windowArrangement) {
                Button(model.miniVisible ? "Hide Floating Timer" : "Show Floating Timer",
                       action: model.toggleMini)
            }
        }

        Window("Statistics", id: "history") {
            HistoryView(model: model)
        }
        .defaultSize(width: 820, height: 720)
        .keyboardShortcut("y", modifiers: .command)

        Window("Manage Projects", id: "projects") {
            ProjectsView(model: model)
        }
        .defaultSize(width: 610, height: 500)
        .keyboardShortcut("l", modifiers: .command)

        Settings { Preferences(model: model) }

        MenuBarExtra {
            TimerMenu(model: model)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: model.state?.paused == true ? "pause.circle" : "hourglass")
                Text(model.state?.display ?? "Goodtime").monospacedDigit()
            }
        }
        .menuBarExtraStyle(.window)
    }
}

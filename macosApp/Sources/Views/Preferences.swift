// SPDX-License-Identifier: GPL-3.0-or-later
import ServiceManagement
import GoodtimeKit
import SwiftUI

struct SettingsButton: View {
    var body: some View {
        Group {
            if #available(macOS 14, *) {
                SettingsLink { Label("Settings…", systemImage: "gearshape") }
            } else {
                Button {
                    NSApp.activate(ignoringOtherApps: true)
                    NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                } label: { Label("Settings…", systemImage: "gearshape") }
            }
        }
        .help("Settings (⌘,)")
    }
}

struct Preferences: View {
    @ObservedObject var model: TimerModel
    @Environment(\.openWindow) private var openWindow
    @State private var login = SMAppService.mainApp.status
    @State private var loginError: String?

    var body: some View {
        TabView {
            general.tabItem { Label("General", systemImage: "gearshape") }
            timer.tabItem { Label("Timer", systemImage: "timer") }
            Form {
                Section("Projects") {
                    Button("Manage Projects…") { openWindow(id: "projects") }
                    Text("Edit labels, choose colors, pin favorites and organize your projects. Open anytime with ⌘L.")
                        .foregroundStyle(.secondary)
                }
            }.tabItem { Label("Projects", systemImage: "tag") }
            SoundPreferences(model: model, notifications: model.notifications)
                .tabItem { Label("Sounds", systemImage: "speaker.wave.2") }
            keyboard.tabItem { Label("Shortcuts", systemImage: "keyboard") }
        }
        .formStyle(.grouped)
        .frame(width: 470, height: 420)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            login = SMAppService.mainApp.status
        }
    }

    private var timer: some View {
        Form {
            Section("Timer profile") {
                if let state = model.state {
                    Durations(model: model, focus: state.profile.focus, rest: state.profile.rest,
                              longBreaks: state.profile.interval > 0,
                              longRest: state.profile.longRest > 0 ? state.profile.longRest : 15,
                              interval: state.profile.interval > 0 ? state.profile.interval : 4)
                        .id(state.profile.title)
                        .disabled(!state.idle)
                    if !state.idle {
                        Text("Reset the timer to edit session lengths.").foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var general: some View {
        Form {
            Section("General") {
                Toggle("Launch at login", isOn: Binding(
                    get: { login == .enabled || login == .requiresApproval },
                    set: setLogin
                ))
                if login == .requiresApproval {
                    Button("Approve in Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                }
                if let loginError { Text(loginError).foregroundStyle(.red) }
            }
        }
    }

    private var keyboard: some View {
        Form {
            Section("Keyboard") {
                Toggle("Enable global shortcuts", isOn: Binding(
                    get: { model.shortcutsEnabled }, set: model.setShortcuts
                ))
                LabeledContent("Start, pause or resume", value: "⌃⌥Space")
                LabeledContent("Show or hide floating timer", value: "⌃⌥M")
                if model.shortcutError {
                    Text("A shortcut is unavailable. Check other apps and try again.").foregroundStyle(.red)
                }
            }
        }
    }

    private func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = error.localizedDescription }
        login = SMAppService.mainApp.status
    }
}

private struct Durations: View {
    @ObservedObject var model: TimerModel
    @State var focus: Int32
    @State var rest: Int32
    @State var longBreaks: Bool
    @State var longRest: Int32
    @State var interval: Int32

    private var profile: MacProfile {
        MacProfile(focus: focus, rest: rest, longRest: longBreaks ? longRest : 0, interval: longBreaks ? interval : 0)
    }

    var body: some View {
        Stepper("Focus: \(focus) min", value: $focus, in: 1...120)
        Stepper("Break: \(rest) min", value: $rest, in: 1...60)
        Toggle("Long breaks", isOn: $longBreaks)
        if longBreaks {
            Stepper("Long break: \(longRest) min", value: $longRest, in: 1...120)
            Stepper("After \(interval) focus sessions", value: $interval, in: 2...12)
        }
        Button("Save and use profile") { model.apply(profile) }
            .disabled(profile.title == model.state?.profile.title)
            .keyboardShortcut(.defaultAction)
    }
}

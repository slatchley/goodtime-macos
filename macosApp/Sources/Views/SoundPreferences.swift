// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct SoundPreferences: View {
    @ObservedObject var model: TimerModel
    @ObservedObject var notifications: SessionNotifications
    @StateObject private var preview = SoundPreviewPlayer()
    @State private var testPhase = AlarmPhase.focus
    @State private var previewError: String?
    @State private var testing = false

    var body: some View {
        Form {
            Section("Session alarms") {
                ForEach(AlarmPhase.allCases, id: \.self) { phase in
                    LabeledContent("\(phase.rawValue) complete") {
                        Picker("Sound", selection: selection(for: phase)) {
                            if phase == .longRest {
                                Text("Same as break").tag(AlarmSound?.none)
                                Divider()
                            }
                            ForEach(AlarmSound.allCases, id: \.self) { sound in
                                Text(sound.title).tag(Optional(sound))
                            }
                        }
                        .labelsHidden()
                        .frame(width: 170)
                        Button {
                            testPhase = phase
                            previewError = nil
                            do { try preview.play(notifications.options.sound(for: phase)) }
                            catch { previewError = error.localizedDescription }
                        } label: { Image(systemName: "play.fill") }
                        .buttonStyle(.borderless)
                        .disabled(notifications.options.sound(for: phase) == .silent)
                        .help("Preview \(phase.rawValue.lowercased()) sound")
                        .accessibilityLabel("Preview \(phase.rawValue.lowercased()) sound")
                    }
                }
                Toggle("Show notification banners", isOn: Binding(
                    get: { notifications.options.banners }, set: notifications.setBanners
                ))
            }
            Section {
                HStack {
                    Picker("Test alarm", selection: $testPhase) {
                        ForEach(AlarmPhase.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.labelsHidden().frame(width: 145)
                    Spacer()
                    Button("Test notification") {
                        preview.stop()
                        previewError = nil
                        testing = true
                        Task {
                            await notifications.test(testPhase)
                            testing = false
                        }
                    }.disabled(testing)
                }
                if let message = previewError ?? notifications.errorMessage {
                    Text(message).foregroundStyle(.secondary)
                }
            } footer: {
                Text("Notification sounds follow macOS volume, notification permissions and Focus settings.")
            }
        }
        .disabled(model.state == nil)
        .onDisappear { preview.stop() }
    }

    private func selection(for phase: AlarmPhase) -> Binding<AlarmSound?> {
        Binding {
            phase == .longRest ? notifications.options.longRest : notifications.options.sound(for: phase)
        } set: { sound in
            preview.stop()
            previewError = nil
            testPhase = phase
            if phase == .longRest { notifications.setLongBreak(sound) }
            else if let sound { model.setSound(sound, focus: phase == .focus) }
        }
    }
}

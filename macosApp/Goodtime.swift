// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Charts
import GoodtimeKit
import SwiftUI
import UserNotifications

private extension MacSnapshot {
    var display: String { String(format: "%02lld:%02lld", seconds / 60, seconds % 60) }
    var phase: String { focus ? "Focus" : "Break" }
    var action: String {
        if finished { return focus ? "Start break" : "Start focus" }
        if running { return "Pause" }
        return paused ? "Resume" : "Start"
    }
}

final class TimerModel: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published private(set) var state: MacSnapshot?
    @Published private(set) var failure: String?
    private var timer: MacTimer?
    private let center = UNUserNotificationCenter.current()
    private let alarm = "goodtime.session.end"

    override init() {
        super.init()
        center.delegate = self
        do {
            let files = FileManager.default
            let root = try files.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                     appropriateFor: nil, create: true)
            let directory = root.appendingPathComponent("Goodtime", isDirectory: true)
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
            timer = MacTimer(directory: directory.path, onChange: { [weak self] snapshot in
                self?.receive(snapshot)
            }, onError: { [weak self] message in
                self?.failure = message
            })
        } catch {
            failure = error.localizedDescription
        }
    }

    private func receive(_ snapshot: MacSnapshot) {
        let wasRunning = state?.running
        state = snapshot
        // The scheduled alert may still be queued when the timer reaches zero.
        guard !snapshot.finished, wasRunning != snapshot.running else { return }
        center.removePendingNotificationRequests(withIdentifiers: [alarm])
        guard snapshot.running else { return }
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] allowed, _ in
            guard allowed else { return }
            DispatchQueue.main.async {
                guard let self, let current = self.state, current.running else { return }
                let content = UNMutableNotificationContent()
                content.title = "\(current.phase) complete"
                content.body = current.focus ? "Time for a break." : "Ready to focus?"
                content.sound = .default
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, Double(current.seconds)),
                                                                 repeats: false)
                self.center.add(UNNotificationRequest(identifier: self.alarm, content: content, trigger: trigger))
            }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
        completion([.banner, .sound])
    }

    func toggle() { timer?.primaryAction() }
    func reset() { timer?.reset() }
    func update(focus: Int, rest: Int) {
        timer?.setDurations(focus: Int32(focus), rest: Int32(rest))
    }
}

private struct TimerPanel: View {
    @ObservedObject var model: TimerModel
    @State private var editing = false
    @State private var focus = 25
    @State private var rest = 5

    var body: some View {
        VStack(spacing: 18) {
            if let failure = model.failure {
                Text("Couldn’t load Goodtime").font(.headline)
                Text(failure).textSelection(.enabled)
            } else if let state = model.state {
                HStack {
                    Text(state.dateLabel).foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        focus = Int(state.workMinutes)
                        rest = Int(state.breakMinutes)
                        editing = true
                    } label: {
                        Label("Timer settings", systemImage: "slider.horizontal.3")
                    }
                    .disabled(state.running || state.paused || state.finished)
                    .popover(isPresented: $editing) {
                        VStack(alignment: .leading, spacing: 14) {
                            Stepper("Focus  \(focus) min", value: $focus, in: 1...120)
                            Stepper("Break  \(rest) min", value: $rest, in: 1...60)
                            Button("Save") {
                                model.update(focus: focus, rest: rest)
                                editing = false
                            }.keyboardShortcut(.defaultAction)
                        }.padding().frame(width: 230)
                    }
                }
                Text(state.finished ? "\(state.phase) complete" : state.phase)
                    .font(.title2.weight(.medium))
                Text(state.display)
                    .font(.system(size: 76, weight: .light, design: .rounded))
                    .monospacedDigit()
                HStack {
                    Button(state.action, action: model.toggle)
                        .buttonStyle(.borderedProminent).keyboardShortcut(.space, modifiers: [])
                    Button("Reset", action: model.reset)
                        .disabled(!state.running && !state.paused && !state.finished)
                }.controlSize(.large)
                Divider()
                HStack {
                    Text("Focus minutes").font(.headline)
                    Spacer()
                    Text("Today  \(state.week.last?.intValue ?? 0) min")
                }
                Chart(0..<7, id: \.self) { index in
                    let day = Calendar.current.date(byAdding: .day, value: index - 6, to: Date())!
                    BarMark(x: .value("Day", day, unit: .day),
                            y: .value("Minutes", state.week[index].intValue))
                        .cornerRadius(4)
                }
                .chartXAxis { AxisMarks(values: .stride(by: .day)) { AxisValueLabel(format: .dateTime.weekday(.abbreviated)) } }
                .frame(height: 112)
            } else {
                ProgressView("Loading timer…")
            }
        }.padding(28).frame(width: 420, height: 480)
    }
}

@main
struct GoodtimeApp: App {
    @StateObject private var model = TimerModel()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Goodtime", id: "timer") {
            TimerPanel(model: model)
        }.windowResizability(.contentSize)

        MenuBarExtra {
            if let state = model.state, model.failure == nil {
                Button(state.action, action: model.toggle)
                Button("Reset", action: model.reset)
                Divider()
            }
            Button("Show Goodtime") {
                openWindow(id: "timer")
                NSApp.activate(ignoringOtherApps: true)
            }
            Button("Quit Goodtime") { NSApp.terminate(nil) }
        } label: {
            Label(model.state?.display ?? "Goodtime", systemImage: "timer")
        }
    }
}

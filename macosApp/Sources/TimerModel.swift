// SPDX-License-Identifier: GPL-3.0-or-later
import Combine
import Foundation
import GoodtimeKit

extension MacSnapshot {
    var display: String { String(format: "%02lld:%02lld", seconds / 60, seconds % 60) }
    var phase: String { focus ? "Focus" : longBreak ? "Long break" : "Break" }
    var idle: Bool { !running && !paused && !finished }
    var remaining: Double {
        let duration = focus ? workMinutes : longBreak ? profile.longRest : breakMinutes
        return min(1, max(0, Double(seconds) / (60 * Double(max(1, duration)))))
    }
    var action: String {
        if finished { return focus ? "Start break" : "Start focus" }
        if running { return "Pause" }
        return paused ? "Resume" : "Start"
    }
}

@MainActor
final class TimerModel: ObservableObject {
    @Published private(set) var state: MacSnapshot?
    @Published private(set) var failure: String?
    @Published private(set) var library: MacLibrary?
    @Published var showingTimeline = false
    private var timer: MacTimer?
    let notifications = SessionNotifications()
    private let shortcuts = GlobalShortcuts()
    private var mini: FloatingTimer?
    @Published private(set) var miniVisible = false
    @Published private(set) var shortcutsEnabled = false
    @Published private(set) var shortcutError = false

    init() {
        if UserDefaults.standard.bool(forKey: "globalShortcuts") {
            setShortcuts(true)
        }
        do {
            let files = FileManager.default
            let root = try files.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                     appropriateFor: nil, create: true)
            let directory = root.appendingPathComponent("Goodtime", isDirectory: true)
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
            timer = MacTimer(directory: directory.path, onChange: { [weak self] snapshot in
                self?.state = snapshot
                self?.notifications.update(snapshot)
            }, onError: { [weak self] message in
                self?.failure = message
            })
            notifications.timer = timer
            timer?.observeLibrary { [weak self] in self?.library = $0 }
        } catch {
            failure = error.localizedDescription
        }
    }

    func toggleMini() {
        if let mini {
            mini.close()
            self.mini = nil
        } else {
            mini = FloatingTimer(model: self)
            mini?.orderFrontRegardless()
        }
        miniVisible = mini != nil
    }

    func setShortcuts(_ enabled: Bool) {
        shortcuts.stop()
        shortcutError = enabled && !shortcuts.start(
            toggle: { [weak self] in self?.toggle() },
            mini: { [weak self] in self?.toggleMini() }
        )
        shortcutsEnabled = enabled && !shortcutError
        UserDefaults.standard.set(shortcutsEnabled, forKey: "globalShortcuts")
    }

    func toggle() {
        guard state != nil, failure == nil else { return }
        timer?.primaryAction()
    }
    func reset() { timer?.reset() }
    func setSound(_ sound: AlarmSound, focus: Bool) {
        timer?.setSound(focus: focus, name: sound.rawValue)
    }
    func selectProject(_ name: String) { timer?.selectProject(name: name) }
    func saveProject(_ project: MacProject, original: String?, select: Bool = false,
                     completion: @escaping (String?) -> Void) {
        timer?.saveProject(original: original, project: project, select: select, callback: completion)
    }

    func reorderProjects(_ names: [String], completion: @escaping (String?) -> Void) {
        timer?.reorderProjects(names: names, callback: completion)
    }

    func removeProject(_ name: String, destination: String?, completion: @escaping (String?) -> Void) {
        timer?.removeProject(name: name, destination: destination, callback: completion)
    }

    func apply(_ profile: MacProfile) {
        timer?.setProfile(focus: profile.focus, rest: profile.rest,
                          longRest: profile.longRest, interval: profile.interval)
    }

    func exportLibrary(_ callback: @escaping (String?, String?) -> Void) {
        guard let timer else {
            callback(nil, "Could not export archive: timer unavailable.")
            return
        }
        timer.exportLibrary(callback: callback)
    }

    func importLibrary(_ json: String, callback: @escaping (String) -> Void) {
        timer?.importLibrary(json: json, callback: callback)
    }
}

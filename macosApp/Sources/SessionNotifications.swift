// SPDX-License-Identifier: GPL-3.0-or-later
import GoodtimeKit
import UserNotifications

@MainActor
final class SessionNotifications: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private let alarm = "goodtime.session.end"
    private var latest: MacSnapshot?
    weak var timer: MacTimer?
    private var scheduling: Task<Void, Never>?
    @Published private(set) var options = AlarmOptions()
    @Published private(set) var errorMessage: String?

    override init() {
        super.init()
        if let name = UserDefaults.standard.string(forKey: "longBreakSound") {
            options.longRest = name == "inherit" ? nil : AlarmSound(rawValue: name) ?? .marimba
        }
        options.banners = UserDefaults.standard.object(forKey: "alarmBanners") as? Bool ?? true
        center.delegate = self
    }

    func setLongBreak(_ sound: AlarmSound?) {
        UserDefaults.standard.set(sound?.rawValue ?? "inherit", forKey: "longBreakSound")
        options.longRest = sound
        if latest?.longBreak == true { schedule() }
    }

    func setBanners(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: "alarmBanners")
        options.banners = enabled
        schedule()
    }

    func update(_ snapshot: MacSnapshot) {
        let wasRunning = latest?.running
        let previous = options.sound(for: phase)
        latest = snapshot
        let focus = AlarmSound(rawValue: snapshot.focusSound) ?? .chime
        let rest = AlarmSound(rawValue: snapshot.breakSound) ?? .harp
        if options.focus != focus { options.focus = focus }
        if options.rest != rest { options.rest = rest }
        if wasRunning != snapshot.running {
            schedule()
        } else if snapshot.running && previous != options.sound(for: phase) {
            schedule()
        }
    }

    private var phase: AlarmPhase {
        latest?.focus == true ? .focus : latest?.longBreak == true ? .longRest : .rest
    }

    private func schedule() {
        scheduling?.cancel()
        // An alert may still be queued when the timer reaches zero.
        guard latest?.finished != true else { return }
        guard latest?.running == true, let content = options.content(for: phase) else {
            center.removePendingNotificationRequests(withIdentifiers: [alarm])
            return
        }
        // Read the engine's monotonic countdown after any permission prompt.
        scheduling = Task {
            do {
                guard try await authorize(), !Task.isCancelled,
                      let remaining = timer?.remainingMillis(), remaining > 0 else { return }
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: Double(remaining) / 1000,
                                                               repeats: false)
                try await center.add(UNNotificationRequest(identifier: alarm, content: content, trigger: trigger))
            } catch {
                if !Task.isCancelled { errorMessage = error.localizedDescription }
            }
        }
    }

    private func authorize() async throws -> Bool {
        let allowed = try await center.requestAuthorization(options: [.alert, .sound])
        errorMessage = allowed ? nil : "Allow Goodtime in System Settings → Notifications."
        return allowed
    }

    func test(_ phase: AlarmPhase) async {
        guard let content = options.content(for: phase, test: true) else {
            errorMessage = "This alarm has both sound and banners turned off."
            return
        }
        do {
            guard try await authorize() else { return }
            try await center.add(UNNotificationRequest(identifier: "goodtime.alarm.test", content: content, trigger: nil))
            let settings = await center.notificationSettings()
            if content.sound != nil && settings.soundSetting == .disabled {
                errorMessage = "Turn on notification sounds for Goodtime in System Settings."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
        let content = notification.request.content
        var presentation: UNNotificationPresentationOptions = []
        if !content.title.isEmpty { presentation.insert(.banner) }
        if content.sound != nil { presentation.insert(.sound) }
        completion(presentation)
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later
import AVFoundation
import AppKit
import UserNotifications

enum AlarmSound: String, CaseIterable {
    case system, bubble = "bubble_pop", digital = "digital_tone", chime = "positive_chime"
    case marimba, harp = "harp_chime", doorbell, silent

    var title: String {
        switch self {
        case .system: return "System Default"
        case .silent: return "Silent"
        default: return rawValue.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    var filename: String? {
        self == .system || self == .silent ? nil : "\(rawValue).wav"
    }

    var notificationSound: UNNotificationSound? {
        if let filename { return UNNotificationSound(named: UNNotificationSoundName(filename)) }
        return self == .silent ? nil : .default
    }
}

enum AlarmPhase: String, CaseIterable {
    case focus = "Focus", rest = "Break", longRest = "Long break"
}

struct AlarmOptions: Equatable {
    var focus: AlarmSound = .chime
    var rest: AlarmSound = .harp
    var longRest: AlarmSound? = .marimba
    var banners = true

    func sound(for phase: AlarmPhase) -> AlarmSound {
        switch phase {
        case .focus: return focus
        case .rest: return rest
        case .longRest: return longRest ?? rest
        }
    }

    func content(for phase: AlarmPhase, test: Bool = false) -> UNMutableNotificationContent? {
        let sound = sound(for: phase)
        guard banners || sound != .silent else { return nil }
        let content = UNMutableNotificationContent()
        if banners {
            content.title = test ? "Goodtime · \(phase.rawValue) test" : "\(phase.rawValue) complete"
            content.body = test ? sound.title : phase == .focus ? "Time for a break." : "Ready to focus?"
        }
        content.sound = sound.notificationSound
        return content
    }
}

@MainActor
final class SoundPreviewPlayer: ObservableObject {
    private var player: AVAudioPlayer?

    func play(_ sound: AlarmSound) throws {
        stop()
        if sound == .system { NSSound.beep(); return }
        guard let filename = sound.filename else { return }
        guard let url = Bundle.main.url(forResource: filename, withExtension: nil) else {
            throw CocoaError(.fileNoSuchFile)
        }
        player = try AVAudioPlayer(contentsOf: url)
        guard player?.play() == true else { throw CocoaError(.fileReadUnknown) }
    }

    func stop() {
        player?.stop()
        player = nil
    }
}

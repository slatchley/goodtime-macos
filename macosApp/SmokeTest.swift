// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import GoodtimeKit

@main
struct SmokeTest {
    static func main() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }

        var latest: MacSnapshot?
        let timer = MacTimer(directory: root.path, onChange: { latest = $0 },
                             onError: { fatalError($0) })
        defer { timer.close() }
        func waitFor(_ name: String, _ check: (MacSnapshot) -> Bool) {
            let deadline = Date().addingTimeInterval(15)
            while Date() < deadline {
                if let snapshot = latest, check(snapshot) { return }
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            }
            fatalError("Timed out waiting for \(name)")
        }

        waitFor("initial state") { $0.week.count == 7 && $0.seconds == 1500 }
        timer.setDurations(focus: 1, rest: 2)
        waitFor("updated profile") { $0.seconds == 60 && $0.breakMinutes == 2 }
        timer.primaryAction()
        waitFor("countdown") { $0.running && $0.seconds < 60 }
        timer.primaryAction()
        waitFor("pause") { $0.paused }
        timer.primaryAction()
        waitFor("resume") { $0.running }
        timer.reset()
        waitFor("reset") { !$0.running && !$0.paused && $0.seconds == 60 }
    }
}

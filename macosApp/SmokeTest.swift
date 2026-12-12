// SPDX-License-Identifier: GPL-3.0-or-later
import AVFoundation
import Foundation
import GoodtimeKit

@main
struct SmokeTest {
    static func main() throws {
        try checkAlarms()
        checkStatistics()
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

        // Queue a profile and Start before the fresh database has a default label.
        timer.setProfile(focus: 30, rest: 5, longRest: 0, interval: 0)
        timer.primaryAction()
        waitFor("start during initialization") { $0.running }
        precondition(latest!.week.count == 7 && (1790...1800).contains(latest!.seconds))
        timer.reset()
        waitFor("reset after initialization") { !$0.running && !$0.paused && $0.seconds == 1800 }
        var library: MacLibrary?
        timer.observeLibrary { library = $0 }
        func project(_ name: String, archived: Bool = false) -> MacProject {
            MacProject(name: name, colorIndex: 7, favorite: true, archived: archived)
        }
        func change(fails: Bool = false, _ perform: (@escaping (String?) -> Void) -> Void) {
            var done = false
            perform { error in
                precondition((error != nil) == fails, error ?? "Expected project validation error")
                done = true
            }
            waitFor("project change") { _ in done }
        }
        // Start immediately, without giving the database observers a run-loop turn.
        timer.saveProject(original: nil, project: project("Research"), select: true) { precondition($0 == nil) }
        timer.setProfile(focus: 1, rest: 2, longRest: 10, interval: 3)
        timer.primaryAction()
        waitFor("immediate start") { $0.running }
        precondition(latest!.project == "Research" && (1...60).contains(latest!.seconds))
        precondition(latest!.breakMinutes == 2 && latest!.profile.longRest == 10 && latest!.profile.interval == 3)
        waitFor("project") { _ in library?.labels.first?.name == "Research" }
        precondition(library?.labels.first?.favorite == true)
        change(fails: true) { timer.removeProject(name: "Research", destination: "", callback: $0) }
        change(fails: true) { timer.saveProject(original: "Research", project: project("Work"), select: false, callback: $0) }
        waitFor("countdown") { $0.running && $0.seconds < 60 }
        let remaining = timer.remainingMillis()
        precondition(remaining > 0 && remaining <= latest!.seconds * 1000)
        timer.setSound(focus: true, name: AlarmSound.digital.rawValue)
        timer.setSound(focus: false, name: AlarmSound.silent.rawValue)
        waitFor("alarm preferences during countdown") {
            $0.focusSound == "digital_tone" && $0.breakSound == "silent" && $0.running
        }
        precondition((1...remaining).contains(timer.remainingMillis()))
        timer.primaryAction()
        waitFor("pause") { $0.paused }
        precondition(timer.remainingMillis() == 0)
        timer.primaryAction()
        waitFor("resume") { $0.running }
        precondition(timer.remainingMillis() > 0)
        timer.reset()
        waitFor("reset") { !$0.running && !$0.paused && $0.seconds == 60 }
        timer.selectProject(name: "")
        waitFor("default project") { $0.project.isEmpty }

        func merge(_ json: String) -> String {
            var result: String?
            timer.importLibrary(json: json) { result = $0 }
            waitFor("import") { _ in result != nil }
            return result!
        }
        let archive = """
        {"version":1,"projects":["Studio"],"profiles":[{"focus":45,"rest":7,"longRest":0,"interval":0}],
        "sessions":[
          {"timestamp":1704110400000,"minutes":20,"interruptions":0,"project":"Studio","notes":"draft","focus":true},
          {"timestamp":1704196800000,"minutes":25,"interruptions":0,"project":"Studio","notes":"","focus":true},
          {"timestamp":1704283200000,"minutes":2885,"interruptions":0,"project":"Studio","notes":"","focus":false}
        ]}
        """
        precondition(merge(archive.replacingOccurrences(of: "2885", with: "-1")).hasPrefix("Invalid"))
        precondition(merge(archive.replacingOccurrences(of: "\"focus\":false", with: "\"focus\":true")).hasPrefix("Invalid"))
        precondition(merge(archive).hasPrefix("Imported 3"))
        waitFor("library") { _ in
            library?.sessions.count == 3 && library?.profiles.contains { $0.focus == 45 } == true
        }
        let summary = SessionSummary(entries: library!.sessions, days: 2, now: Date(timeIntervalSince1970: 1704283201))
        precondition(summary.streak == 2 && summary.activeDays == 1 && summary.minutes == 25 && summary.count == 1)
        // Make only the temporary database's session query fail, then retry.
        func renameTable(_ from: String, to: String) throws {
            let sqlite = Process()
            sqlite.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
            sqlite.arguments = [root.appendingPathComponent("goodtime-db").path,
                                ".timeout 5000", "ALTER TABLE \(from) RENAME TO \(to)"]
            try sqlite.run()
            sqlite.waitUntilExit()
            precondition(sqlite.terminationStatus == 0)
        }
        try renameTable("localSession", to: "hiddenSession")
        var exportError: String?
        timer.exportLibrary { json, error in
            precondition(json == nil && Thread.isMainThread)
            exportError = error
        }
        waitFor("export error") { _ in exportError != nil }
        try renameTable("hiddenSession", to: "localSession")
        var json: String?
        timer.exportLibrary { result, error in
            precondition(error == nil)
            json = result
        }
        waitFor("export") { _ in json != nil }
        precondition(json!.contains("draft") && json!.contains("Research"))
        let exported = try JSONSerialization.jsonObject(with: Data(json!.utf8)) as! [String: Any]
        let sessions = exported["sessions"] as! [[String: Any]]
        precondition(sessions.contains { $0["focus"] as? Bool == false && $0["minutes"] as? Int == 2885 })
        precondition(merge(json!).hasPrefix("Imported 0"))

        timer.selectProject(name: "Studio")
        change { timer.saveProject(original: "Studio", project: project("🎨 Café"), select: false, callback: $0) }
        waitFor("renamed selection and history") {
            $0.project == "🎨 Café" && library?.sessions.filter { $0.project == "🎨 Café" }.count == 3
        }
        change(fails: true) { timer.saveProject(original: nil, project: project("🎨 Cafe\u{301}"), select: false, callback: $0) }
        change { timer.reorderProjects(names: ["🎨 Café", "Research"], callback: $0) }
        change { timer.saveProject(original: "🎨 Café", project: project("🎨 Café", archived: true), select: false, callback: $0) }
        waitFor("archive keeps history") {
            $0.project.isEmpty && library?.labels.first?.archived == true && library?.sessions.count == 3
        }
        var backup: String?
        timer.exportLibrary { backup = $0; precondition($1 == nil) }
        waitFor("archive export") { _ in backup != nil }
        change { timer.removeProject(name: "🎨 Café", destination: nil, callback: $0) }
        change { timer.removeProject(name: "Research", destination: "", callback: $0) }
        waitFor("permanent removal") { _ in library?.sessions.isEmpty == true && library?.labels.isEmpty == true }
        precondition(merge(backup!).hasPrefix("Imported 3"))
        waitFor("restored metadata") { _ in
            library?.labels.map(\.name) == ["🎨 Café", "Research"] && library?.labels.first?.favorite == true &&
                library?.labels.first?.colorIndex == 7 && library?.labels.first?.archived == true && library?.sessions.count == 3
        }
        precondition(merge(backup!).hasPrefix("Imported 0"))
        change { timer.saveProject(original: "🎨 Café", project: project("🎨 Café"), select: false, callback: $0) }
        waitFor("restore project") { _ in library?.labels.first?.archived == false }
        let edited = MacProject(name: "🎨 Café", colorIndex: 2, favorite: false, archived: false)
        change { timer.saveProject(original: edited.name, project: edited, select: false, callback: $0) }
        waitFor("change color and unpin") { _ in
            library?.labels.first?.colorIndex == 2 && library?.labels.first?.favorite == false
        }
        change { timer.removeProject(name: "🎨 Café", destination: "Research", callback: $0) }
        waitFor("move history") { _ in library?.sessions.filter { $0.project == "Research" }.count == 3 }
        change { timer.removeProject(name: "Research", destination: "", callback: $0) }
        waitFor("keep history") { _ in library?.sessions.filter { $0.project.isEmpty }.count == 3 }
    }

    private static func checkAlarms() throws {
        let bundle = Bundle(path: CommandLine.arguments[1])!
        for sound in AlarmSound.allCases {
            guard let name = sound.filename else { continue }
            guard let url = bundle.url(forResource: name, withExtension: nil) else {
                fatalError("Missing alarm: \(name)")
            }
            let audio = try AVAudioPlayer(contentsOf: url)
            precondition(audio.duration > 0 && audio.duration < 30, "Invalid notification sound: \(name)")
        }
        var options = AlarmOptions()
        precondition(options.sound(for: .longRest) == .marimba)
        options.longRest = nil
        options.rest = .silent
        precondition(options.sound(for: .longRest) == .silent)
        let quiet = options.content(for: .rest)!
        precondition(!quiet.title.isEmpty && quiet.sound == nil)
        options.banners = false
        precondition(options.content(for: .longRest) == nil)
        let audible = options.content(for: .focus)!
        precondition(audible.title.isEmpty && audible.sound != nil)
    }

    private static func checkStatistics() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        calendar.firstWeekday = 2
        let formatter = ISO8601DateFormatter()
        func entry(_ end: String, _ minutes: Int64, focus: Bool = true) -> MacEntry {
            MacEntry(timestamp: Int64(formatter.date(from: end)!.timeIntervalSince1970 * 1000),
                     minutes: minutes, interruptions: 0, project: "Studio", notes: "", focus: focus)
        }
        let now = formatter.date(from: "2025-03-10T12:00:00-07:00")!
        let stats = FocusStatistics(entries: [
            entry("2025-02-28T11:00:00-08:00", 30),
            entry("2025-03-09T03:15:00-07:00", 45), // 01:30–03:15, spring forward
            entry("2025-03-10T00:10:00-07:00", 25),
            entry("2025-03-10T01:00:00-07:00", 10, focus: false),
            entry("2025-03-11T12:00:00-07:00", 30)
        ], now: now, calendar: calendar)
        precondition(stats.total.minutes == 100 && stats.total.sessions == 3)
        precondition(stats.week.minutes == 25 && stats.month.minutes == 70)
        precondition(stats.streak == 2 && stats.longest == 2 && stats.projects["Studio"] == 100)
        precondition(stats.hours[1].minutes == 30 && stats.hours[2].minutes == 0 && stats.hours[3].minutes == 15)
        precondition(stats.hours[23].minutes == 15 && stats.hours[0].minutes == 10)
        precondition(stats.history(.days, offset: 0, count: 3).map(\.total.minutes) == [0, 45, 25])
        precondition(stats.history(.months, offset: 1, count: 1).first?.total.minutes == 30)
        precondition(stats.history(.years, offset: 0).last?.total.sessions == 3)
        precondition(stats.history(.weeks, offset: 0).last?.total.minutes == 25)

        // In Santiago, September 7 began at 01:00; September 6 began at 00:00.
        calendar.timeZone = TimeZone(identifier: "America/Santiago")!
        let sessions = [
            entry("2025-09-06T00:30:00-04:00", 20),
            entry("2025-09-07T01:30:00-03:00", 25),
            entry("2025-09-08T10:00:00-03:00", 30)
        ]
        let transition = formatter.date(from: "2025-09-07T12:00:00-03:00")!
        let overview = FocusStatistics(entries: sessions, now: transition, calendar: calendar)
        precondition(overview.history(.days, offset: 0, count: 2).map(\.total.minutes) == [20, 25])
        precondition(SessionSummary(entries: sessions, days: 2, now: transition, calendar: calendar).minutes == 45)
        let following = formatter.date(from: "2025-09-08T12:00:00-03:00")!
        let after = FocusStatistics(entries: sessions, now: following, calendar: calendar)
        precondition(after.longest == 3 && after.streak == 3)
        precondition(SessionSummary(entries: sessions, days: 7, now: following, calendar: calendar).streak == 3)
    }
}

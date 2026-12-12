// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import GoodtimeKit

private extension Calendar {
    // Some local days begin at 01:00. Calendar addition preserves that hour
    // even when the destination day or period begins at midnight.
    func shiftedStart(_ unit: Component, by value: Int, from date: Date) -> Date {
        let shifted = self.date(byAdding: unit, value: value, to: date)!
        return dateInterval(of: unit, for: shifted)!.start
    }
}

extension MacEntry {
    var date: Date { Date(timeIntervalSince1970: Double(timestamp) / 1000) }
}

enum HistoryPeriod: String, CaseIterable {
    case days = "Days", weeks = "Weeks", months = "Months", years = "Years"

    var unit: Calendar.Component {
        switch self {
        case .days: return .day
        case .weeks: return .weekOfYear
        case .months: return .month
        case .years: return .year
        }
    }
}

struct FocusTotal {
    var minutes = 0
    var sessions = 0

    mutating func add(_ other: Self) {
        minutes += other.minutes
        sessions += other.sessions
    }
}

struct ProductiveHour {
    var minutes = 0
    var weight = 0.0
}

struct FocusStatistics {
    let calendar: Calendar
    let today: Date
    private(set) var daily: [Date: FocusTotal] = [:]
    private(set) var projects: [String: Int] = [:]
    private(set) var hours = Array(repeating: ProductiveHour(), count: 24)
    private(set) var total = FocusTotal()
    private(set) var week = FocusTotal()
    private(set) var month = FocusTotal()
    private(set) var longest = 0
    private(set) var streak = 0
    private(set) var bestDay: Date?

    init(entries: [MacEntry], now: Date = Date(), calendar: Calendar = .current) {
        self.calendar = calendar
        today = calendar.startOfDay(for: now)
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: now)!.start
        let monthStart = calendar.dateInterval(of: .month, for: now)!.start
        for entry in entries where entry.focus && entry.date <= now {
            let day = calendar.startOfDay(for: entry.date)
            let value = FocusTotal(minutes: Int(entry.minutes), sessions: 1)
            daily[day, default: FocusTotal()].add(value)
            total.add(value)
            if day >= weekStart { week.add(value) }
            if day >= monthStart { month.add(value) }
            projects[entry.project, default: 0] += value.minutes
            // Like mobile, favor recent sessions and distribute credited minutes
            // backward from completion. Absolute offsets handle repeated DST hours.
            let age = max(0, Int(today.timeIntervalSince(entry.date) / 86_400))
            guard age < 365 else { continue }
            let weight = Double(365 - age) / 365
            var remaining = value.minutes
            var cursor = entry.date.addingTimeInterval(-Double(remaining) * 60)
            while remaining > 0 {
                let hour = calendar.component(.hour, from: cursor)
                let portion = min(remaining, 60 - calendar.component(.minute, from: cursor))
                hours[hour].minutes += portion
                hours[hour].weight += Double(portion) * weight
                remaining -= portion
                cursor = cursor.addingTimeInterval(Double(portion) * 60)
            }
        }
        var run = 0
        var previous: Date?
        for day in daily.keys.sorted() {
            let yesterday = calendar.shiftedStart(.day, by: -1, from: day)
            run = previous == yesterday ? run + 1 : 1
            longest = max(longest, run)
            previous = day
            if daily[day]!.minutes >= (bestDay.flatMap { daily[$0]?.minutes } ?? 0) { bestDay = day }
        }
        if previous == today || previous == calendar.shiftedStart(.day, by: -1, from: today) {
            streak = run
        }
    }

    func history(_ period: HistoryPeriod, offset: Int, count: Int = 9) -> [(date: Date, total: FocusTotal)] {
        let current = calendar.dateInterval(of: period.unit, for: today)!.start
        let starts = (0...count).map {
            calendar.shiftedStart(period.unit, by: $0 + 1 - count - offset, from: current)
        }
        var totals: [Date: FocusTotal] = [:]
        for (day, value) in daily where day >= starts[0] && day < starts[count] {
            let bucket = calendar.dateInterval(of: period.unit, for: day)!.start
            totals[bucket, default: FocusTotal()].add(value)
        }
        return starts.dropLast().map { ($0, totals[$0] ?? FocusTotal()) }
    }
}

struct SessionSummary {
    let sessions: [MacEntry]
    let minutes: Int
    let count: Int
    let activeDays: Int
    let streak: Int

    init(entries: [MacEntry], days: Int, now: Date = Date(), calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        let start = days == 0 ? Date.distantPast : calendar.shiftedStart(.day, by: 1 - days, from: today)
        sessions = entries.filter { $0.date >= start && $0.date <= now }
        let work = sessions.filter(\.focus)
        minutes = work.reduce(0) { $0 + Int($1.minutes) }
        count = work.count
        let dates = Set(entries.filter { $0.focus && $0.date <= now }.map { calendar.startOfDay(for: $0.date) })
        activeDays = dates.filter { $0 >= start }.count
        var cursor = dates.contains(today) ? today : calendar.shiftedStart(.day, by: -1, from: today)
        var length = 0
        while dates.contains(cursor) {
            length += 1
            cursor = calendar.shiftedStart(.day, by: -1, from: cursor)
        }
        streak = length
    }
}

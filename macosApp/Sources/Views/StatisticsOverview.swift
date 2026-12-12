// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

extension Int {
    var focusDuration: String {
        if self < 60 { return "\(self)m" }
        return self % 60 == 0 ? "\(self / 60)h" : "\(self / 60)h \(self % 60)m"
    }
}

struct StatisticsOverview: View {
    let stats: FocusStatistics
    @State private var countSessions = false
    @Environment(\.colorScheme) private var scheme

    private var mint: Color {
        scheme == .dark ? Color(red: 0.53, green: 0.86, blue: 0.74) : Color(red: 0.02, green: 0.42, blue: 0.34)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("Overview").font(.headline).foregroundStyle(mint)
                    Spacer()
                    Picker("Measure", selection: $countSessions) {
                        Text("Focus time").tag(false)
                        Text("Sessions").tag(true)
                    }.labelsHidden().frame(width: 128)
                }
                HStack(spacing: 0) {
                    total("Today", stats.daily[stats.today] ?? FocusTotal())
                    total("This week", stats.week)
                    total("This month", stats.month)
                    total("All time", stats.total)
                }
                Divider()
                HistoryChart(stats: stats, countSessions: countSessions, mint: mint)
                ProductiveHours(hours: stats.hours, mint: mint)
                Divider()
                Text("All-time highlights").font(.headline).foregroundStyle(mint)
                HStack(alignment: .top, spacing: 4) {
                    metric("Current streak", stats.streak == 1 ? "1 day" : "\(stats.streak) days")
                    metric("Longest streak", stats.longest == 1 ? "1 day" : "\(stats.longest) days")
                    metric("Active days", "\(stats.daily.count)")
                    metric("Avg. session", stats.total.sessions == 0 ? "—" : (stats.total.minutes / stats.total.sessions).focusDuration)
                    if let best = stats.bestDay {
                        metric("Best day", best.formatted(.dateTime.month(.abbreviated).day().year()))
                            .help((stats.daily[best]?.minutes ?? 0).focusDuration)
                    }
                }
                if !stats.projects.isEmpty {
                    Text("Focus by project").font(.headline).foregroundStyle(mint)
                    ForEach(stats.projects.keys.sorted {
                        let a = stats.projects[$0]!, b = stats.projects[$1]!
                        return a == b ? $0 < $1 : a > b
                    }, id: \.self) { name in
                        let minutes = stats.projects[name] ?? 0
                        HStack(spacing: 12) {
                            Text(name.isEmpty ? "No project" : name).lineLimit(1)
                                .frame(width: 156, alignment: .leading).help(name)
                            GeometryReader { geometry in
                                Capsule().fill(mint.opacity(0.12))
                                    .overlay(alignment: .leading) {
                                        Capsule().fill(mint)
                                            .frame(width: geometry.size.width * CGFloat(minutes) / CGFloat(max(1, stats.total.minutes)))
                                    }
                            }.frame(height: 7)
                            Text(minutes.focusDuration).monospacedDigit().frame(width: 96, alignment: .trailing)
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    private func total(_ title: String, _ value: FocusTotal) -> some View {
        VStack(spacing: 5) {
            Text(countSessions ? "\(value.sessions)" : value.minutes.focusDuration)
                .font(.system(size: 23, weight: .semibold, design: .rounded)).foregroundStyle(mint)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(title).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(spacing: 5) {
            Text(value).font(.headline)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}

private struct ProductiveHours: View {
    let hours: [ProductiveHour]
    let mint: Color
    @State private var hover: Int?

    var body: some View {
        let peak = hours.map(\.weight).max() ?? 0
        VStack(spacing: 12) {
            HStack {
                Text("Productive hours").font(.headline).foregroundStyle(mint)
                Spacer()
                if let hover {
                    Text(description(hover)).monospacedDigit()
                } else {
                    Text("Past year · recent focus weighted higher").foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 4) {
                ForEach(hours.indices, id: \.self) { hour in
                    let fraction = peak > 0 ? hours[hour].weight / peak : 0
                    VStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(mint.opacity(0.09 + 0.91 * fraction))
                            .frame(height: 25)
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(mint, lineWidth: hover == hour ? 2 : 0))
                        Text(hour.isMultiple(of: 3) ? "\(hour)" : " ")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { hover = hour } else if hover == hour { hover = nil }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(description(hour))
                }
            }
        }
    }

    private func description(_ hour: Int) -> String {
        String(format: "%02d:00 – %02d:00", hour, (hour + 1) % 24) + " · " + hours[hour].minutes.focusDuration
    }
}

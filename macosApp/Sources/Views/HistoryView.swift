// SPDX-License-Identifier: GPL-3.0-or-later
import GoodtimeKit
import SwiftUI
import UniformTypeIdentifiers

struct HistoryView: View {
    @ObservedObject var model: TimerModel
    @State private var message = ""
    @State private var busy = false
    @State private var project: String?

    var body: some View {
        VStack(spacing: 0) {
            if let library = model.library {
                HStack {
                    Picker("Statistics", selection: $model.showingTimeline) {
                        Text("Overview").tag(false)
                        Text("Timeline").tag(true)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 230)
                    Spacer()
                    Picker("Project", selection: $project) {
                        Text("All projects").tag(String?.none)
                        Text("No project").tag(String?.some(""))
                        ForEach(library.labels, id: \.name) { label in
                            Text(label.archived ? "\(label.name) (Archived)" : label.name).tag(Optional(label.name))
                        }
                    }.labelsHidden().frame(width: 185)
                        .onChange(of: library.labels.map(\.name)) { names in
                            if let project, !project.isEmpty, !names.contains(project) { self.project = nil }
                        }
                }.padding(.horizontal, 24).padding(.vertical, 14)
                Divider()
                SessionList(library: library, day: model.state?.dateLabel ?? "",
                            project: project, timeline: model.showingTimeline).equatable()
            } else {
                ProgressView("Loading statistics…")
            }
        }
        .frame(minWidth: 690, maxWidth: .infinity, minHeight: 460, maxHeight: .infinity)
        .toolbar {
            Button(action: importData) { Label("Import", systemImage: "square.and.arrow.down") }
                .disabled(busy || model.library == nil || model.state?.idle != true)
                .help("Merge a Goodtime JSON archive while the timer is idle")
            Button(action: exportData) { Label("Export", systemImage: "square.and.arrow.up") }
                .disabled(busy || model.library == nil)
                .help("Export all projects, profiles and sessions")
        }
        .alert("Goodtime archive", isPresented: Binding(get: { !message.isEmpty }, set: { _ in message = "" })) {
            Button("OK") {}
        } message: { Text(message) }
    }

    private func exportData() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Goodtime.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        busy = true
        model.exportLibrary { json, error in
            Task { @MainActor in
                defer { busy = false }
                guard let json else {
                    message = error ?? "Could not export archive."
                    return
                }
                do {
                    try await Task.detached(priority: .utility) {
                        try json.write(to: url, atomically: true, encoding: .utf8)
                    }.value
                } catch { message = error.localizedDescription }
            }
        }
    }

    private func importData() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = "Merge projects, profiles and sessions. Existing records will be kept."
        panel.prompt = "Merge"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        busy = true
        Task { @MainActor in
            do {
                let json = try await Task.detached(priority: .utility) {
                    try String(contentsOf: url, encoding: .utf8)
                }.value
                guard model.state?.idle == true else {
                    busy = false
                    message = "Reset the timer before importing."
                    return
                }
                model.importLibrary(json) { result in
                    busy = false
                    message = result
                }
            } catch {
                busy = false
                message = error.localizedDescription
            }
        }
    }
}

private struct SessionList: View, Equatable {
    let library: MacLibrary
    let day: String
    let project: String?
    let timeline: Bool
    @State private var days = 30
    @State private var showBreaks = true

    // A countdown tick doesn't change the history. Recalculate on a new
    // library snapshot or local day, and when the user changes a filter.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.library === rhs.library && lhs.day == rhs.day &&
            lhs.project == rhs.project && lhs.timeline == rhs.timeline
    }

    var body: some View {
        let entries = library.sessions.filter { project == nil || $0.project == project }
        if timeline {
            timelineView(entries)
        } else {
            StatisticsOverview(stats: FocusStatistics(entries: entries))
        }
    }

    private func timelineView(_ entries: [MacEntry]) -> some View {
        let summary = SessionSummary(entries: entries, days: days)
        let rows = summary.sessions.filter { showBreaks || $0.focus }
        return VStack(spacing: 16) {
            HStack {
                Picker("Period", selection: $days) {
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                    Text("All time").tag(0)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                Toggle("Show breaks", isOn: $showBreaks)
            }
            HStack(spacing: 0) {
                metric("Focus minutes", summary.minutes)
                metric("Focus sessions", summary.count)
                metric("Avg. minutes", summary.count == 0 ? 0 : summary.minutes / summary.count)
                metric("Active days", summary.activeDays)
                metric("Current streak", summary.streak)
                    .help("Consecutive focus days through today or yesterday, across all dates for this project.")
            }
            .padding(.vertical, 14)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
            if rows.isEmpty {
                Spacer()
                Label("No sessions for this selection", systemImage: "calendar")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                List {
                    ForEach(rows.indices, id: \.self) { index in
                        let row = rows[index]
                        HStack {
                            Image(systemName: row.focus ? "scope" : "cup.and.saucer.fill")
                                .foregroundStyle(row.focus ? Color.teal : .indigo)
                                .frame(width: 22)
                            Text(row.focus ? "Focus" : "Break").frame(width: 55, alignment: .leading)
                            Text(row.project.isEmpty ? "No project" : row.project).lineLimit(1)
                            Spacer()
                            Text(row.date.formatted(date: .abbreviated, time: .shortened))
                                .foregroundStyle(.secondary)
                            Text("\(row.minutes) min").monospacedDigit().frame(width: 80, alignment: .trailing)
                        }
                        .padding(.vertical, 5)
                        .help(row.notes)
                    }
                }.listStyle(.inset)
            }
        }.padding(20)
    }

    private func metric(_ label: String, _ value: Int) -> some View {
        VStack(spacing: 4) {
            Text("\(value)").font(.title2.bold()).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later
import GoodtimeKit
import SwiftUI

struct TimerPanel: View {
    @ObservedObject var model: TimerModel
    var compact = false
    @Environment(\.openWindow) private var openWindow
    @State private var addingProject = false
    @State private var projectName = ""

    var body: some View {
        VStack(spacing: compact ? 16 : 22) {
            HStack(spacing: 14) {
                HStack(spacing: 6) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 28, height: 28)
                        .accessibilityHidden(true)
                    Text("Goodtime").font(.headline)
                }
                Spacer()
                Button {
                    openWindow(id: "history")
                    NSApp.activate(ignoringOtherApps: true)
                } label: { Label("Statistics", systemImage: "chart.bar.xaxis") }
                .help("Statistics (⌘Y)")
                Button(action: model.toggleMini) {
                    Label(model.miniVisible ? "Hide floating timer" : "Show floating timer",
                          systemImage: model.miniVisible ? "pip.exit" : "pip.enter")
                }
                .help(model.miniVisible ? "Hide floating timer" : "Show floating timer")
                SettingsButton()
            }
            .buttonStyle(.plain)
            .font(.title3)
            .labelStyle(.iconOnly)
            .padding(.top, compact ? 0 : 12)

            if let failure = model.failure {
                Text("Couldn’t load Goodtime").font(.headline)
                Text(failure).textSelection(.enabled)
            } else if let state = model.state {
                HStack {
                    Menu {
                        Button("No project") { model.selectProject("") }
                        ForEach(model.library?.projects ?? [], id: \.self) { name in
                            Button(name) { model.selectProject(name) }
                        }
                        if !compact {
                            Divider()
                            Button("New project…") { projectName = ""; addingProject = true }
                        }
                    } label: {
                        Label(state.project.isEmpty ? "No project" : state.project, systemImage: "tag")
                            .lineLimit(1)
                    }
                    .help("Project label")
                    Menu {
                        ForEach(model.library?.profiles ?? [], id: \.title) { profile in
                            Button(profile.title) { model.apply(profile) }
                        }
                    } label: {
                        Label(compact ? "\(state.workMinutes)/\(state.breakMinutes)" : state.profile.title,
                              systemImage: "timer").lineLimit(1)
                    }
                    .help("\(state.profile.title) — Focus / break minutes. Create profiles in Settings.")
                }
                .disabled(!state.idle)
                .alert("New project", isPresented: $addingProject) {
                    TextField("Project label", text: $projectName)
                    Button("Cancel", role: .cancel) {}
                    Button("Create") { model.selectProject(trimmedName) }
                        .disabled(!validName || !state.idle)
                } message: { Text("Use a unique label of up to 32 characters.") }
                TimerDial(state: state)
                    .frame(width: compact ? 176 : 250, height: compact ? 176 : 250)
                HStack(spacing: 12) {
                    Button(action: model.toggle) {
                        Label(state.action, systemImage: state.running ? "pause.fill" : "play.fill")
                            .font(.headline)
                            .frame(width: compact ? 138 : 158, height: 38)
                            .background(state.tint, in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .keyboardShortcut(.space, modifiers: [])
                    Button(action: model.reset) {
                        Image(systemName: "arrow.counterclockwise")
                            .frame(width: 38, height: 38)
                            .background(.primary.opacity(0.07), in: Circle())
                    }
                    .accessibilityLabel("Reset")
                    .help("Reset")
                    .disabled(state.idle)
                }
                .buttonStyle(.plain)
                if compact {
                    Text("\(state.week.last?.intValue ?? 0) min focused today").foregroundStyle(.secondary)
                } else {
                    Button {
                        model.showingTimeline = false
                        openWindow(id: "history")
                    } label: {
                        VStack(spacing: 12) {
                            FocusChart(minutes: state.week.map(\.intValue))
                        }
                        .padding(16)
                        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .help("Open statistics overview")
                }
            } else {
                ProgressView("Loading timer…")
            }
        }
        .padding(compact ? 18 : 24)
        .frame(width: compact ? 286 : 420)
    }

    private var trimmedName: String { projectName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var validName: Bool {
        let name = trimmedName
        return (1...32).contains(name.utf16.count) && name.rangeOfCharacter(from: .controlCharacters) == nil
            && !["PRODUCTIVITY_DEFAULT_LABEL", "PRODUCTIVITY_OTHERS_LABEL", "No project"].contains(name)
            && model.library?.projects.contains(name) == false
    }
}

extension MacSnapshot {
    var tint: Color { focus ? Color(red: 0.02, green: 0.47, blue: 0.39) : .indigo }
}

private struct TimerDial: View {
    let state: MacSnapshot
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size.width
            let color = scheme == .dark ? (state.focus ? Color.mint : .cyan) : state.tint
            ZStack {
                Circle().strokeBorder(color.opacity(0.12), lineWidth: 8)
                Circle().inset(by: 4)
                    .trim(from: 0, to: state.remaining)
                    .stroke(color.gradient, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                ForEach(0..<60, id: \.self) { tick in
                    Capsule().fill(color.opacity(tick % 5 == 0 ? 0.65 : 0.22))
                        .frame(width: 1.5, height: tick % 5 == 0 ? 7 : 3)
                        .offset(y: 18 - size / 2)
                        .rotationEffect(.degrees(Double(tick) * 6))
                }
                VStack(spacing: 5) {
                    Label(state.phase, systemImage: state.focus ? "scope" : "cup.and.saucer.fill")
                        .font(.system(size: size * 0.065, weight: .semibold))
                        .foregroundStyle(color)
                    Text(state.display)
                        .font(.system(size: size * 0.22, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.78)
                        .frame(width: size * 0.76)
                    Text(state.finished ? "Complete" : state.paused ? "Paused" : state.running ? "In progress" : "Ready")
                        .foregroundStyle(.secondary)
                        .font(.system(size: size * 0.058))
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

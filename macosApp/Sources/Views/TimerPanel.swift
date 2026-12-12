// SPDX-License-Identifier: GPL-3.0-or-later
import GoodtimeKit
import SwiftUI

struct TimerPanel: View {
    @ObservedObject var model: TimerModel
    var compact = false
    @Environment(\.openWindow) private var openWindow
    @State private var addingProject = false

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
                    projectMenu(state)
                    Menu {
                        ForEach(model.library?.profiles ?? [], id: \.title) { profile in
                            Button(profile.minutesTitle) { model.apply(profile) }
                        }
                    } label: {
                        Label(compact ? "\(state.workMinutes)/\(state.breakMinutes)" :
                                "Focus \(state.profile.focus)m · Rest \(state.profile.rest)m",
                              systemImage: "timer").lineLimit(1)
                    }
                    .help("\(state.profile.minutesTitle). Create profiles in Settings.")
                    .disabled(!state.idle)
                }
                .sheet(isPresented: $addingProject) { ProjectEditor(model: model, select: true) }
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

    private func projectMenu(_ state: MacSnapshot) -> some View {
        let active = model.library?.labels.filter { !$0.archived } ?? []
        let current = active.first { $0.name == state.project }
        return Menu {
            Group {
                Button { model.selectProject("") } label: {
                    Label {
                        Text("No project")
                    } icon: {
                        Image(nsImage: ProjectDot.image(.gray, selected: state.project.isEmpty))
                    }
                }
                ForEach([true, false], id: \.self) { pinned in
                    let items = active.filter { $0.favorite == pinned }
                    if !items.isEmpty {
                        Section(pinned ? "Favorites" : "Projects") {
                            ForEach(items, id: \.name) { project in
                                Button { model.selectProject(project.name) } label: {
                                    Label {
                                        Text(project.name)
                                    } icon: {
                                        Image(nsImage: ProjectDot.image(project.tint,
                                                                        selected: state.project == project.name))
                                    }
                                }
                            }
                        }
                    }
                }
            }.disabled(!state.idle)
            Divider()
            if !compact {
                Button("New Project…") { addingProject = true }.disabled(!state.idle || model.library == nil)
            }
            Button("Manage Projects…") {
                openWindow(id: "projects")
                NSApp.activate(ignoringOtherApps: true)
            }
        } label: {
            Label {
                Text(state.project.isEmpty ? "No project" : state.project).lineLimit(1)
            } icon: {
                Image(nsImage: ProjectDot.image(current?.tint ?? .gray, selected: false))
            }
        }.help("Manage projects (⌘L)")
    }
}

/// NSMenu paints template symbols in the label color and drops foregroundStyle,
/// so project rows use pre-drawn colored dots instead of tinted SF Symbols.
private enum ProjectDot {
    static func image(_ color: Color, selected: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
            NSColor(color).setFill()
            NSBezierPath(ovalIn: NSRect(x: 2.5, y: 2.5, width: 11, height: 11)).fill()
            if selected {
                let check = NSBezierPath()
                check.move(to: NSPoint(x: 5.4, y: 8.0))
                check.line(to: NSPoint(x: 7.2, y: 6.2))
                check.line(to: NSPoint(x: 10.6, y: 9.9))
                check.lineWidth = 1.5
                check.lineCapStyle = .round
                check.lineJoinStyle = .round
                NSColor.white.setStroke()
                check.stroke()
            }
            return true
        }
        image.isTemplate = false
        return image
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

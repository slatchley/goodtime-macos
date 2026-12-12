// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

final class FloatingTimer: NSPanel {
    init(model: TimerModel) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 230, height: 56),
                   styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
                   backing: .buffered, defer: false)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentView = NSHostingView(rootView: MiniControls(model: model).ignoresSafeArea())
        center()
        setFrameAutosaveName("GoodtimeFloatingTimer")
    }
}

private struct MiniControls: View {
    @ObservedObject var model: TimerModel

    var body: some View {
        HStack(spacing: 14) {
            if let state = model.state, model.failure == nil {
                VStack(alignment: .leading, spacing: 1) {
                    Text(state.finished ? "\(state.phase) complete" : state.phase)
                        .font(.caption).foregroundStyle(.secondary)
                    Text(state.display).font(.system(size: 22, weight: .medium, design: .rounded))
                        .monospacedDigit()
                }
                Spacer()
                Button(action: model.toggle) {
                    Image(systemName: state.running ? "pause.fill" : "play.fill")
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(state.tint, in: Circle())
                }
                .help(state.action).accessibilityLabel(state.action)
                Button(action: model.reset) { Image(systemName: "arrow.counterclockwise") }
                    .disabled(state.idle).help("Reset").accessibilityLabel("Reset")
            } else {
                Text(model.failure == nil ? "Loading…" : "Timer unavailable")
                Spacer()
            }
            Button(action: model.toggleMini) { Image(systemName: "xmark") }
                .help("Hide floating timer").accessibilityLabel("Hide floating timer")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .frame(width: 230, height: 56)
    }
}

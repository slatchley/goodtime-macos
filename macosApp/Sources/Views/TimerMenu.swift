// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct TimerMenu: View {
    @ObservedObject var model: TimerModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            TimerPanel(model: model, compact: true)
            Divider()
            HStack {
                Button("Show Goodtime") {
                    openWindow(id: "timer")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }.fixedSize()
    }
}

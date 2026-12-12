// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// NSMenu paints template symbols in the label color and drops foregroundStyle,
/// so every project marker — timer dropdown, manage list, editor preview — uses
/// this pre-drawn colored dot instead of tinted SF Symbols.
enum ProjectDot {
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

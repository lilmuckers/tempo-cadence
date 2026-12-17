#if os(macOS)
import AppKit
import SwiftUI
import TempoCore

/// The menu bar glyph: Snare the drum, one-colour, 20×18 with a 1.4 pt outline like Cadence's
/// googly page. Its face follows how many urgent tasks are left today.
///
/// - worried (3+ urgent): tilted, eyes down, a wobbly mouth
/// - calm (1–2): eyes up, a small smile
/// - grin (none): happy `^ ^` eyes and an open mouth
///
/// The full-colour artwork is `Design/AppIcon.svg`; this is drawn in code so it stays a crisp
/// template image that takes the menu bar's colour.
enum SnareIcon {
    static let size = NSSize(width: 20, height: 18)

    static func image(_ mood: SnareMood) -> NSImage {
        // Flipped, so the coordinates read like an SVG's (y grows downwards).
        let img = NSImage(size: size, flipped: true) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            if mood == .worried {
                // Tilted, like Cadence's page when it's anxious.
                let t = NSAffineTransform()
                t.translateX(by: 10, yBy: 9.5)
                t.rotate(byDegrees: 5)
                t.translateX(by: -10, yBy: -9.5)
                t.concat()
            }
            drum()
            switch mood {
            case .worried:
                eyes(pupilDX: -0.4, pupilDY: 0.6)
                let mouth = NSBezierPath()
                mouth.move(to: NSPoint(x: 8.1, y: 13.7))
                mouth.curve(to: NSPoint(x: 10, y: 13.7), controlPoint1: NSPoint(x: 8.7, y: 13.1), controlPoint2: NSPoint(x: 9.4, y: 13.1))
                mouth.curve(to: NSPoint(x: 11.9, y: 13.7), controlPoint1: NSPoint(x: 10.6, y: 14.3), controlPoint2: NSPoint(x: 11.3, y: 14.3))
                stroke(mouth, width: 1.1)
            case .calm:
                eyes(pupilDX: 0.4, pupilDY: -0.3)
                let mouth = NSBezierPath()
                mouth.move(to: NSPoint(x: 8.7, y: 13.2))
                mouth.curve(to: NSPoint(x: 11.3, y: 13.2), controlPoint1: NSPoint(x: 9.6, y: 13.9), controlPoint2: NSPoint(x: 10.4, y: 13.9))
                stroke(mouth, width: 1.1)
            case .grin:
                for x in [5.0, 11.0] {
                    let eye = NSBezierPath()
                    eye.move(to: NSPoint(x: x, y: 10.4))
                    eye.curve(to: NSPoint(x: x + 4, y: 10.4), controlPoint1: NSPoint(x: x + 1.3, y: 8.8), controlPoint2: NSPoint(x: x + 2.7, y: 8.8))
                    stroke(eye, width: 1.2)
                }
                let mouth = NSBezierPath()
                mouth.move(to: NSPoint(x: 8, y: 12.3))
                mouth.line(to: NSPoint(x: 12, y: 12.3))
                mouth.curve(to: NSPoint(x: 10, y: 15), controlPoint1: NSPoint(x: 12, y: 14.1), controlPoint2: NSPoint(x: 11.1, y: 15))
                mouth.curve(to: NSPoint(x: 8, y: 12.3), controlPoint1: NSPoint(x: 8.9, y: 15), controlPoint2: NSPoint(x: 8, y: 14.1))
                mouth.close()
                mouth.fill()
            }
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = switch mood {
        case .worried: "Several urgent tasks"
        case .calm: "A few urgent tasks"
        case .grin: "Nothing urgent"
        }
        return img
    }

    /// The top head and the shell: sides down to a curved bottom rim.
    private static func drum() {
        let head = NSBezierPath(ovalIn: NSRect(x: 2, y: 2.6, width: 16, height: 4.8))
        head.lineWidth = 1.4
        head.stroke()
        let shell = NSBezierPath()
        shell.lineWidth = 1.4
        shell.lineJoinStyle = .round
        shell.move(to: NSPoint(x: 2, y: 5))
        shell.line(to: NSPoint(x: 2, y: 14.4))
        // The bottom rim: the lower half of an 8×2.4 ellipse centred at (10, 14.4), as two
        // quarter-ellipse cubics.
        let k = 0.5523
        shell.curve(to: NSPoint(x: 10, y: 16.8), controlPoint1: NSPoint(x: 2, y: 14.4 + 2.4 * k), controlPoint2: NSPoint(x: 10 - 8 * k, y: 16.8))
        shell.curve(to: NSPoint(x: 18, y: 14.4), controlPoint1: NSPoint(x: 10 + 8 * k, y: 16.8), controlPoint2: NSPoint(x: 18, y: 14.4 + 2.4 * k))
        shell.line(to: NSPoint(x: 18, y: 5))
        shell.stroke()
    }

    /// Two ring eyes with pupils nudged to look somewhere.
    private static func eyes(pupilDX: CGFloat, pupilDY: CGFloat) {
        for cx in [7.0, 13.0] {
            let ring = NSBezierPath(ovalIn: NSRect(x: cx - 2.1, y: 9.9 - 2.1, width: 4.2, height: 4.2))
            ring.lineWidth = 1.1
            ring.stroke()
            NSBezierPath(ovalIn: NSRect(x: cx + pupilDX - 1, y: 9.9 + pupilDY - 1, width: 2, height: 2)).fill()
        }
    }

    private static func stroke(_ path: NSBezierPath, width: CGFloat) {
        path.lineWidth = width
        path.lineCapStyle = .round
        path.stroke()
    }
}

/// The menu bar item: Snare plus the number of urgent tasks left today (hidden at zero).
struct MenuBarLabel: View {
    var lists: TaskLists

    var body: some View {
        let count = lists.urgentCount
        HStack(spacing: 3) {
            Image(nsImage: SnareIcon.image(lists.mood))
            if count > 0 { Text("\(count)").monospacedDigit() }
        }
    }
}
#endif

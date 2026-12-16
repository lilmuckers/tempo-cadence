import SwiftUI
import TempoCore

/// Snare, the drum: Tempo's face. Placeholder glyphs until the real one-colour artwork and the
/// tick-off animations exist.
struct SnareGlyph: View {
    var mood: SnareMood

    var body: some View {
        Image(systemName: symbol)
            .accessibilityLabel(label)
    }

    private var symbol: String {
        switch mood {
        case .worried: "exclamationmark.circle"
        case .calm: "circle.circle"
        case .grin: "checkmark.circle"
        }
    }

    private var label: String {
        switch mood {
        case .worried: "Several urgent tasks"
        case .calm: "A few urgent tasks"
        case .grin: "Nothing urgent"
        }
    }
}

#if os(macOS)
/// The menu bar item: Snare plus the number of urgent tasks left today (hidden at zero).
struct MenuBarLabel: View {
    var lists: TaskLists

    var body: some View {
        let count = lists.urgentCount
        HStack(spacing: 3) {
            SnareGlyph(mood: lists.mood)
            if count > 0 { Text("\(count)").monospacedDigit() }
        }
    }
}
#endif

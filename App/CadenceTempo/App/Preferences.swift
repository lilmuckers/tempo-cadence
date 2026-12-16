import Foundation
import Observation

/// Per-device preferences (UserDefaults). Data that should sync lives in the store instead.
@MainActor
@Observable
final class Preferences {
    static let shared = Preferences()

    private let defaults = UserDefaults.standard

    #if os(macOS)
    /// The global Quick Add shortcut; nil turns it off.
    var quickAddHotKey: HotKeySpec? {
        didSet {
            defaults.set(quickAddHotKey.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: "quickAddHotKey")
            GlobalHotKey.shared.register(quickAddHotKey)
        }
    }
    #endif

    /// Offer the Today list on the first unlock of the day.
    var proposeTodayOnUnlock: Bool {
        didSet { defaults.set(proposeTodayOnUnlock, forKey: "proposeTodayOnUnlock") }
    }

    /// The day the Today proposal was last shown automatically, so it appears once a day.
    var todayPromptShown: String? {
        didSet { defaults.set(todayPromptShown, forKey: "todayPromptShown") }
    }

    private init() {
        #if os(macOS)
        if let data = defaults.data(forKey: "quickAddHotKey") {
            // Empty data = turned off; missing = never set (use the default).
            quickAddHotKey = data.isEmpty ? nil : try? JSONDecoder().decode(HotKeySpec.self, from: data)
        } else {
            quickAddHotKey = .defaultQuickAdd
        }
        #endif
        proposeTodayOnUnlock = defaults.object(forKey: "proposeTodayOnUnlock") as? Bool ?? true
        todayPromptShown = defaults.string(forKey: "todayPromptShown")
    }
}

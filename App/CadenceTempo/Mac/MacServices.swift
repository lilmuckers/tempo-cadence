#if os(macOS)
import AppKit
import SwiftUI
import TempoCore

/// Mac-only plumbing around the model: the Quick Add hotkey and panel, and the Start the day
/// window on the first unlock of the day.
@MainActor
final class MacServices {
    static let shared = MacServices()

    private var model: AppModel?
    private var quickAddPanel: NSPanel?
    private var startDayWindow: NSWindow?
    private var unlockObserver: NSObjectProtocol?

    func start(model: AppModel) {
        guard self.model == nil else { return }
        self.model = model

        GlobalHotKey.shared.action = { [weak self] in self?.toggleQuickAdd() }
        GlobalHotKey.shared.register(Preferences.shared.quickAddHotKey)

        unlockObserver = DistributedNotificationCenter.default().addObserver(
            forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { MacServices.shared.maybeProposeToday() }
        }
        // Launching (e.g. at login) counts as the first unlock. Give the store a moment to load.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            self.maybeProposeToday()
        }
    }

    // MARK: Quick Add

    func toggleQuickAdd() {
        if let panel = quickAddPanel, panel.isVisible {
            panel.orderOut(nil)
        } else {
            showQuickAdd()
        }
    }

    func showQuickAdd() {
        guard let model else { return }
        let panel = quickAddPanel ?? makePanel()
        quickAddPanel = panel
        // A fresh field every time.
        panel.contentView = NSHostingView(rootView: QuickAddField(onDone: { [weak panel] in panel?.orderOut(nil) })
            .environment(model)
            .frame(width: 560))
        panel.setContentSize(panel.contentView!.fittingSize)
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameTopLeftPoint(NSPoint(x: f.midX - panel.frame.width / 2, y: f.maxY - f.height * 0.22))
        }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = KeyablePanel(contentRect: .zero, styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                                 backing: .buffered, defer: true)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = true
        panel.isReleasedWhenClosed = false
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        return panel
    }

    // MARK: Start the day

    /// Shows the Today proposal once a day, if the day hasn't been started yet.
    func maybeProposeToday() {
        guard let model, Preferences.shared.proposeTodayOnUnlock, !model.lists.hasStartedToday else { return }
        let today = DayDate(Date()).stringValue
        guard Preferences.shared.todayPromptShown != today else { return }
        Preferences.shared.todayPromptShown = today
        showStartDay()
    }

    func showStartDay() {
        guard let model else { return }
        let window = startDayWindow ?? {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 420),
                             styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: true)
            w.title = "Start the day"
            w.isReleasedWhenClosed = false
            return w
        }()
        startDayWindow = window
        window.contentView = NSHostingView(rootView: StartDayView(onDone: { [weak window] in window?.close() }).environment(model))
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}

/// A non-activating panel that can still take typing.
private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
#endif

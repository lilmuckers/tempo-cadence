import SwiftUI
import TempoCore

@main
struct CadenceTempoApp: App {
    @State private var model: AppModel

    init() {
        let model = AppModel.live()
        _model = State(initialValue: model)
        #if os(macOS)
        // After launch finishes, so the app's event target and windows exist.
        DispatchQueue.main.async { MacServices.shared.start(model: model) }
        #endif
    }

    var body: some Scene {
        #if os(macOS)
        MenuBarExtra {
            MenuBarView()
                .environment(model)
        } label: {
            MenuBarLabel(lists: model.lists)
        }
        .menuBarExtraStyle(.window)

        Window("Cadence Tempo", id: MainWindow.id) {
            MainWindow()
                .environment(model)
                .frame(minWidth: 760, minHeight: 460)
        }
        .defaultSize(width: 980, height: 620)
        .keyboardShortcut("o", modifiers: .command)

        Settings {
            SettingsView()
                .environment(model)
        }
        #else
        WindowGroup {
            MainWindow()
                .environment(model)
        }
        #endif
    }
}

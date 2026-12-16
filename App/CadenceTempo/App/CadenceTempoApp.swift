import SwiftUI
import TempoCore

@main
struct CadenceTempoApp: App {
    @State private var model = AppModel.live()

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
        #else
        WindowGroup {
            MainWindow()
                .environment(model)
        }
        #endif
    }
}

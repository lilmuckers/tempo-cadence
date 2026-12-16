#if os(macOS)
import AppKit
import SwiftUI
import TempoMCP

struct SettingsView: View {
    @State private var prefs = Preferences.shared

    var body: some View {
        Form {
            Section("Quick Add") {
                LabeledContent("Shortcut") {
                    ShortcutRecorder(spec: $prefs.quickAddHotKey)
                }
                if let failure = GlobalHotKey.shared.failure {
                    Text(failure).font(.caption).foregroundStyle(.red)
                }
            }
            Section("Today") {
                Toggle("Propose today's list on the first unlock of the day", isOn: $prefs.proposeTodayOnUnlock)
            }
            Section("AI assistants") {
                LabeledContent("MCP command") {
                    HStack {
                        Text(helperPath).font(.caption.monospaced()).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
                        Button("Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(helperPath, forType: .string)
                        }
                    }
                }
                Text("Add this command to your assistant's MCP servers (stdio). Tempo serves it while running, and the helper starts Tempo if it isn't.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
    }

    /// The helper inside this app bundle.
    private var helperPath: String {
        Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/tempo-mcp").path
    }
}
#endif

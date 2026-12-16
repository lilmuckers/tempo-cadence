// tempo-mcp: Tempo's MCP server for AI assistants and for Cadence and Reprise, over stdio.
// A thin relay to Cadence Tempo.app's Unix socket; the tools live in the app.
//
//   tempo-mcp               relay, launching Tempo in the background if it isn't running
//   tempo-mcp --no-launch   relay, but fail instead of launching Tempo (for peer apps)
//   tempo-mcp --standalone [--db PATH]
//                           serve straight from Tempo's database, without the app (development)

import FiftyPIFSKit
import Foundation
import TempoCore
import TempoMCP

let argv = Array(CommandLine.arguments.dropFirst())
let args = Set(argv)

if args.contains("--help") || args.contains("-h") {
    print("usage: tempo-mcp [--no-launch | --standalone [--db PATH]]")
    exit(0)
}

if args.contains("--standalone") {
    do {
        let url = argv.firstIndex(of: "--db").flatMap { argv.indices.contains($0 + 1) ? URL(fileURLWithPath: argv[$0 + 1]) : nil }
        let store = try TaskStore(url: url ?? TaskStore.defaultURL)
        exit(MCPStdioServer.run(backend: TempoMCPBackend(store: store)))
    } catch {
        FileHandle.standardError.write(Data("tempo-mcp: can't open Tempo's database: \(error.localizedDescription)\n".utf8))
        exit(1)
    }
}

/// Cadence Tempo.app containing this helper (Contents/MacOS/tempo-mcp), if any.
let appBundle: URL? = {
    let exe = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
    let app = exe.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return app.pathExtension == "app" ? app : nil
}()

let launch: MCPStdioRelay.Launch? = args.contains("--no-launch")
    ? nil
    : appBundle.map { .app($0) } ?? .bundleID(TempoMCPEndpoint.bundleID)

exit(MCPStdioRelay(name: "tempo-mcp", socketPath: TempoMCPEndpoint.socketPath, launch: launch).run())

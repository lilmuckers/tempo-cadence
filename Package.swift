// swift-tools-version: 6.0
import PackageDescription

// Cadence Tempo's shared code. The SwiftUI app (App/CadenceTempo.xcodeproj) depends on these
// libraries; `swift test` runs everything here without Xcode.
//
// FiftyPIFSKit has no Tempo knowledge and no dependencies: it is meant to be lifted into a package
// shared with Cadence and Cadence Reprise (see docs/ARCHITECTURE.md).
let package = Package(
    name: "CadenceTempo",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "FiftyPIFSKit", targets: ["FiftyPIFSKit"]),
        .library(name: "TempoCore", targets: ["TempoCore"]),
        .library(name: "TempoMCP", targets: ["TempoMCP"]),
        .executable(name: "tempo-mcp", targets: ["tempo-mcp"]),
    ],
    targets: [
        // Shared with Cadence and Cadence Reprise (to be extracted): MCP plumbing now, the ledger next.
        .target(name: "FiftyPIFSKit", exclude: ["README.md"]),
        // Tasks, lists, where they came from, and the store.
        .target(name: "TempoCore"),
        // Tempo's MCP tools: FiftyPIFSKit backend over TempoCore.
        .target(name: "TempoMCP", dependencies: ["FiftyPIFSKit", "TempoCore"]),
        // stdio relay for AI assistants: forwards to Cadence Tempo.app's socket.
        .executableTarget(name: "tempo-mcp", dependencies: ["FiftyPIFSKit", "TempoMCP"]),

        .testTarget(name: "FiftyPIFSKitTests", dependencies: ["FiftyPIFSKit"]),
        .testTarget(name: "TempoCoreTests", dependencies: ["TempoCore"]),
        .testTarget(name: "TempoMCPTests", dependencies: ["TempoMCP", "FiftyPIFSKit", "TempoCore"]),
    ]
)

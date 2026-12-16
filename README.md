# Cadence Tempo

A native to-do app for macOS (menu bar) and, later, iPhone. Tempo turns Cadence's calendar items
and Cadence Reprise's meeting actions into one prioritised list, and works fully on its own.
AI tools reach it through `tempo-mcp`.

> Status: base framework. Data model, SQLite store, priority scoring, Quick Add parsing,
> recurrence, MCP server and a first menu bar / main window are in; see
> [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for what's next.

## Layout

| Path | What |
|---|---|
| `Sources/FiftyPIFSKit` | Shared with Cadence and Reprise: MCP plumbing, `fiftypifs://` links, (later) the ledger |
| `Sources/TempoCore` | Tasks, areas, suggestions, SQLite store, scoring, Quick Add parser, recurrence, lists |
| `Sources/TempoMCP` | Tempo's MCP tools over `TempoCore` |
| `Sources/tempo-mcp` | stdio helper: relays assistants to the running app's Unix socket |
| `App/` | SwiftUI app (`CadenceTempo.xcodeproj`, one macOS + iOS target) |
| `Tests/` | `swift test` suites |

## Build

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift test
open App/CadenceTempo.xcodeproj
```

For signing, copy `App/Config/Local.xcconfig.example` to `App/Config/Local.xcconfig` and set your team.

## Using it from an AI assistant

Build the helper and point your MCP client at it:

```bash
swift build -c release --product tempo-mcp
```

```json
{ "mcpServers": { "tempo": { "command": "/path/to/tempo-cadence/.build/release/tempo-mcp" } } }
```

The helper relays to Tempo's socket (`~/Library/Application Support/Tempo/mcp.sock`), launching the
app if needed. `--no-launch` fails instead (for peer apps); `--standalone [--db PATH]` serves
straight from the database without the app (development only).

Tools: `list_tasks`, `list_areas`, `add_task`, `update_task`, `complete_task`, `suggest`.

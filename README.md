# Cadence Tempo

A native to-do app for macOS (menu bar) and, later, iPhone. Tempo turns Cadence's calendar items
and Cadence Reprise's meeting actions into one prioritised list, and works fully on its own.
AI tools reach it through `tempo-mcp`.

> Status: milestone 1 in progress. Data model, SQLite store, priority scoring, Quick Add (global
> ⌃⌥Space), Start the day, recurrence, MCP server with bundled helper, menu bar and main window
> are in; see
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

The Mac app carries the helper at `CadenceTempo.app/Contents/MacOS/tempo-mcp`
(Settings → AI assistants shows the path, with a Copy button). Point your MCP client at it:

```json
{ "mcpServers": { "tempo": { "command": "/Applications/CadenceTempo.app/Contents/MacOS/tempo-mcp" } } }
```

Without the app built, `swift build -c release --product tempo-mcp` gives the same helper.

The helper relays to Tempo's socket (`~/Library/Application Support/Tempo/mcp.sock`), launching the
app if needed. `--no-launch` fails instead (for peer apps); `--standalone [--db PATH]` serves
straight from the database without the app (development only).

Tools: `list_tasks`, `list_areas`, `add_task`, `update_task`, `complete_task`, `suggest`.

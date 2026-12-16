# Architecture

Follows the Tempo product and build plan (Dec 2026). This file records how the code maps onto it
and what is deliberately not built yet.

## Modules

```
 AI assistants ─┐                        ┌─ Cadence (cadence-mcp)
 Cadence ───────┼─ stdio ─ tempo-mcp ─ unix socket ─ Cadence Tempo.app ─┤
 Reprise ───────┘          (relay)        (0600)      │                └─ Reprise (reprise-mcp)
                                                       │   spawns peers' helpers (MCPStdioClient)
                                     TempoMCP ── TempoCore ── SQLite
                                         └──── FiftyPIFSKit ───┘
```

- **FiftyPIFSKit** — code the three apps share. Today: `JSONValue`, JSON-RPC, `MCPTool`/`Schema`,
  `MCPServerSession` (transport-agnostic), `MCPSocketServer` (in-app Unix socket),
  `MCPStdioRelay` (the helper side), `MCPStdioServer`, `MCPStdioClient` (to call Cadence/Reprise
  helpers) and `FiftyPIFSLink`. Cadence (`CadenceCore/MCP*.swift`) and Reprise
  (`Assistants/*`, `Cadence/MCPClient.swift`) each have their own copy of these; the plan is to
  move this folder into its own Swift package and switch both apps to it. The ledger (milestone 2)
  lands here too.
- **TempoCore** — the plan's data model (`TempoTask`, `Area`, `Suggestion`, `TaskChange`), the
  SQLite `TaskStore` (actor; schema versioned via `PRAGMA user_version`), `PriorityScorer`
  (weights from the plan, in `ScoringWeights`), `QuickAddParser`, `Recurrence`, and `TaskLists`
  (Today/Incoming/Upcoming/Done/Area views, urgent count, Snare's mood). No UI, no platform APIs.
- **TempoMCP** — the tool catalog and backend. `update_task` applies directly only to tasks the
  calling client created (`created_by`); otherwise it stores a `Suggestion`.
- **tempo-mcp** — the helper assistants launch. Relay by default; `--no-launch` for peers;
  `--standalone` for development.
- **App** — `AppModel` (observable snapshot of the store, reloaded on change and every minute)
  and SwiftUI views. macOS: `MenuBarExtra` + main window, runs the MCP socket server. iOS: the
  main window only, no MCP (nothing local to talk to).

## Decisions

- **SQLite via the system library**, no dependencies. JSON columns for tags, meta and links.
  `(source, source_ref)` is unique, so imports upsert instead of duplicating.
- **Not sandboxed on macOS** (direct download), so the socket and the peers' helpers are reachable.
- **Incoming** is `incoming || needs_review`. Typed tasks skip it; MCP tasks start in it; imports
  follow the per-source auto-accept switch (`upsertImported(_:autoAccept:)`).
- **Recurring tasks**: ticking creates the next occurrence as a new task (`tempo.previous` /
  `tempo.next` in meta link them); un-ticking drops that occurrence if it's still open.
- **`tempo.*` meta is internal** and never accepted from or shown to MCP clients.
- **Quick Add numeric dates** follow the locale's day/month order (`12/1` = 12 January in en_GB).

## Not built yet (by milestone)

1. Standalone: global Quick Add hotkey (⌃⌥Space), Snare artwork and tick animations, Today
   "Start the day" flow UI, area editing, notifications, Settings, bundling `tempo-mcp` into the
   app (`Contents/MacOS/tempo-mcp`) via a build phase, app icon.
2. Ledger: `FiftyPIFSKit` ledger, `sync_pull` / `sync_push` / `resolve_link` tools (needs the
   integration doc).
3. Cadence in: candidates via `cadence-mcp`, area rules, linked meetings feeding the scorer
   (`TaskLists.meetings`).
4. Reprise in: actions via `reprise-mcp`; `reprise.owner = me` marks "promised in a meeting".
5. AI: `AgentBackend` (Reprise `agent_chat`, then configured providers); results become
   `Suggestion`s, never direct edits.
6. iPhone: encrypted op-log sync; the iOS target currently shows the main window on local data.

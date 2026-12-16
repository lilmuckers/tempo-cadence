# FiftyPIFSKit

Code shared by Tempo, Cadence and Cadence Reprise. It lives in this repo until it is stable
enough to move into its own package; it must not import anything Tempo-specific.

| Folder | What |
|---|---|
| `MCP/` | JSON values, JSON-RPC, MCP tool catalog, server session, Unix-socket server, stdio relay, stdio client |
| `Links/` | `fiftypifs://` links between items in the three apps |
| `Ledger/` | *(milestone 2)* the shared ledger and its sync client |

Cadence (`Sources/CadenceCore/MCP*.swift`) and Reprise (`Sources/CadenceReprise/Assistants`,
`Cadence/MCPClient.swift`) each carry their own copy of the MCP pieces; both can switch to this
once it is extracted.

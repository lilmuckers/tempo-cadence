# Cadence Tempo

Native Swift/SwiftUI to-do app (macOS menu bar first, iOS later) that pulls Cadence's calendar
items and Reprise's meeting actions into one prioritised list, with an MCP server for AI tools.
See `docs/ARCHITECTURE.md`.

## GitHub

- Authenticate, push and pull **only through `gh`** (`gh auth git-credential`). Never use
  git-credential-manager. This repo's `.git/config` resets `credential.helper` and sets
  `!gh auth git-credential`; keep it that way on any fresh clone:
  ```bash
  git config --local credential.helper '' && git config --local --add credential.helper '!gh auth git-credential'
  ```
- Remote: https://github.com/lilmuckers/tempo-cadence

## Build and test

Xcode isn't the selected developer dir on this machine, so prefix with `DEVELOPER_DIR`:

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift test                                   # FiftyPIFSKit, TempoCore, TempoMCP
swift build --product tempo-mcp              # the stdio helper
xcodebuild -project App/CadenceTempo.xcodeproj -scheme CadenceTempo -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
```

App icons: edit `Design/AppIcon.svg`, then run `scripts/make-icons.sh` and commit the rendered PNGs
in `AppIcon.appiconset`. The menu bar Snare is drawn in code (`App/CadenceTempo/Mac/SnareIcon.swift`).

## Layout rules

- `Sources/FiftyPIFSKit` is shared with Cadence and Reprise and will be extracted: no Tempo imports.
- Domain logic goes in `TempoCore` (testable with `swift test`), not in the app target.
- The Xcode project uses synchronized folders (`App/CadenceTempo`, `Sources/tempo-mcp`): new files
  there are picked up without editing `project.pbxproj`. Mac-only app code goes in
  `App/CadenceTempo/Mac/` wrapped in `#if os(macOS)`.
- The `tempo-mcp` Xcode target is embedded in the Mac app only; keep its dependency and copy
  phase filtered with `platformFilters = (macos, )`.
- Sibling repos: Cadence `../calednar-moniter` (lilmuckers/calendar-cadence), Reprise
  `../transcribe-annotate-digest/cadence-reprise` (lilmuckers/reprise-cadence).

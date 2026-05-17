# OpenSpec Instructions

## Project Context
Single-binary Nim WebSocket server + presentation deck. Zero dependencies beyond stdlib. Every byte parsed manually. RFC 6455 compliance required.

## Instructions for Agents

1. **Read `openspec/project.md` first** — it contains the full architecture and milestones.
2. **Work in milestone order** — phases are sequential; each builds on the previous.
3. **Run tests after each change** — `nim r src/test_all.nim`
4. **Run the server to verify** — `nim c -r src/main.nim` and check with `curl` or browser.
5. **No external dependencies** — stdlib only (`asyncnet`, `asyncdispatch`, `sha1`, `base64`, `tables`, `strutils`).
6. **Commit messages** — follow conventional commits: `feat:`, `fix:`, `refactor:`, `test:`.
7. **Naming conventions** — CamelCase types, camelCase procs, snake_case modules.
8. **Before submitting** — ensure the server starts, HTTP serves correctly, WebSocket handshake works.

## File Layout
```
src/
  main.nim           # Entry point
  types.nim           # Shared type definitions
  http_parser.nim     # Stateless HTTP request parser
  server.nim          # TCP listener + accept loop
  ws_protocol.nim     # Frame parser + encoder (RFC 6455)
  ws_handler.nim      # Per-connection WS state machine
  conn_manager.nim    # Connection table + broadcast
  presentation.nim    # Server-authoritative slide state
  static_assets.nim   # Embedded HTML/CSS/JS
assets/
  index.html, app.css, app.js, slides/*.html
docs/adr/
  001-*.md ... 004-*.md
```

## Key Technical Decisions
- **Async engine**: `asyncdispatch` + `asyncnet` (single-threaded event loop)
- **Parsers**: Stateless pure functions, no mutable parser state
- **Frame encoding**: Server frames do NOT use masking (MASK bit = 0)
- **Frame decoding**: Client frames MUST be masked (MASK bit = 1), reject otherwise
- **Close codes**: Support 1000 (normal), 1001 (going away), 1002 (protocol error)
- **Max frame size**: 1MB hard limit to prevent DoS
- **Connection buffer**: 64KB recv buffer per connection (hardcoded)

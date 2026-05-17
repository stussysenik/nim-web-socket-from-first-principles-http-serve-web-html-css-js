# ADR 001: Async Engine Selection

## Status
Accepted

## Context
Need to choose an async I/O strategy for the WebSocket server. Options:

1. **`asyncdispatch` + `asyncnet`** — Nim stdlib async framework. `{.async.}` pragmas, futures, epoll/kqueue backend.
2. **Raw `selectors` module** — Direct epoll/kqueue management, manual buffer state machines.
3. **OS threads** — One thread per connection with blocking sockets.

## Decision
**`asyncdispatch` + `asyncnet` (Option 1).**

## Rationale
- FFmpeg-level engineers appreciate the buffer management control `AsyncSocket` provides while the product team understands `await socket.recv(buf)`.
- The `selectors` module is still traceable underneath — we can inspect the event loop mechanics without implementing them.
- Single-threaded event loop eliminates lock contention. No mutexes needed for the connection table.
- Nim 2.2+ has stable asyncdispatch with good error handling across the async boundary.

## Consequences
- Must handle `asyncdispatch` exception propagation carefully (unhandled futures will crash).
- Per-connection state machines must be cooperative (no blocking operations).
- Recv buffer management is manual — no `readLine` or framing helpers from higher-level libs.

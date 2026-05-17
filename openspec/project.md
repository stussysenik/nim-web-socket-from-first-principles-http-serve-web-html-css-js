# Project: nim-web-socket-from-first-principles

## Executive Summary

A single, statically-compiled Nim binary that is simultaneously an HTTP server, a
WebSocket server (RFC 6455), and a multiplayer-aware presentation deck. Every
byte of HTTP parsing, WebSocket framing, masking, and event-loop management is
hand-written. The final deliverable is a gallery-style 4:3 presentation where
left/right arrows navigate slides explaining the protocol, culminating in a live
multi-user cursor-sharing room (PartyKit/Centrifugo pattern demonstrated from
first principles).

**Zero dependencies beyond Nim's standard library.** No httpbeast, no jester, no
prologue, no asynchttpserver. Just `asyncnet`, `asyncdispatch`, `selectors`,
`sha1`, `base64`, and raw TCP socket management.

## Design Philosophy

| Principle | Enforcement |
|-----------|-------------|
| **Stateless parsing** | HTTP parser and WebSocket frame parser are pure functions: `bytes -> Result[Message, Error]`. No mutable parser state. |
| **Minimal connection state** | Per-connection state is a closed set: `socket`, `recvBuffer`, `isOpen`, `connectionId`. Nothing leaks between connections. |
| **Zero external assets** | All HTML, CSS, JS, and SVG are `const` strings embedded via `staticRead`. Single binary deployment. |
| **Server-authoritative state** | Slide navigation and cursor positions are server-side. Clients render what the server tells them. |
| **Buffer pooling** | Reusable fixed-size buffers. No per-message heap allocation in the hot path. |
| **Fail-fast errors** | Malformed frames close the connection. No silent data corruption. |

## Architecture

```
┌──────────────────────────────────────────────────────────┐
│                    Nim Binary (single process)            │
│                                                          │
│  ┌────────────────────────────────────────────────────┐  │
│  │              asyncdispatch Event Loop               │  │
│  │                                                    │  │
│  │  ┌──────────┐  ┌──────────┐  ┌──────────────────┐  │  │
│  │  │  HTTP    │  │ WebSocket│  │  Presentation    │  │  │
│  │  │  Parser  │  │  Frame   │  │  Engine          │  │  │
│  │  │ (stateless)│ │  Parser  │  │  (stateful)      │  │  │
│  │  └────┬─────┘  └────┬─────┘  └────────┬─────────┘  │  │
│  │       │             │                 │             │  │
│  │  ┌────┴─────────────┴─────────────────┴──────────┐  │  │
│  │  │            Connection Manager                 │  │  │
│  │  │  Table[ConnectionId, ConnectionState]         │  │  │
│  │  └──────────────────────────────────────────────┘  │  │
│  │                                                    │  │
│  │  ┌──────────────────────────────────────────────┐  │  │
│  │  │   Embedded Assets (staticRead)               │  │  │
│  │  │   index.html, app.css, app.js, slides/*      │  │  │
│  │  └──────────────────────────────────────────────┘  │  │
│  └────────────────────────────────────────────────────┘  │
│                                                          │
│  ┌─────────┐  ┌──────────┐  ┌──────────┐                │
│  │ TCP     │  │ WS Client│  │ WS Client│  ...           │
│  │ 8080    │  │ Tab 1    │  │ Tab 2    │                │
│  └─────────┘  └──────────┘  └──────────┘                │
└──────────────────────────────────────────────────────────┘
```

## Protocol Phases (Implementation Order)

### Phase 1: TCP Listener
- `asyncnet.listen()` on port 8080
- Accept loop dispatching to per-connection handlers
- Connection ID generation (monotonic 64-bit counter)

### Phase 2: HTTP Request Parser (Stateless)
- Parse request line: `GET /path HTTP/1.1`
- Parse headers into `Table[string, string]`
- Detect WebSocket upgrade: check for `Upgrade: websocket` and `Sec-WebSocket-Key`
- Serve static files for non-WebSocket requests (CSS, JS, favicon)

### Phase 3: WebSocket Upgrade Handshake
- Extract `Sec-WebSocket-Key`
- Concatenate with GUID `258EAFA5-E914-47DA-95CA-C5AB0DC85B11`
- SHA-1 hash → Base64 encode
- Return HTTP 101 with `Sec-WebSocket-Accept`

### Phase 4: WebSocket Frame Parser (Stateless)
- Parse FIN, RSV, Opcode from byte 0
- Parse MASK, Payload Length from byte 1
- Handle extended payload lengths (126 → 2 bytes, 127 → 8 bytes)
- Extract 4-byte masking key (if MASK set)
- XOR-unmask payload using cyclic key iteration
- Return typed frame: `Text`, `Binary`, `Ping`, `Pong`, `Close`

### Phase 5: WebSocket Frame Encoder (Stateless, Server→Client)
- Server frames: MASK bit = 0, no masking key
- Encode FIN, Opcode, Payload Length, Payload Data
- Optimize for small frames (payload < 126 bytes — single-byte length)

### Phase 6: Event Loop & Connection Manager
- Maintain `Table[ConnectionId, ConnectionState]`
- On receive: parse frame → unmask → dispatch to handler
- On send: encode frame → write to socket
- On close: remove from table, broadcast departure
- Thread safety via single-threaded event loop (no locks needed)

### Phase 7: Presentation Engine
- Server-authoritative slide state
- `slideIndex: int` shared across all connections
- On connect: push current slide
- On arrow key (via WS message from client): server updates slide, broadcasts to all
- Slide content served as static HTML fragments (embedded)

### Phase 8: Cursor Sharing (Final Slide)
- Server maintains `Table[ConnectionId, Cursor]` where `Cursor = (x: float, y: float)`
- On mouse move: client sends `{type: "cursor", x, y}` via WS
- Server broadcasts `{type: "cursors", cursors: [...]}` to all connections
- On disconnect: remove cursor, broadcast update
- On connect: receive full cursor snapshot
- SVG cursor rendering on client side

## API Design (Internal Module API)

```nim
# wsprotocol.nim
type
  Opcode* = enum
    opContinuation = 0x0
    opText = 0x1
    opBinary = 0x2
    opClose = 0x8
    opPing = 0x9
    opPong = 0xA

  Frame* = object
    fin*: bool
    opcode*: Opcode
    masked*: bool
    payload*: seq[byte]

  FrameParseResult* = object
    frame*: Frame
    bytesConsumed*: int

  FrameError* = enum
    errIncomplete = "incomplete frame"
    errReservedBits = "reserved bits set"
    errUnknownOpcode = "unknown opcode"
    errMaskedServerFrame = "server received masked frame"
    errTooLarge = "frame too large"

proc parseFrame*(data: ptr UncheckedArray[byte], len: int): FrameParseResult
proc encodeFrame*(frame: Frame): seq[byte]
proc handshakeResponse*(key: string): string
```

## Project File Structure

```
/
├── openspec/
│   ├── project.md          # This file
│   └── AGENTS.md           # Agent instructions
├── docs/
│   └── adr/
│       ├── 001-async-engine.md
│       ├── 002-stateless-parsers.md
│       ├── 003-asset-embedding.md
│       └── 004-presentation-engine.md
├── src/
│   ├── main.nim            # Entry point, wires everything
│   ├── server.nim          # TCP listener, accept loop
│   ├── http_parser.nim     # Stateless HTTP request parser
│   ├── ws_protocol.nim     # Frame parser + encoder
│   ├── ws_handler.nim      # Per-connection WS state machine
│   ├── conn_manager.nim    # Connection table + broadcast
│   ├── presentation.nim    # Server-authoritative slide state
│   ├── static_assets.nim   # Embedded HTML/CSS/JS/SVG
│   └── types.nim           # Shared types
└── assets/
    ├── index.html          # Shell HTML
    ├── app.css             # Styles (4:3 aspect, gallery look)
    ├── app.js              # Client-side WS + rendering
    └── slides/
        ├── 01-handshake.html
        ├── 02-echo.html
        ├── 03-binary.html
        ├── 04-heartbeat.html
        ├── 05-frames.html
        └── 06-cursors.html
```

## Milestones (Months of Work)

### Month 1: TCP + HTTP Parser + Handshake
- [ ] `src/types.nim` — shared types
- [ ] `src/http_parser.nim` — stateless HTTP request parser
- [ ] `src/server.nim` — TCP listener with accept loop
- [ ] `src/ws_handler.nim` — handshake upgrade logic
- [ ] Manual test: `curl -v http://localhost:8080/` returns 200 with static page
- [ ] Manual test: WebSocket upgrade returns 101

### Month 2: WebSocket Frame Protocol
- [ ] `src/ws_protocol.nim` — `parseFrame()` and `encodeFrame()`
- [ ] Unit tests for frame parsing (all opcodes, all payload sizes, masking)
- [ ] Per-connection recv buffer management
- [ ] Echo server: receive text → send back
- [ ] Ping/Pong handling
- [ ] Close frame handling

### Month 3: Connection Manager + Broadcasting
- [ ] `src/conn_manager.nim` — connection table, broadcast, cleanup
- [ ] Disconnect detection and cleanup
- [ ] Message routing (text to broadcast, ping to pong, etc.)

### Month 4: Static Assets + HTTP Serving
- [ ] `src/static_assets.nim` — embedded HTML/CSS/JS
- [ ] Content-Type routing (`.html`, `.css`, `.js`, `.svg`)
- [ ] `assets/slides/` — slide content
- [ ] HTTP server serves all assets correctly

### Month 5: Presentation Engine
- [ ] `src/presentation.nim` — server-authoritative slide state
- [ ] Slide navigation messages over WebSocket
- [ ] All clients sync to same slide
- [ ] Client-side JS: slide rendering, keyboard navigation

### Month 6: Cursor Sharing + Polish
- [ ] Cursor state management on server
- [ ] SVG cursor rendering on client
- [ ] Multi-tab testing
- [ ] Final gallery look: 4:3 aspect, polished UI

## Testing Strategy

### Unit Tests (nim `unittest` module)
- HTTP parser: valid requests, edge cases, malformed input
- WebSocket frame parser: all opcodes, all payload sizes, masking
- WebSocket frame encoder: round-trip encode/decode
- Handshake key computation: known test vector from RFC 6455

### Integration Tests
- Start server, connect via raw TCP, verify HTTP response
- Start server, perform full WebSocket handshake
- Start server, connect two WS clients, verify broadcast

### Manual / Visual Testing
- Browser-based testing with Chrome DevTools
- Screenshot/GIF capture of the gallery demo
- Multi-tab cursor sharing verification

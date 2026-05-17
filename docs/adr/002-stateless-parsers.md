# ADR 002: Stateless Protocol Parsers

## Status
Accepted

## Context
The HTTP request parser and WebSocket frame parser can be implemented as either:
1. **Stateful parsers** — mutable object accumulating partial data between calls.
2. **Stateless pure functions** — `bytes -> Result[Parsed, Error]` with no internal mutation.

## Decision
**Stateless pure functions (Option 2).**

## Rationale
- Matches the "stateless DSA" principle — each parse call is independent and testable.
- Simplifies reasoning: given the same bytes, always get the same result.
- The connection state machine manages the buffer; the parser just processes what it's given.
- Enables unit testing without setting up sockets — feed raw bytes, check output.
- Pattern: caller accumulates bytes in a per-connection `seq[byte]`, passes to parser, parser returns either a parsed message or an "incomplete" signal.

## Consequences
- Connection handler must track `recvBuf: seq[byte]` and know when to retry.
- For WebSocket frames specifically: partial frames (TCP fragmentation) mean the parser returns "incomplete." The caller must buffer and retry when more bytes arrive.
- No streaming/chunked transfer for HTTP — entire request must fit in memory. Acceptable for a demo server (no file uploads).
- Frame parser returns `bytesConsumed: int` so the caller can trim the buffer.

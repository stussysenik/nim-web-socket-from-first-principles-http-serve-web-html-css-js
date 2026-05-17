# ADR 004: Presentation Engine Design

## Status
Accepted

## Context
The gallery presentation must allow left/right arrow navigation through slides, culminating in a live cursor-sharing demo. Options:
1. **Client-side navigation** — JS handles arrow keys, toggles div visibility.
2. **Server-driven navigation** — Server broadcasts slide transitions to all connected clients.
3. **Hybrid** — Client requests navigation, server authorizes and broadcasts.

## Decision
**Server-driven navigation (Option 2).**

## Rationale
- Showcases the protocol — slide state flows through the same WebSocket connection.
- Makes the presentation inherently multiplayer: when one user navigates, all viewers see it.
- Demonstrates server-authoritative state management, a core pattern in real-time apps.
- On connect, new client receives current slide index → always in sync.
- The final cursor-sharing slide naturally extends this model: slide 6 is "live cursors."

## Consequences
- The server holds the single source of truth for `currentSlide: int`.
- Client sends `{"type": "navigate", "direction": "next"}` or `{"type": "navigate", "direction": "prev"}`.
- Server validates (clamp to [0, N-1]), updates state, broadcasts `{"type": "slide", "index": N}` to ALL connections.
- Cursor data is separate from slide navigation — slide 6 enters "cursor mode" where mouse events are forwarded.
- Slide content itself (HTML) is served via HTTP as `GET /slides/:id`. The WebSocket only carries state changes, not content.

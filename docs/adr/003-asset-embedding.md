# ADR 003: Asset Embedding Strategy

## Status
Accepted

## Context
The server must serve HTML, CSS, JS, and SVG content. Options:
1. **Filesystem reads at runtime** — `readFile` from a `public/` directory.
2. **Compile-time embedding** — `staticRead` all assets into `const` strings.
3. **Hybrid** — `staticRead` for production, `readFile` for `--dev` mode.

## Decision
**Compile-time embedding via `staticRead` (Option 2).**

## Rationale
- Single binary, zero external files. Deploy by copying one executable.
- No filesystem dependency at runtime — works from any working directory.
- No cache invalidation concerns — assets are frozen at compile time.
- Matches the "first principles" philosophy: the compiler is the asset pipeline.
- Prevents accidental modifications to served content at runtime.

## Consequences
- Asset changes require recompilation. Acceptable for a learning project.
- All assets live in source at compile time. The binary size grows proportionally (trivial — less than 100KB for this project).
- No live-reload during development. Manual browser refresh after recompile.
- Content-Type routing is manual: path extension → MIME type mapping.

## Implementation Pattern
```nim
const indexHtml = staticRead("../assets/index.html")
const appCss = staticRead("../assets/app.css")
const appJs = staticRead("../assets/app.js")
const slides = {
  "01-handshake": staticRead("../assets/slides/01-handshake.html"),
  ...
}
```

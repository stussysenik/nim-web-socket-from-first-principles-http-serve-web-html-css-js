## Entry point — WebSocket from First Principles
##
## Single Nim binary — HTTP server + WebSocket protocol + presentation deck.
## Zero external dependencies. Stdlib only.
## Single-threaded selectors-based event loop. Hand-written RFC 6455.

import strutils, os
import server
import static_assets

when isMainModule:
  let port = if paramCount() > 0: uint16(paramStr(1).parseInt()) else: 8080'u16
  echo "WebSocket from First Principles"
  echo "================================"
  echo ""
  echo "index.html size: ", static_assets.indexHtml.len, " bytes"
  echo "app.css size: ", static_assets.appCss.len, " bytes"
  echo "app.js size: ", static_assets.appJs.len, " bytes"
  echo ""
  echo "Open http://localhost:", port, " in two browser tabs"
  echo "Use left/right arrows to navigate the presentation"
  echo "On the final slide, move your mouse — both tabs see it"
  echo ""
  startServer(port)

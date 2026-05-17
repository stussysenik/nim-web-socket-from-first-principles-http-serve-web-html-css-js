## Compile-time embedded static assets.
##
## All HTML, CSS, JS, and slide content is read at compile time
## via `staticRead` and embedded as `const` strings into the binary.
## Single binary, zero external files at runtime.

const
  indexHtml* = staticRead("../assets/index.html")
  appCss* = staticRead("../assets/app.css")
  appJs* = staticRead("../assets/app.js")

  slide01* = staticRead("../assets/slides/01-handshake.html")
  slide02* = staticRead("../assets/slides/02-echo.html")
  slide03* = staticRead("../assets/slides/03-binary.html")
  slide04* = staticRead("../assets/slides/04-heartbeat.html")
  slide05* = staticRead("../assets/slides/05-frames.html")
  slide06* = staticRead("../assets/slides/06-cursors.html")

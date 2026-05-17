## Single-threaded event-driven server using selectors.
##
## net.Socket for reliable I/O, selectors for event multiplexing.
## HTTP parsing, WebSocket handshake, frame processing — all hand-written.

import selectors, net, nativesockets, posix, tables, strutils
import types
import http_parser
import ws_protocol
import conn_manager
import static_assets
import presentation

type
  ConnData = object
    socket: Socket
    recvBuf: seq[byte]
    isWs: bool
    connId: ConnectionId

  Server = ref object
    sel: Selector[int]
    cm: ConnectionManager
    conns: Table[int, ConnData]

proc serveStaticFile(path: string): string =
  case path:
  of "/": indexHtml
  of "/app.css": appCss
  of "/app.js": appJs
  of "/slides/01-handshake": slide01
  of "/slides/02-echo": slide02
  of "/slides/03-binary": slide03
  of "/slides/04-heartbeat": slide04
  of "/slides/05-frames": slide05
  of "/slides/06-cursors": slide06
  else: ""

proc contentType(path: string): string =
  if path.endsWith(".css"): "text/css"
  elif path.endsWith(".js"): "application/javascript"
  elif path.endsWith(".svg"): "image/svg+xml"
  elif path.endsWith(".html") or path == "/": "text/html"
  else: "text/plain"

proc buildHttpResponse(status: int, body: string, ct: string = "text/html"): string =
  let statusText = case status:
    of 200: "OK"
    of 404: "Not Found"
    of 101: "Switching Protocols"
    else: "Internal Server Error"
  result = "HTTP/1.1 " & $status & " " & statusText & "\r\n"
  if status != 101:
    result.add("Content-Type: " & ct & "\r\n")
    result.add("Content-Length: " & $body.len & "\r\n")
    result.add("Connection: close\r\n")
  else:
    result.add("Upgrade: websocket\r\n")
    result.add("Connection: Upgrade\r\n")
  result.add("\r\n")
  if status != 101:
    result.add(body)

proc buildWsResponse(acceptKey: string): string =
  "HTTP/1.1 101 Switching Protocols\r\n" &
  "Upgrade: websocket\r\n" &
  "Connection: Upgrade\r\n" &
  "Sec-WebSocket-Accept: " & acceptKey & "\r\n" &
  "\r\n"

proc sendData(s: Socket, data: string): bool =
  try:
    s.send(data)
    return true
  except:
    return false


proc closeConn(serv: Server, fd: int, data: var ConnData) =
  if data.isWs:
    onDisconnect(serv.cm, data.connId)
    serv.cm.removeWsConn(fd)
  serv.sel.unregister(fd)
  data.socket.close()
  serv.conns.del(fd)

proc handleHttp(serv: Server, fd: int, data: var ConnData) =
  let (req, parseErr) = parseHttpRequest(
    cast[ptr UncheckedArray[byte]](addr data.recvBuf[0]), data.recvBuf.len)

  if not parseErr.parseOk():
    let resp = buildHttpResponse(400, "Bad Request")
    discard sendData(data.socket, resp)
    return

  let upgradeHeader = getHeader(req, "Upgrade")
  let wsKey = getHeader(req, "Sec-WebSocket-Key")

  if upgradeHeader.toLowerAscii() == "websocket" and wsKey != "":
    let acceptKey = handshakeAccept(wsKey)
    let resp = buildWsResponse(acceptKey)
    discard sendData(data.socket, resp)
    data.isWs = true
    data.recvBuf = newSeq[byte]()
    data.connId = serv.cm.addWsConn(fd, data.socket)
    echo "WebSocket established: fd=", fd, " connId=", data.connId
  else:
    let content = serveStaticFile(req.path)
    if content != "":
      let resp = buildHttpResponse(200, content, contentType(req.path))
      discard sendData(data.socket, resp)
    else:
      let body = "<html><body><h1>404</h1></body></html>"
      let resp = buildHttpResponse(404, body)
      discard sendData(data.socket, resp)
    closeConn(serv, fd, data)

proc handleWsFrame(serv: Server, fd: int, data: var ConnData) =
  while data.recvBuf.len >= 2:
    let parseResult = parseFrame(
      cast[ptr UncheckedArray[byte]](addr data.recvBuf[0]), data.recvBuf.len)

    if parseResult.bytesConsumed == 0:
      break

    if parseResult.bytesConsumed < 0:
      echo "Frame parse error: ", $FrameParseError(-parseResult.bytesConsumed)
      let closeResp = closeFrame(1002, $FrameParseError(-parseResult.bytesConsumed))
      discard sendData(data.socket, cast[string](encodeFrame(closeResp)))
      break

    data.recvBuf = data.recvBuf[parseResult.bytesConsumed .. ^1]
    let frame = parseResult.frame

    case frame.opcode:
    of opPing:
      let pongFrameData = pongFrame(frame.payload)
      discard sendData(data.socket, cast[string](encodeFrame(pongFrameData)))
    of opPong:
      discard
    of opClose:
      let closeResp = closeFrame(1000)
      discard sendData(data.socket, cast[string](encodeFrame(closeResp)))
      echo "WS closed: fd=", fd, " connId=", data.connId
      closeConn(serv, fd, data)
      return
    of opText, opBinary:
      let msg = cast[string](frame.payload)
      echo "Message fd=", fd, ": ", msg
      processMessage(serv.cm, data.connId, msg)
    else:
      discard

proc startServer*(port: uint16 = 8080) =
  var serv = Server(
    sel: newSelector[int](),
    cm: newConnectionManager(),
    conns: initTable[int, ConnData](),
  )

  initPresentation(serv.cm)

  var listenSock = newSocket()
  listenSock.setSockOpt(OptReuseAddr, true)
  listenSock.bindAddr(Port(port))
  listenSock.listen()
  listenSock.getFd().setBlocking(false)

  serv.sel.registerHandle(listenSock.getFd(), {Event.Read}, 0)
  let listenFd = int(listenSock.getFd())
  echo "Server listening on port ", port

  while true:
    let readyKeys = try:
      serv.sel.select(50)
    except:
      echo "select error: ", getCurrentExceptionMsg()
      continue

    for ev in readyKeys:
      let skFd = ev.fd

      if skFd == listenFd:
        # Accept new connection
        var client = newSocket()
        listenSock.accept(client)
        client.getFd().setBlocking(false)
        serv.sel.registerHandle(client.getFd(), {Event.Read}, 0)
        let cfd = int(client.getFd())
        serv.conns[cfd] = ConnData(
          socket: client, recvBuf: newSeq[byte](), isWs: false)
        echo "New connection: fd=", cfd

      elif Event.Read in ev.events:
        if skFd notin serv.conns:
          try: serv.sel.unregister(skFd) except: discard
          continue

        var data = addr serv.conns[skFd]

        var buf = newSeq[byte](RecvBufferSize)
        let n = try:
          data.socket.recv(addr buf[0], buf.len)
        except:
          closeConn(serv, skFd, data[])
          continue

        if n <= 0:
          closeConn(serv, skFd, data[])
          continue

        data.recvBuf.add(buf[0 ..< n])

        if data.isWs:
          handleWsFrame(serv, skFd, data[])
        else:
          handleHttp(serv, skFd, data[])

## Connection manager — tracks WS connections and handles broadcasting.

import net
from types import ConnectionId
from ws_protocol import textFrame, encodeFrame

type
  ConnectionManager* = ref object
    wsFds: seq[int]
    connIds: seq[ConnectionId]
    sockets: seq[Socket]
    nextId: ConnectionId

proc newConnectionManager*(): ConnectionManager =
  ConnectionManager(
    wsFds: @[],
    connIds: @[],
    sockets: @[],
    nextId: 1,
  )

proc addWsConn*(cm: ConnectionManager, fd: int, sock: Socket): ConnectionId =
  let id = cm.nextId
  inc cm.nextId
  cm.wsFds.add(fd)
  cm.connIds.add(id)
  cm.sockets.add(sock)
  result = id

proc getSocketByFd*(cm: ConnectionManager, fd: int): Socket =
  for i in 0 ..< cm.wsFds.len:
    if cm.wsFds[i] == fd:
      return cm.sockets[i]

proc removeWsConn*(cm: ConnectionManager, fd: int) =
  for i in 0 ..< cm.wsFds.len:
    if cm.wsFds[i] == fd:
      cm.wsFds.del(i)
      cm.connIds.del(i)
      cm.sockets.del(i)
      break

proc wsCount*(cm: ConnectionManager): int =
  cm.wsFds.len

proc broadcastText*(cm: ConnectionManager, text: string, exclude: ConnectionId = 0) =
  let frame = textFrame(text)
  let raw = encodeFrame(frame)
  let data = cast[string](raw)
  for i in 0 ..< cm.wsFds.len:
    if cm.connIds[i] != exclude:
      try:
        cm.sockets[i].send(data)
      except:
        discard

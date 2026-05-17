## Presentation engine — server-authoritative slide state and cursor sharing.
##
## Called directly from the selectors-based server. All state is
## server-side; the ConnectionManager handles broadcasting.

import json, tables
import types
import conn_manager

type
  Presentation* = ref object
    currentSlide*: int
    totalSlides*: int
    cursors: Table[ConnectionId, Cursor]
    cursorColors: Table[ConnectionId, string]
    cm: ConnectionManager

var pres: Presentation

proc initPresentation*(cm: ConnectionManager) =
  pres = Presentation(
    currentSlide: 0,
    totalSlides: 6,
    cursors: initTable[ConnectionId, Cursor](),
    cursorColors: initTable[ConnectionId, string](),
    cm: cm,
  )

proc handleNavigate(connId: ConnectionId, direction: string)
proc handleEcho(connId: ConnectionId, text: string)
proc handleCursor(connId: ConnectionId, x, y: float, color: string)

proc processMessage*(cm: ConnectionManager, connId: ConnectionId, raw: string) =
  let msg = try: parseJson(raw) except: return
  if msg.kind != JObject: return

  let msgType = msg{"type"}.getStr("")

  case msgType:
  of "navigate":
    let direction = msg{"direction"}.getStr("")
    handleNavigate(connId, direction)
  of "echo":
    let text = msg{"text"}.getStr("")
    handleEcho(connId, text)
  of "cursor":
    let x = msg{"x"}.getFloat(0.0)
    let y = msg{"y"}.getFloat(0.0)
    let color = msg{"color"}.getStr("#5af")
    handleCursor(connId, x, y, color)
  else:
    discard

proc handleNavigate(connId: ConnectionId, direction: string) =
  if direction == "next" and pres.currentSlide < pres.totalSlides - 1:
    inc pres.currentSlide
  elif direction == "prev" and pres.currentSlide > 0:
    dec pres.currentSlide

  var j = newJObject()
  j["type"] = newJString("slide")
  j["index"] = newJInt(pres.currentSlide)
  pres.cm.broadcastText($j)

  var stats = newJObject()
  stats["type"] = newJString("stats")
  stats["users"] = newJInt(pres.cm.wsCount())
  pres.cm.broadcastText($stats)

proc handleEcho(connId: ConnectionId, text: string) =
  var j = newJObject()
  j["type"] = newJString("echo")
  j["text"] = newJString(text)
  pres.cm.broadcastText($j)

proc handleCursor(connId: ConnectionId, x, y: float, color: string) =
  pres.cursors[connId] = Cursor(x: x, y: y)
  pres.cursorColors[connId] = color

  var j = newJObject()
  j["type"] = newJString("cursors")
  var arr = newJArray()
  for id, cursor in pres.cursors:
    var c = newJObject()
    c["id"] = newJString("User-" & $(id mod 1000))
    c["x"] = newJFloat(cursor.x)
    c["y"] = newJFloat(cursor.y)
    c["color"] = newJString(pres.cursorColors.getOrDefault(id, "#5af"))
    arr.add(c)
  j["cursors"] = arr
  pres.cm.broadcastText($j)

proc onDisconnect*(cm: ConnectionManager, connId: ConnectionId) =
  if connId in pres.cursors:
    pres.cursors.del(connId)
    pres.cursorColors.del(connId)

  var j = newJObject()
  j["type"] = newJString("cursors")
  var arr = newJArray()
  for id, cursor in pres.cursors:
    var c = newJObject()
    c["id"] = newJString("User-" & $(id mod 1000))
    c["x"] = newJFloat(cursor.x)
    c["y"] = newJFloat(cursor.y)
    c["color"] = newJString(pres.cursorColors.getOrDefault(id, "#5af"))
    arr.add(c)
  j["cursors"] = arr
  cm.broadcastText($j)

  var stats = newJObject()
  stats["type"] = newJString("stats")
  stats["users"] = newJInt(cm.wsCount())
  cm.broadcastText($stats)

  if cm.wsCount() == 0:
    pres.currentSlide = 0

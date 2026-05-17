## WebSocket frame parser and encoder (RFC 6455).
##
## Stateless pure functions:
##   parseFrame(data, len) -> FrameParseResult (with error indicator)
##   encodeFrame(frame) -> seq[byte]
##   handshakeAccept(key) -> string
##
## Byte-by-byte implementation. No allocations in the hot parse path
## except for the payload buffer.

import std/sha1, std/base64
from types import Frame, FrameParseResult, FrameParseError,
  Opcode, opcodeToByte, byteToOpcode,
  WebSocketGuid, MaxFrameSize,
  opContinuation, opText, opBinary, opClose, opPing, opPong

# ---------------------------------------------------------------------------
# Handshake
# ---------------------------------------------------------------------------

proc handshakeAccept*(key: string): string =
  ## Compute the Sec-WebSocket-Accept value from a client key.
  ## SHA-1(key + WebSocketGuid) -> Base64.
  let combined = key & WebSocketGuid
  let hash = secureHash(combined)
  let digest = Sha1Digest(hash)
  result = encode(digest)

# ---------------------------------------------------------------------------
# Frame Decoding (Client -> Server)
# ---------------------------------------------------------------------------

proc parseFrame*(data: ptr UncheckedArray[byte], length: int): FrameParseResult =
  ## Attempt to parse a WebSocket frame from the given byte buffer.
  ## The result.frame.payload is set even on error; the caller should
  ## check result.bytesConsumed == 0 to detect errors.

  # Need at least 2 bytes for the header
  if length < 2:
    result.bytesConsumed = 0
    return

  let byte0 = data[0]
  let byte1 = data[1]

  result.frame.fin = (byte0 and 0x80) != 0
  result.frame.rsv1 = (byte0 and 0x40) != 0
  result.frame.rsv2 = (byte0 and 0x20) != 0
  result.frame.rsv3 = (byte0 and 0x10) != 0
  result.frame.opcode = byteToOpcode(byte0)
  result.frame.masked = (byte1 and 0x80) != 0

  # RFC 6455 Section 5.2: RSV bits MUST be 0 unless an extension is negotiated.
  # We negotiate no extensions.
  if result.frame.rsv1 or result.frame.rsv2 or result.frame.rsv3:
    result.bytesConsumed = -ord(errReservedBits)
    return

  # Client-to-server frames MUST be masked (RFC 6455 Section 5.1)
  if not result.frame.masked:
    result.bytesConsumed = -ord(errUnmaskedClientFrame)
    return

  var payloadLen: int = 0
  var pos: int = 2  # current read position

  let len7 = byte1 and 0x7F

  if len7 < 126:
    payloadLen = int(len7)
  elif len7 == 126:
    # Extended 16-bit length
    if length < 4:
      result.bytesConsumed = 0
      return
    payloadLen = (int(data[2]) shl 8) or int(data[3])
    pos = 4
  else:  # len7 == 127
    # Extended 64-bit length
    if length < 10:
      result.bytesConsumed = 0
      return
    var extLen: uint64 = 0
    for i in 0 ..< 8:
      extLen = (extLen shl 8) or uint64(data[2 + i])
    # RFC 6455: MSB of 64-bit length must be 0
    if extLen > uint64(high(int)):
      result.bytesConsumed = -ord(errTooLarge)
      return
    payloadLen = int(extLen)
    pos = 10

  if payloadLen > MaxFrameSize:
    result.bytesConsumed = -ord(errTooLarge)
    return

  # Masking key (4 bytes)
  if length < pos + 4 + payloadLen:
    result.bytesConsumed = 0  # incomplete
    return

  let maskKey = [data[pos], data[pos+1], data[pos+2], data[pos+3]]
  pos += 4

  # Unmask payload: payload[i] XOR mask_key[i mod 4]
  result.frame.payload = newSeq[byte](payloadLen)
  for i in 0 ..< payloadLen:
    result.frame.payload[i] = data[pos + i] xor maskKey[i mod 4]

  result.bytesConsumed = pos + payloadLen

# ---------------------------------------------------------------------------
# Frame Encoding (Server -> Client)
# ---------------------------------------------------------------------------

proc encodeFrame*(frame: Frame): seq[byte] =
  ## Encode a Frame into bytes suitable for writing to a socket.
  ## Server-to-client frames MUST NOT be masked (RFC 6455 Section 5.3).
  ## This function never produces masked frames.

  var headerLen = 2

  # Determine payload length encoding
  let payloadLen = frame.payload.len

  if payloadLen < 126:
    discard  # headerLen stays 2
  elif payloadLen <= 65535:
    headerLen += 2  # 16-bit extended length
  else:
    headerLen += 8  # 64-bit extended length

  result = newSeq[byte](headerLen + payloadLen)

  # Byte 0: FIN + Opcode
  var byte0: byte = (opcodeToByte(frame.opcode) and 0x0F)
  if frame.fin:
    byte0 = byte0 or 0x80
  result[0] = byte0

  # Byte 1: MASK (0 for server) + Payload Length
  var pos = 2
  if payloadLen < 126:
    result[1] = byte(payloadLen)  # MASK bit = 0
  elif payloadLen <= 65535:
    result[1] = 126  # MASK bit = 0
    result[2] = byte((payloadLen shr 8) and 0xFF)
    result[3] = byte(payloadLen and 0xFF)
    pos = 4
  else:
    result[1] = 127  # MASK bit = 0
    var len = uint64(payloadLen)
    for i in countdown(9, 2):
      result[i] = byte(len and 0xFF)
      len = len shr 8
    pos = 10

  # Payload (unmasked)
  if payloadLen > 0:
    copyMem(addr result[pos], addr frame.payload[0], payloadLen)

# ---------------------------------------------------------------------------
# Convenience encoders
# ---------------------------------------------------------------------------

proc textFrame*(msg: string, fin: bool = true): Frame =
  ## Create a text frame from a string.
  Frame(
    fin: fin,
    opcode: opText,
    masked: false,
    payload: cast[seq[byte]](msg)
  )

proc closeFrame*(code: uint16 = 1000, reason: string = ""): Frame =
  ## Create a close frame with optional code and reason.
  var payload: seq[byte]
  if code != 0:
    payload = newSeq[byte](2 + reason.len)
    payload[0] = byte((code shr 8) and 0xFF)
    payload[1] = byte(code and 0xFF)
    if reason.len > 0:
      copyMem(addr payload[2], addr reason[0], reason.len)
  Frame(
    fin: true,
    opcode: opClose,
    masked: false,
    payload: payload,
  )

proc pingFrame*(data: string = ""): Frame =
  Frame(
    fin: true,
    opcode: opPing,
    masked: false,
    payload: cast[seq[byte]](data)
  )

proc pongFrame*(data: seq[byte]): Frame =
  Frame(
    fin: true,
    opcode: opPong,
    masked: false,
    payload: data
  )

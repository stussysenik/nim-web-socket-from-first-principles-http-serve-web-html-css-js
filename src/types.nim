## Shared types and error definitions for the WebSocket server.
##
## All types used across modules live here to avoid circular imports.

type
  ConnectionId* = uint64

  ## WebSocket opcodes as defined in RFC 6455 Section 5.2
  Opcode* = enum
    opContinuation = 0x0
    opText = 0x1
    opBinary = 0x2
    opClose = 0x8
    opPing = 0x9
    opPong = 0xA

  ## A parsed WebSocket frame.
  Frame* = object
    fin*: bool          ## Is this the final fragment?
    rsv1*, rsv2*, rsv3*: bool  ## Reserved bits (must be 0)
    opcode*: Opcode
    masked*: bool       ## Was the payload masked? (client frames must be)
    payload*: seq[byte]

  ## Result of attempting to parse bytes into a frame.
  FrameParseResult* = object
    frame*: Frame
    bytesConsumed*: int

  ## Errors that can occur during frame parsing.
  FrameParseError* = enum
    errIncomplete = "incomplete frame: need more bytes"
    errReservedBits = "reserved bits set (RSV1/2/3 must be 0)"
    errUnknownOpcode = "unknown opcode value"
    errUnmaskedClientFrame = "client frame arrived without masking"
    errTooLarge = "frame payload exceeds maximum size"
    errInvalidCloseCode = "invalid close code"

  ## A parsed HTTP request. Stateless: no internal state.
  HttpRequest* = object
    httpMethod*: string
    path*: string
    headers*: seq[(string, string)]  ## Preserves insertion order
    body*: string

  ## Errors during HTTP parsing.
  HttpParseError* = enum
    errNone = ""
    errBadRequestLine = "malformed request line"
    errBadHeader = "malformed header"
    errIncompleteHeaders = "headers not fully received"
    errHttpTooLarge = "request exceeds maximum size"

  ## State tracked per connected client.
  ConnectionState* = object
    id*: ConnectionId
    isWebSocket*: bool
    recvBuf*: seq[byte]

  ## A cursor position sent by a client.
  Cursor* = object
    x*: float
    y*: float

## Constants from RFC 6455
const
  WebSocketGuid* = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
  MaxFrameSize* = 1_048_576   ## 1 MB max payload
  MaxHttpRequestSize* = 65_536 ## 64 KB max HTTP request
  RecvBufferSize* = 65_536     ## Per-connection recv buffer

## Convert an Opcode enum value to its 4-bit representation.
proc opcodeToByte*(op: Opcode): byte =
  case op:
  of opContinuation: 0x0
  of opText: 0x1
  of opBinary: 0x2
  of opClose: 0x8
  of opPing: 0x9
  of opPong: 0xA

## Convert a 4-bit value to an Opcode enum.
## Returns opText for unknown values (caller should check).
proc byteToOpcode*(b: byte): Opcode =
  case b and 0x0F:
  of 0x0: opContinuation
  of 0x1: opText
  of 0x2: opBinary
  of 0x8: opClose
  of 0x9: opPing
  of 0xA: opPong
  else: opText  # caller validates

proc `$`*(f: Frame): string =
  result = "Frame(fin=" & $f.fin & ", opcode=" & $f.opcode &
    ", masked=" & $f.masked &
    ", payload_len=" & $f.payload.len & ")"



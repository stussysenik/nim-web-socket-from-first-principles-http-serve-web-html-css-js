## Stateless HTTP request parser.
##
## Pure function: given raw bytes, returns parsed HttpRequest or error.
## No internal mutable state. The caller manages the recv buffer.

import strutils
from types import HttpRequest, HttpParseError, errNone, errHttpTooLarge, MaxHttpRequestSize

proc parseHttpRequest*(data: ptr UncheckedArray[byte], length: int): tuple[req: HttpRequest, err: HttpParseError] =
  ## Parse raw HTTP request bytes into an HttpRequest.
  ## Returns the parsed request or an error. If the request is
  ## incomplete (no \r\n\r\n found), returns errIncompleteHeaders.

  if length > MaxHttpRequestSize:
    result.err = errHttpTooLarge
    return

  result.err = errIncompleteHeaders

  # Convert bytes to string for header parsing
  var text = newString(length)
  for i in 0 ..< length:
    text[i] = char(data[i])

  # Find header/body separator
  let sep = text.find("\r\n\r\n")
  if sep == -1:
    return

  let headerSection = text[0 ..< sep]
  result.req.body = if sep + 4 < text.len: text[sep + 4 .. ^1] else: ""

  # Split into lines
  let lines = headerSection.split("\r\n")
  if lines.len == 0:
    result.err = errBadRequestLine
    return

  # Parse request line: METHOD /path HTTP/1.1
  let parts = lines[0].split(' ')
  if parts.len < 3:
    result.err = errBadRequestLine
    return

  result.req.httpMethod = parts[0]
  result.req.path = parts[1]
  result.req.headers = @[]

  # Parse headers
  for i in 1 ..< lines.len:
    let line = lines[i]
    let colon = line.find(':')
    if colon == -1:
      result.err = errBadHeader
      return
    let key = line[0 ..< colon].strip()
    let value = line[colon + 1 .. ^1].strip()
    result.req.headers.add((key, value))

  result.err = errNone

proc getHeader*(req: HttpRequest, name: string, caseSensitive: bool = false): string =
  for (k, v) in req.headers:
    if caseSensitive:
      if k == name: return v
    else:
      if k.toLowerAscii() == name.toLowerAscii(): return v
  return ""

proc parseOk*(err: HttpParseError): bool =
  ## Check if parse was successful (error is errNone).
  err == errNone


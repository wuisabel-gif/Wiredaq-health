import strformat

const
  Magic* = [byte(0x57), byte(0x44)]
  Version* = byte(1)
  MsgSampleBlock* = byte(1)
  MsgHeartbeat* = byte(2)
  HeaderSize* = 24
  CrcSize* = 2
  MaxPacketBytes* = 256

type
  DecodeKind* = enum
    dkOk,
    dkNeedMore,
    dkBadMagic,
    dkBadVersion,
    dkBadMsgType,
    dkBadLength,
    dkCrcMismatch

  WirePacket* = object
    msgType*: byte
    nodeId*: uint16
    seq*: uint32
    tNodeUs*: uint64
    sampleRateHz*: uint32
    channelCount*: byte
    sampleCount*: byte
    frameLen*: int

  DecodeResult* = object
    kind*: DecodeKind
    packet*: WirePacket
    expectedCrc*: uint16
    foundCrc*: uint16
    message*: string

proc u16le(data: openArray[byte], offset: int): uint16 =
  result = uint16(data[offset]) or (uint16(data[offset + 1]) shl 8)

proc u32le(data: openArray[byte], offset: int): uint32 =
  result = uint32(data[offset]) or
    (uint32(data[offset + 1]) shl 8) or
    (uint32(data[offset + 2]) shl 16) or
    (uint32(data[offset + 3]) shl 24)

proc u64le(data: openArray[byte], offset: int): uint64 =
  result = 0'u64
  for i in 0 ..< 8:
    result = result or (uint64(data[offset + i]) shl (8 * i))

proc crc16CcittFalse*(data: openArray[byte]): uint16 =
  var crc = uint16(0xFFFF)
  for b in data:
    crc = crc xor (uint16(b) shl 8)
    for _ in 0 ..< 8:
      if (crc and 0x8000'u16) != 0:
        crc = (crc shl 1) xor 0x1021'u16
      else:
        crc = crc shl 1
  result = crc

proc impliedFrameLen*(channelCount, sampleCount: byte): int =
  HeaderSize + int(channelCount) * int(sampleCount) * 2 + CrcSize

proc decodeFrame*(frame: openArray[byte]): DecodeResult =
  if frame.len < HeaderSize + CrcSize:
    return DecodeResult(kind: dkNeedMore, message: "frame shorter than header + CRC")
  if frame.len > MaxPacketBytes:
    return DecodeResult(kind: dkBadLength, message: &"frame exceeds {MaxPacketBytes} bytes")
  if frame[0] != Magic[0] or frame[1] != Magic[1]:
    return DecodeResult(kind: dkBadMagic, message: "missing WD magic")
  if frame[2] != Version:
    return DecodeResult(kind: dkBadVersion, message: &"unsupported version {frame[2]}")
  if frame[3] != MsgSampleBlock and frame[3] != MsgHeartbeat:
    return DecodeResult(kind: dkBadMsgType, message: &"unsupported msg_type {frame[3]}")

  let channelCount = frame[22]
  let sampleCount = frame[23]
  let expectedLen = impliedFrameLen(channelCount, sampleCount)
  if frame.len != expectedLen:
    return DecodeResult(
      kind: dkBadLength,
      message: &"header implies {expectedLen} bytes, got {frame.len}"
    )

  let found = u16le(frame, frame.len - CrcSize)
  let expected = crc16CcittFalse(frame[0 ..< frame.len - CrcSize])
  if found != expected:
    return DecodeResult(
      kind: dkCrcMismatch,
      expectedCrc: expected,
      foundCrc: found,
      message: &"CRC mismatch: expected 0x{expected:04X}, found 0x{found:04X}"
    )

  result.kind = dkOk
  result.packet = WirePacket(
    msgType: frame[3],
    nodeId: u16le(frame, 4),
    seq: u32le(frame, 6),
    tNodeUs: u64le(frame, 10),
    sampleRateHz: u32le(frame, 18),
    channelCount: channelCount,
    sampleCount: sampleCount,
    frameLen: frame.len
  )

proc hexToBytes*(hex: string): seq[byte] =
  var cleaned = ""
  for c in hex:
    if c notin {' ', '\n', '\r', '\t', '_'}:
      cleaned.add(c)

  if cleaned.len mod 2 != 0:
    raise newException(ValueError, "hex string must contain an even number of digits")

  result = @[]
  var i = 0
  while i < cleaned.len:
    result.add(byte(parseHexInt(cleaned[i .. i + 1])))
    i += 2

proc bytesFromString*(data: string): seq[byte] =
  result = newSeq[byte](data.len)
  for i, c in data:
    result[i] = byte(ord(c))

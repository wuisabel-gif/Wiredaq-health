import tables

import ./protocol

type
  NodeHealth* = object
    nodeId*: uint16
    packets*: int
    samples*: int
    firstSeq*: uint32
    lastSeq*: uint32
    firstTNodeUs*: uint64
    lastTNodeUs*: uint64
    declaredSampleRateHz*: uint32

  HealthReport* = object
    framesSeen*: int
    validFrames*: int
    crcFailures*: int
    framingErrors*: int
    resyncBytes*: int
    droppedPackets*: int
    reorderedPackets*: int
    timestampErrors*: int
    maxFrameBytes*: int
    nodes*: Table[uint16, NodeHealth]

proc initHealthReport*(): HealthReport =
  result.nodes = initTable[uint16, NodeHealth]()

proc isHealthy*(report: HealthReport): bool =
  report.validFrames > 0 and
    report.crcFailures == 0 and
    report.framingErrors == 0 and
    report.droppedPackets == 0 and
    report.reorderedPackets == 0 and
    report.timestampErrors == 0

proc ingestPacket*(report: var HealthReport, packet: WirePacket) =
  report.framesSeen += 1
  report.validFrames += 1
  report.maxFrameBytes = max(report.maxFrameBytes, packet.frameLen)

  if not report.nodes.hasKey(packet.nodeId):
    report.nodes[packet.nodeId] = NodeHealth(
      nodeId: packet.nodeId,
      packets: 0,
      samples: 0,
      firstSeq: packet.seq,
      lastSeq: packet.seq,
      firstTNodeUs: packet.tNodeUs,
      lastTNodeUs: packet.tNodeUs,
      declaredSampleRateHz: packet.sampleRateHz
    )

  var node = report.nodes[packet.nodeId]

  if node.packets > 0:
    let expectedSeq = node.lastSeq + 1'u32
    if packet.seq > expectedSeq:
      report.droppedPackets += int(packet.seq - expectedSeq)
    elif packet.seq < expectedSeq:
      report.reorderedPackets += 1

    if packet.tNodeUs < node.lastTNodeUs:
      report.timestampErrors += 1

  node.packets += 1
  node.samples += int(packet.sampleCount)
  node.lastSeq = packet.seq
  node.lastTNodeUs = packet.tNodeUs
  if packet.sampleRateHz != 0:
    node.declaredSampleRateHz = packet.sampleRateHz

  report.nodes[packet.nodeId] = node

proc ingestDecode*(report: var HealthReport, decoded: DecodeResult) =
  case decoded.kind
  of dkOk:
    report.ingestPacket(decoded.packet)
  of dkCrcMismatch:
    report.framesSeen += 1
    report.crcFailures += 1
  of dkNeedMore:
    discard
  else:
    report.framesSeen += 1
    report.framingErrors += 1

proc scanStream*(data: openArray[byte]): HealthReport =
  result = initHealthReport()
  var pos = 0

  while pos < data.len:
    if pos + 1 >= data.len:
      result.resyncBytes += data.len - pos
      break

    if data[pos] != Magic[0] or data[pos + 1] != Magic[1]:
      result.resyncBytes += 1
      pos += 1
      continue

    if pos + HeaderSize > data.len:
      result.framingErrors += 1
      break

    let channelCount = data[pos + 22]
    let sampleCount = data[pos + 23]
    let frameLen = impliedFrameLen(channelCount, sampleCount)
    if frameLen > MaxPacketBytes or frameLen < HeaderSize + CrcSize:
      result.framingErrors += 1
      result.resyncBytes += 1
      pos += 1
      continue

    if pos + frameLen > data.len:
      result.framingErrors += 1
      break

    result.ingestDecode(decodeFrame(data[pos ..< pos + frameLen]))
    pos += frameLen

proc scanRawLog*(data: openArray[byte]): HealthReport =
  result = initHealthReport()
  var pos = 0

  while pos < data.len:
    if pos + 2 > data.len:
      result.framingErrors += 1
      break

    let frameLen = int(uint16(data[pos]) or (uint16(data[pos + 1]) shl 8))
    pos += 2

    if frameLen <= 0 or frameLen > MaxPacketBytes:
      result.framingErrors += 1
      break

    if pos + frameLen > data.len:
      result.framingErrors += 1
      break

    result.ingestDecode(decodeFrame(data[pos ..< pos + frameLen]))
    pos += frameLen

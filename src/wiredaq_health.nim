import algorithm, os, parseopt, sequtils, strformat, strutils, tables

import wiredaq_healthpkg/health
import wiredaq_healthpkg/protocol

const Usage = """
WireDAQ Health

Usage:
  wiredaq_health --hex <frame_hex>
  wiredaq_health --stream <file>
  wiredaq_health --raw-log <file>

Options:
  --hex       Decode one WireDAQ frame from a hex string.
  --stream    Scan a raw byte stream for WD-framed packets.
  --raw-log   Read a WireDAQ length-prefixed raw log (.wdlog).
  --json      Emit a simple JSON report.
  --help      Show this message.
"""

type InputMode = enum
  imNone,
  imHex,
  imStream,
  imRawLog

proc pct(part, whole: int): float =
  if whole == 0:
    0.0
  else:
    float(part) * 100.0 / float(whole)

proc nodeRateEstimate(node: NodeHealth): string =
  if node.lastTNodeUs <= node.firstTNodeUs or node.samples <= 1:
    return "n/a"
  let elapsedS = float(node.lastTNodeUs - node.firstTNodeUs) / 1_000_000.0
  if elapsedS <= 0:
    return "n/a"
  result = &"{float(node.samples - 1) / elapsedS:.2f}"

proc printText(report: HealthReport) =
  let status = if report.isHealthy: "OK" else: "WARN"
  echo "WireDAQ Health Report"
  echo "status: ", status
  echo "frames_seen: ", report.framesSeen
  echo "valid_frames: ", report.validFrames
  echo "crc_failures: ", report.crcFailures
  echo "framing_errors: ", report.framingErrors
  echo "resync_bytes: ", report.resyncBytes
  echo "dropped_packets: ", report.droppedPackets
  echo "reordered_packets: ", report.reorderedPackets
  echo "timestamp_errors: ", report.timestampErrors
  echo "max_frame_bytes: ", report.maxFrameBytes
  echo &"drop_rate: {pct(report.droppedPackets, report.validFrames + report.droppedPackets):.4f}%"
  echo ""

  let textIds = report.nodes.keys.toSeq.sorted
  for nodeId in textIds:
    let node = report.nodes[nodeId]
    echo "Node ", node.nodeId
    echo "  packets: ", node.packets
    echo "  samples: ", node.samples
    echo "  first_seq: ", node.firstSeq
    echo "  last_seq: ", node.lastSeq
    echo "  first_t_node_us: ", node.firstTNodeUs
    echo "  last_t_node_us: ", node.lastTNodeUs
    echo "  declared_sample_rate_hz: ", node.declaredSampleRateHz
    echo "  estimated_sample_rate_hz: ", nodeRateEstimate(node)

proc printJson(report: HealthReport) =
  let status = if report.isHealthy: "OK" else: "WARN"
  echo "{"
  echo &"  \"status\": \"{status}\","
  echo &"  \"frames_seen\": {report.framesSeen},"
  echo &"  \"valid_frames\": {report.validFrames},"
  echo &"  \"crc_failures\": {report.crcFailures},"
  echo &"  \"framing_errors\": {report.framingErrors},"
  echo &"  \"resync_bytes\": {report.resyncBytes},"
  echo &"  \"dropped_packets\": {report.droppedPackets},"
  echo &"  \"reordered_packets\": {report.reorderedPackets},"
  echo &"  \"timestamp_errors\": {report.timestampErrors},"
  echo &"  \"max_frame_bytes\": {report.maxFrameBytes},"
  echo "  \"nodes\": ["
  let ids = report.nodes.keys.toSeq.sorted
  if ids.len > 0:
    for i in 0 .. ids.high:
      let nodeId = ids[i]
      let node = report.nodes[nodeId]
      let comma = if i == ids.high: "" else: ","
      echo "    {"
      echo &"      \"node_id\": {node.nodeId},"
      echo &"      \"packets\": {node.packets},"
      echo &"      \"samples\": {node.samples},"
      echo &"      \"first_seq\": {node.firstSeq},"
      echo &"      \"last_seq\": {node.lastSeq},"
      echo &"      \"first_t_node_us\": {node.firstTNodeUs},"
      echo &"      \"last_t_node_us\": {node.lastTNodeUs},"
      echo &"      \"declared_sample_rate_hz\": {node.declaredSampleRateHz},"
      echo &"      \"estimated_sample_rate_hz\": \"{nodeRateEstimate(node)}\""
      echo &"    }}{comma}"
  echo "  ]"
  echo "}"

proc main() =
  var mode = imNone
  var value = ""
  var pending = imNone
  var asJson = false

  for kind, key, val in getopt():
    case kind
    of cmdLongOption:
      case key
      of "hex":
        mode = imHex
        if val.len > 0:
          value = val
        else:
          pending = imHex
      of "stream":
        mode = imStream
        if val.len > 0:
          value = val
        else:
          pending = imStream
      of "raw-log":
        mode = imRawLog
        if val.len > 0:
          value = val
        else:
          pending = imRawLog
      of "json":
        asJson = true
      of "help":
        echo Usage
        return
      else:
        quit("unknown option: --" & key, 2)
    of cmdArgument:
      if pending != imNone:
        mode = pending
        value = key
        pending = imNone
      elif mode == imNone:
        mode = imStream
        value = key
    of cmdShortOption:
      quit("short options are not supported; use --help", 2)
    of cmdEnd:
      discard

  if mode == imNone or value.len == 0:
    echo Usage
    quit(2)

  var report = initHealthReport()
  case mode
  of imHex:
    report.ingestDecode(decodeFrame(hexToBytes(value)))
  of imStream:
    report = scanStream(bytesFromString(readFile(value)))
  of imRawLog:
    report = scanRawLog(bytesFromString(readFile(value)))
  of imNone:
    discard

  if asJson:
    printJson(report)
  else:
    printText(report)

when isMainModule:
  main()

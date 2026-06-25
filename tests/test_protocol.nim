import tables, unittest

import wiredaq_healthpkg/health
import wiredaq_healthpkg/protocol

const MinimalFrameHex = "574401010100000000000000000000000000e80300000101e803b5a7"

suite "WireDAQ protocol":
  test "CRC check value matches WireDAQ schema":
    check crc16CcittFalse(bytesFromString("123456789")) == 0x29B1'u16

  test "decode minimal golden frame":
    let decoded = decodeFrame(hexToBytes(MinimalFrameHex))
    check decoded.kind == dkOk
    check decoded.packet.nodeId == 1'u16
    check decoded.packet.seq == 0'u32
    check decoded.packet.sampleRateHz == 1000'u32
    check decoded.packet.channelCount == 1
    check decoded.packet.sampleCount == 1
    check decoded.packet.frameLen == 28

  test "stream scanner sees valid frame":
    let report = scanStream(hexToBytes(MinimalFrameHex))
    check report.isHealthy
    check report.validFrames == 1
    check report.nodes[1'u16].samples == 1

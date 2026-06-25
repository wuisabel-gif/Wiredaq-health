# WireDAQ Health

WireDAQ Health is a small Nim command-line tool for checking whether a WireDAQ
telemetry capture looks healthy.

It is a companion project to the main
[WireDAQ](https://github.com/wuisabel-gif/WireDAQ) repository. WireDAQ defines
the simulator, packet format, golden vectors, firmware codec, and Rust/Lua
scenario backend; WireDAQ Health consumes that same wire format and focuses only
on diagnostics for captured or live telemetry streams.

It understands the current WireDAQ frame contract:

- `WD` magic bytes
- protocol version `1`
- `SAMPLE_BLOCK` and `HEARTBEAT` message types
- 24-byte little-endian header
- `CRC-16/CCITT-FALSE`
- 256-byte maximum frame size
- raw logs written as `uint16 little-endian length` followed by frame bytes

## Why this exists

When MicroDAQ or a simulated DAQ backend starts streaming high-rate raw data, the
first debugging question is simple:

```text
is the stream healthy?
```

This tool answers that by checking framing, CRCs, sequence gaps, reordering,
timestamp monotonicity, packet size, per-node packet counts, and rough sample-rate
estimates.

## Usage

Decode a WireDAQ raw log:

```bash
nimble run wiredaq_health -- --raw-log out/capture.wdlog
```

Scan a raw byte stream for frames:

```bash
nimble run wiredaq_health -- --stream capture.bin
```

Check one frame from a hex string:

```bash
nimble run wiredaq_health -- --hex 574401010100000000000000000000000000e80300000101e803b5a7
```

Build a standalone binary:

```bash
nimble build
./wiredaq_health --help
```

## Example Output

```text
WireDAQ Health Report
status: OK
frames_seen: 1
valid_frames: 1
crc_failures: 0
framing_errors: 0
resync_bytes: 0
dropped_packets: 0
reordered_packets: 0
timestamp_errors: 0
max_frame_bytes: 28

Node 1
  packets: 1
  samples: 1
  first_seq: 0
  last_seq: 0
  first_t_node_us: 0
  last_t_node_us: 0
  declared_sample_rate_hz: 1000
```

## Project Shape

```text
Wiredaq-health/
  wiredaq_health.nimble
  src/
    wiredaq_health.nim       CLI entrypoint
    wiredaq_healthpkg/
      protocol.nim           WireDAQ frame decode + CRC
      health.nim             stream health checks
  tests/
    test_protocol.nim
```

## Current Scope

This is intentionally a diagnostic tool, not a replacement for WireDAQ. It
consumes the existing wire format and reports whether captured telemetry appears
usable.

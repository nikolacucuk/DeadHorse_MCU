# 10 Mb/s Manchester Codec

Publication note: verification paths were relocated; historical results below
are not fresh evidence for the changed tooling. Raw runs remain local.

`deadhorse-mcu:ip:manch_10mbps_codec:0.1.0` is an experimental,
synthesizable Manchester TX/RX codec for a nominal 10 Mb/s bit stream. It is a
digital coding block, not a complete Ethernet or 10BASE-T IP.

The `manch` prefix is a concise project abbreviation for Manchester.

It does not provide Ethernet framing or MAC functions, clock recovery, link
pulses, a differential line driver/receiver, isolation, magnetics, pad cells,
or a board wrapper. Its single-bit logic-level ports are not intended to
connect directly to an RJ45 or transformer. The GF180 `fd_io` electrical path
and passive network remain unaudited; no link or standards-compliance claim is
made.

## RTL contract

- `CLOCKS_PER_BIT` defaults to 4, corresponding to a 40 MHz codec clock and
  10 Mb/s symbols. It must be a positive multiple of four.
- IEEE 802.3 Manchester polarity is used: bit `1` is low-to-high within the
  bit cell; bit `0` is high-to-low.
- TX accepts one bit per bit cell using `tx_valid_i`/`tx_ready_o`.
  `tx_last_i` marks the final bit. A missing next bit before a non-final
  symbol's boundary aborts the stream and pulses `tx_abort_o`.
- RX expects `rx_active_i` and `rx_line_i` synchronous to `clk_i`.
  `rx_active_i` must assert at the first bit-cell boundary. A valid decoded
  bit produces a one-cycle `rx_bit_valid_o` pulse; pairs with equal values at
  the two sample points pulse `rx_error_o`. When activity falls, RX emits one
  `rx_frame_end_o`; it also reports truncation only if the first sample was
  seen and the second sample is still pending. Partial activity before the
  first sample or after the second sample is not necessarily flagged as an
  error.
- RX has no backpressure. Its source must not exceed one bit per configured
  bit cell.

The synchronous RX boundary is deliberate: clock/data recovery from a raw,
asynchronous GPIO input is not implemented. A future analog/electrical
front-end and clock-recovery design must establish that boundary.

## Layout

- `src/` — synthesizable SystemVerilog codec.
- `docs/` — architecture and explicit feasibility limitations.
- `test/` — Cocotb golden-vector and timing tests.
- `test_sim/` — small self-checking SystemVerilog smoke test.
- `formal/` — SymbiYosys safety properties and reachability covers.
- `manch_10mbps_codec.core` — standalone FuseSoC core descriptor.

## Validation

The comprehensive Cocotb campaign was captured with the shared freshness
recorder. From the repository root, an individual profile is run with:

```powershell
python tools\verification\ip_cocotb.py run --spec `
  tools\verification\specs\manch_10mbps_codec-verilator-c4-s1-always-spec.json
```

The frozen specs are the authoritative commands/configuration records. The
Verilator matrix is `CLOCKS_PER_BIT=4,8,12,16` × seeds `1,7,12345` × profiles
`always,alternating,stall1,stall8,stall64,random` (72 unique builds/XMLs/VCDs).
The profiles vary inter-frame TX offer gaps; the codec has no downstream
ready input, so these are not sink-backpressure tests. At the 25 ns test clock,
only `CLOCKS_PER_BIT=4` is nominally 10 Mb/s; the other supported values check
parameterized cell timing. A C=4 Icarus cross-simulator run covers the same
11 architectural cases.

The dedicated `verilator-mmio` profile uses the actual endpoint-6 packet/MMIO
endpoint plus codec under internal digital loopback. Its ordered source list is
`soc_config_pkg.sv`, `soc_sync_fifo.sv`, `soc_packet_link_endpoint.sv`,
`soc_stream_mmio_endpoint.sv`, codec RTL and `tb_manch_mmio_codec.sv`.
It checks TX/RX FIFO fill, full/empty errors, natural RX overflow/drop,
16-bit drop-counter saturation, simultaneous RX arrival and MMIO pop, and
held response-flit stability/order. It is a composition adapter test, not a
mesh or full-SoC test. A separate negative-configuration suite checks that
`CLOCKS_PER_BIT=0,1,2,3,5,6,7` fail with the documented RTL `$error`.

Historical measured recorder result: **75/75 profiles PASS_FRESH** and **812/812 Cocotb
testcase executions passed** (`TESTS=812 PASS=812 FAIL=0 SKIP=0` from the 75
actual XMLs): 72 Verilator codec profiles × 11 cases (792), one Icarus
profile × 11 cases, one invalid-configuration test, and eight MMIO tests.
There were no skips or functional codec RTL fixes. The 327-bin registry has
325 runnable bins: current package-profile witnesses close 323 native/adapter
bins, while two parent-owned real-mesh bins await a fresh recorder capture
against the frozen registry. Two separate limits remain blocked: unapproved
internal-state fault injection and unimplemented Ethernet MAC/PHY/electrical
product scope. See
`docs/verification/manch_10mbps_codec-cocotb-plan.md`, the requirements
registry, and per-profile `*-spec.json` files for the exact cases, commands,
XML paths, run IDs, UTC times, fingerprints and blockers.

Verilator profiles write VCD (not FST) at
`test/sim_build/<RUN_TAG>/trace.vcd`; `CODEC_VCD=1` selects explicit VCD
support, avoiding the pinned container's unavailable zlib headers required by
FST. Each capture sets `FRESH_BUILD=1`, uses `-j2`, and isolates build/XML/
witness/wave paths by `RUN_TAG`. The codec source list is the DUT RTL and its
flat-port wrapper; the MMIO source order is listed above. The helper is
`tools/dev/wafer_shell.ps1` in the `deadhorse_mcu` container's pinned
`/workspace/asic/shell.nix` environment (Verilator 5.046, Cocotb 2.0.1,
Python 3.13.13 and GCC 15.2.0).

Formal collateral is bounded/safety-focused. Passing simulation and formal
checks validates only the digital codec contract described here; it does not
validate 10BASE-T electrical behavior or Ethernet interoperability.

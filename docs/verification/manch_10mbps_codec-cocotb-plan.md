# Manchester codec: comprehensive Cocotb verification plan

Historical candidate-IP campaign contract, not the current native ASIC
composition. See [evidence policy and scope](../verification-policy.md).

Planning only, 2026-11-14. Apply [shared policy](verification-policy.md).
`docs/verification/manch_10mbps_codec-cocotb-plan.md`.
No current simulation or proof pass is claimed.

## Scope and inventory

The sole source DUT is
[manch_10mbps_codec.sv](../../hw/ip/manch_10mbps_codec/src/manch_10mbps_codec.sv).
Its TX FSM/count/bit/last registers and RX active/phase/sample/error registers
are all assigned below. Reuse the flat `test/tb_manch_10mbps_codec.sv`,
Makefile and four existing tests:
polarity/timing, contiguous bits/underrun, RX/frame end, malformed/truncated.
The wrapper fixes CLOCKS_PER_BIT=4: parameterize it before claiming other
ratios. `test_sim` SV smoke and formal harness are complementary evidence,
not additional Cocotb feature passes.

SoC uses CLOCKS_PER_BIT=4 at 40 MHz (10 Mb/s), stream width 1, depth-4 FIFO,
endpoint 6 and MMIO `0x40004000`. `tx_last_i=1` on every offered bit,
RX activity/line loop back TX enable/line internally.
No external Ethernet line, MAC, clock recovery, framing, link pulses,
analog front end, magnetics or compliant 10BASE-T implementation is present.
Those product aspirations remain blocked/separate; do not add simulated
Ethernet frames and present them as feature closure of nonexistent hardware.

## Independent models, stimulus and scoreboards

Pure Python golden Manchester model encodes 1 as low/high and 0 as high/low,
each half exactly C/2 system clocks. Validate manually reviewed one-bit,
00/01/10/11 and asymmetric byte vectors. Model symbol-level handshakes
independently from DUT enum/counter implementation.
TX scoreboard queues accepted `(bit,last,epoch)` and checks every output
cycle, readiness boundary, enable duration, final/abort classification.
RX BFM independently drives synchronous activity and line; decoded-bit deque
checks sampling contract, valid/end/error pulse counts and timing.
Do not rely only on loopback or copy RTL sample arithmetic as sole oracle:
check documented sample locations against fixed timestamped vectors.

Enforce stable offered bit/last until valid/ready transfer. Test early
offer held until boundary and late offer missing that boundary separately.
Bound waits by frame length and C; drive before sampling edge and observe
after settling. Track TX/RX independence, overlapping pulses and reset epochs.

## Requirement matrix

| ID | Test stimulus, independent assertions and mandatory bins |
|---|---|
| MC01 | Reset idle and at each TX/RX phase: enable/line/abort/valid/error/end cleared, ready suppressed while reset asserted and returns correctly; assert asynchronous reset between clocks, release before/at defined edge, clean restart with active input held. |
| MC02 | Final single bit 0/1: full C clocks, exact C/2 half levels, no abort, idle line 0, enable boundary and no spurious RX event without activity. Hold valid/last high through terminal boundary to verify next frame starts only on legal idle acceptance. |
| MC03 | All four adjacent bit pairs and lengths 1,2,3,7,8,31,64: continuous nonfinal chain ending final; no extra idle gap, one accept per cell, correct same-boundary next bit. Readiness low in first half/ordinary second half and high only at permitted last cycle/nonfinal condition. |
| MC04 | Offer before ready, hold payload, exact-boundary offer, missing next bit and one-cycle-late offer: underrun abort exactly once, completed preceding symbol preserved, idle recovery and clean new frame. Final symbol never underruns even with no next bit; last changes after acceptance cannot alter active symbol. |
| MC05 | RX 0/1 cells, all pairs, asymmetric frame and long runs: synchronous active rises at documented cell boundary, exactly one decode per valid pair, first-cycle alignment, correct bit/valid timing, phase wrap and no output while inactive. |
| MC06 | Invalid sampled pairs 00 and 11 at every frame position: error one cycle, no decoded bit, subsequent valid cells recover without reset. Glitches outside sample positions versus at first/second sample: characterize intentional sample-only validation; don't promise complete waveform monitoring. |
| MC07 | Drop activity at every phase 0..C-1: frame_end exactly once on active fall; truncated error exactly when first sample pending. RTL does not flag every partial cell (before first sample/after second); record precise behavior and resolve any broader documentation requirement, rather than claim all truncations caught. Repeated inactive cycles must not repeat end/error. |
| MC08 | Activity asserted without valid transition, empty/one-cycle activity, immediate new activity after end; line constant, malformed then valid, reset while first sample pending; no old first-half state or frame_end leaks into new frame. |
| MC09 | Concurrent unrelated TX/RX sequences and independent error injection; TX underrun with valid RX, malformed RX with successful TX, final TX and RX end coincident. Expected valid/end/error/abort coincidences checked, not globally assumed mutually exclusive. |
| MC10 | Parameter matrix C=4,8,12,16 (includes non-power-of-two count), full deployed matrix and focused transitions at others; pulse duration, counters/phase wraps and reference rate `clk/C`. Invalid C=0,1,2,3,5,6,7 fail preflight/elaboration; DUT uses `$error`, so runner must not misreport a zero-test build as a functional pass. |
| MC11 | Fault injection only if explicitly approved: unused/default TX state recovery separate from legal stimulus coverage. All legally reachable TX state transitions and RX phase/sample/active paths require observable witnesses; internal forced-state hits cannot replace normal behavior tests. |

## Functional coverage and parameter workload

Expand bins: TX bit 0/1 x final/nonfinal x first/middle/last symbol;
adjacent pairs 00/01/10/11; length classes; ready offer early/exact/late;
abort/end/reset at each phase; RX sampled pair 00/01/10/11;
truncation before/between/after samples; C tuple x sample/half/frame boundary.
Cross only legal combinations and give evidence for impossible ones.
Separately report pulse assertions, symbol counts and actual covered bins.
100% means every approved bin is asserted by a fresh pass, not just hit.

Directed vectors first, then seeds 1,7,12345: 256 frames/seed/C with lengths
1..64, all bit patterns mixed, separately bounded malformed/truncated traffic
and scheduled underruns. Persist actual schedule and input sequence. At C=4
40 MHz nominal digital rate is 10 Mb/s; C>4 at fixed 40 MHz is slower.
Do not market parameter sweeps as still 10 Mb/s or electrical qualification.

## SoC integration matrix

| ID | Test and coverage |
|---|---|
| MS01 | Actual MMIO TX writes at +8 accept low data bit; upper 31 bits do not become additional symbols. For 0/1 and asymmetric sequences, loopback -> RX +4 returns bit zero-extended to 32 bits, exactly once and in order. |
| MS02 | Deployed tx_last hardwired 1: repeated one-bit frames with required idle/active boundaries; decode last sample and frame-end correctly. No underrun/continuous-frame feature claim from this binding; MC03/MC04 cover native capabilities separately. |
| MS03 | Fill/drain real depth-4 TX/RX FIFOs, full/empty statuses/errors, RX overload/drop saturation, simultaneous RX arrival and MMIO pop, backpressured response flits. Count accepted TX, emitted symbols, decoded RX, queued RX, consumed RX and drops separately. |
| MS04 | Endpoint6 and correct address/tag fields, packet version/reserved/type/offset invalid cases, no unintended mutation; expose actual alias/mask behavior as decision. Mesh contention with other peripherals and requests from both MCU endpoint IDs; reset with held MMIO response and codec active, then fresh service. |
| MS05 | Source-binding check ensures internal loopback, no fabricated external PHY/pad drive. Ethernet framing, clock recovery and electrical features remain OUT_OF_SCOPE_PRODUCT_BLOCKED, never waived verified. |

## Execution and tracking

Existing commands, none executed during planning:

```powershell
.\tools\dev\wafer_shell.ps1 -Run 'make -C hw/ip/manch_10mbps_codec/test SIM=verilator'
.\tools\dev\wafer_shell.ps1 -Run 'make -C hw/ip/manch_10mbps_codec/test SIM=icarus'
```

Run model vectors -> retained four-case default suite -> expanded native
matrix -> MMIO/SoC integration -> full local report. Cross-simulator deployed
tuple is useful scheduling/X-semantics evidence; do not duplicate feature
counts when the same case passes twice. Trace format/path must be configured
and observed before claimed. Avoid blanket warning suppression in new flows.
Proposed parameter/matrix/coverage selectors are not current commands.

Historical four-case evidence is HISTORICAL_UNVERIFIED until fingerprint
linked; new MC/MS cases NOT_RUN. Blockers are unclear broad truncation claims
and product Ethernet features absent from RTL. Any mismatch remains red until
approved narrow fix or explicit scope decision; never alter oracle to hide it.
After any codec/dependency change rerun all package tuples and its real MMIO
and maintained SoC regression. Use shared per-IP Markdown history/status,
global per-case status, SHA-256 manifest and evidence-based decision log.

# SoC Documentation

The selected native Deadhorse replacement and its open qualification status
are described in [the integration contract](../README.md) and
[the pad map](../../../asic/docs/pad_map.md). It uses integer Ibex plus the
native lite/peripheral subsystem, split performance SRAM and production boot.
SoC/chip-top lint and 26 directed simulation processes pass; full acceptance
is blocked by the missing native USB sampling witness. See the
[current evidence ledger](../../ip/deadhorse_mcu/docs/deadhorse-asic-integration-status.md)
for hashes, commands and remaining qualification limits.
The packet-mesh/RV32E descriptions and counts below are retained history;
they are not evidence for the replacement.

## Reading the native integration by question

```mermaid
flowchart TD
  Q["What changed, and why?"] --> A["Current architecture<br/>composition and ownership"]
  P["Which pad drives or receives?"] --> M["Pad map<br/>pinout, OE/IE and reset intent"]
  B["How is code trusted before execution?"] --> R["Boot/update rationale<br/>CRC, drain, reset and one-shot entry"]
  E["What actually ran?"] --> V["Verification + evidence ledger<br/>counts, fingerprints and blockers"]
```

| Reader question | Start here | Why |
| --- | --- | --- |
| Why not instantiate the whole generated MCU? | [Current architecture](architecture.md#current-one-page-view-composition-rather-than-another-mcu) | Explains selected integer CPU versus native lower subsystem reuse. |
| How are peripherals connected in both directions? | [Pad map](../../../asic/docs/pad_map.md) | Keeps exact pad tables alongside direction/turnaround diagrams. |
| Why can DMA not write executable SRAM at any time? | [Update authority](architecture.md#why-pre-reset-arming-is-necessary) | Explains CPU ownership, captured authority and validation before restart. |
| Why is the aggregate test command still red? | [Current verification](verification.md#current-evidence-what-each-level-answers) | Separates runnable directed evidence from the missing native USB witness. |

## Retained historical documentation map

```mermaid
flowchart LR
  A["Architecture and live RTL map"] --> V["Verification evidence and limits"]
  F["Firmware image and linker layout"] --> A
  T["Simulation harness architecture"] --> V
  H["Formal harness scope"] --> V
```

- [architecture.md](architecture.md) — RTL-derived hierarchy, clock domains, packet/flit ABI, memory/MMIO maps, boot-image format, control flows, mesh topology and logical pads.
- [verification.md](verification.md) — test/coverage matrix, flow diagram, preserved evidence counts, formal depths and verification limits.
- [TODO.md](TODO.md) — tracked work items; checkbox state is maintained separately.
- [testbench architecture](../test/README.md) — Cocotb runners and digital USB host flow.
- [formal harnesses](../formal/README.md) — harness inputs, assumptions, assertion scope, BMC and cover jobs.
- [firmware README](../../../sw/firmware/README.md) — RV32E linker limits and packed MCU2 flash image.

Current recorded evidence is 11 aggregate simulation cases plus one separately selected compiled-firmware case, 7 tooling tests, 6 bounded leaf formal jobs, strict SoC lint at 48 modules, and ASIC black-box elaboration at 69 modules. See [verification](verification.md) for what those results do not establish.

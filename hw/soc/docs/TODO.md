# Connected SoC Work Status

## Native Deadhorse replacement

Status: implemented with directed checks; full acceptance blocked.

- Selected integer Ibex plus emitted native peripheral/lite subsystem; no
  duplicate performance CPU or previous external peripherals.
- Split 16-KiB IMEM/DMEM plus retained 3-KiB SRAM: 36 physical byte-lane macros
  (32 performance + 4 retained). Placement/PDN for the 32 new paths is owned by asic/**.
- Production ROM-backed lite startup, bounded CRC32 A/B/golden flash boot,
  native recovery and executable CPU/DMA quiesce/flush/restart.
- Approved dedicated pad map, six reset inputs, main 8 MHz and USB 48 MHz.
- Align generation, maps/linkers, manifests, Make/config/PDN/SDC and firmware.
- Run full compile/elaboration and required native memory/boot/peripheral tests.

Current evidence: SoC/chip-top lint and 26 frozen-input directed simulation
processes pass. Remaining gate: authenticated native USB sampling witness
and complete native acceptance; CDC/RDC, exhaustive coverage and physical/
electrical sign-off remain open. See [verification.md](verification.md) and
the [evidence ledger](../../ip/deadhorse_mcu/docs/deadhorse-asic-integration-status.md).
The checked items below describe the
historical Riscay/mesh implementation, not completion of this replacement.

### Why the remaining gates are not merged

| Open gate | Reason it cannot be inferred from existing passes |
| --- | --- |
| Authenticated USB sampling witness | A successful packet/ACK at pads does not verify every internal sampling fault-injection case. |
| Exhaustive protocol/reset coverage | The directed fixtures exercise selected useful interleavings, not all offered/accepted transaction orders. |
| CDC/RDC | Accelerated model clocks and reset initialization do not prove physical domain crossings. |
| Macro/pad electrical and timing closure | Functional SRAM/pad connectivity and matching instance lists do not provide setup/hold, power access or USB electrical measurements. |

The intent is to keep evidence honest while retaining useful digital progress,
not to mark the implemented CPU/peripheral composition as absent.

## Completed and checked

- [x] Connected dual cores, native four-phase bridge, 4x2 default XY mesh,
  project-owned two-flit request/response protocol and eight endpoints.
- [x] Four private 1024x8 SRAM macros, serialized 32-bit service, CRC-checked
  external SPI-NOR boot, polled mailboxes and approved `chip_core` pad binding.
- [x] Strict SoC lint/elaboration (48 modules) and ASIC black-box `chip_top`
  elaboration (69 modules), zero emitted warnings/errors, only TIMESCALEMOD
  suppressed.
- [x] Five Verilator/Cocotb tests across mesh/SRAM, integrated real-core
  boot/mailbox, standalone endpoints and standalone host UART; details and
  exact available commands in [verification.md](verification.md).
- [x] Header CRC rejection before new SRAM writes, segment CRC rejection,
  active-SPI reset/abort and valid retry with 256 words per bank; retain
  separate XML results and captured lint/test outputs.
- [x] Implement and test the fixed-size MCU2 image packer/inspector:
  four 1 KiB segments, little-endian CRCs, input limits and explicit errors.
- [x] Register the ordered connected source set in FuseSoC and validate its
  modern lint flow and `flow.py compile deadhorse-mcu` (48 modules).
- [x] Execute the compiled RV32E startup/linker/mailbox smoke image through
  both real cores; verify mailbox and private data-memory markers.
- [x] Add/pass mesh contention/backpressure/reset, four-phase bridge reset and
  handshake, boot-format rejection and injected memory-write-error tests.
- [x] Verify actual integrated UART and QSPI TX/RX through MMIO; synchronize
  QSPI chip-select before permitting the top-level TX FIFO to pop.
- [x] Add actual FIFO/bridge formal harnesses with passing bounded checks
  (24/32 steps) and reached covers; these are not unbounded or SoC-wide proofs.
- [x] Verify integrated USB full-speed control enumeration and default-disabled
  attachment with a project-owned pad-level host model.
- [x] Add/pass actual packet-link bounded TX/RX/backpressure/malformed checks
  and six reached covers using the lock-pinned Slang/Bitwuzla formal shell.
- [x] Validate the maintained formal dispatcher from the base ASIC shell;
  it resolves its pinned frontend/solver shell and all six tasks pass.
- [x] Verify USB bulk OUT/IN through actual host-UART→mesh→USB MMIO, including
  duplicate DATA0 suppression, data toggles/CRCs, NAK retries and SOFs.
- [x] Pass the final seven-runner simulation dispatcher (11 cases) and
  maintained compiled-firmware target (1 case); missing images fail before
  simulation. Seven Python tooling tests also pass.

## Open

- [ ] Close remaining parameter/composition/traffic coverage and qualify CDC
  metastability and physical bundled-data timing beyond behavioral checks.
- [ ] Provision actual flash and validate board operation. USB control/bulk
  and UART/QSPI digital MMIO roundtrips are complete, not board/electrical
  qualification.
- [ ] Establish stronger/unbounded/integrated protocol proofs, including
  fairness/liveness; bounded leaf formal is complete, not these proofs.
- [ ] Implement production firmware and runtime/monitor integration; the
  image packer and FuseSoC lint registration are complete, not these systems.
- [ ] Develop SoC formal harness/properties and port FPGA wrapper/constraints
  and board flow.
- [ ] Run ASIC synthesis/backend, macro/PDN implementation, PnR, GDS, DRC/LVS,
  antenna, IR-drop and timing sign-off; qualify pad/USB/board electrical
  behavior and silicon. The current ASIC target is a temporary 10 MHz CPU/
  system clock plus external 48 MHz USB clock; raise the CPU target only after
  synthesis timing passes.
- [ ] Resolve USB identity and authorization; `ffff:0001` is an unallocated
  lab placeholder and its explicit development enable defaults off.
- [ ] Evaluate Ethernet electrical feasibility separately; Manchester is
  research-only digital loopback, not a MAC or PHY. No IRQ exists; firmware
  polls mailboxes and status.

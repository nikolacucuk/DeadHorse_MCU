# Deadhorse native MCU integration

**Status: partial integration; production qualification blocked.**
The approved replacement for [soc_top.sv](src/soc_top.sv) composes the selected
integer [ibex_top](../ip/deadhorse_mcu/build/asic/asic/ibex_top.sv) with emitted
native Deadhorse lower subsystems, including lite hart, UART/SPI/I2C/QSPI/USB,
GPIO/timers/PWM, DMA and recovery. It does not instantiate the F-enabled whole
MCU or reuse the previous external peripheral/packet-mesh implementation.

## Selected hardware contract

- Main clock 8 MHz; independent USB 48 MHz and AON clock.
- IMEM `0x20000000..0x20003fff`, DMEM `0x20004000..0x20007fff`: 16 KiB each
  (four 1024x32 banks per array, bank = address bits `[13:12]`; DMEM stack top `0x20008000`).
- Retained lite memory at `0x30000000`: 3 KiB, including protected program storage.
- 36 byte-lane OCD 1024x8 SRAM macros total (32 performance at
  `u_memory.u_{imem,dmem}.bank0..3.lane0..3`, 4 retained); immutable ROM is separate.
- CPU/DMA access both performance banks with coordinated executable-update
  quiescence, drain, instruction flush and reset-held restart.
- Update authority is performance software before reset: capture a bounded
  descriptor through a performance-origin-only controller, then drain and
  reset-hold execution before authorized DMA transfer and independent staged
  validation. Lite receives no general DMA privilege. This path is not yet
  fully qualified. Directed real-top UART/DMA update, corruption, early-write
  rejection, stalled abort and reset-interruption tests pass; exhaustive safety
  and CDC/RDC qualification remain open.
- Autonomous ROM-backed lite bootstrap, integer ROM native QSPI/XIP copying,
  versioned CRC32 A/B/golden images and native I2C recovery.
- [Dedicated pad map](../../asic/docs/pad_map.md): all native peripherals,
  six external reset controls, no added peripheral mux and two bidirectional spares.

The physical [chip_top.sv](../../asic/src/chip_top.sv) and pad order are unchanged.
[chip_core.sv](../../asic/src/chip_core.sv) is the thin pad-facing adapter.

## Why these integration layers exist

The CPU export is intentionally **not** treated as a complete MCU. The native
lower subsystem supplies the peripheral engines, lite supervision and DMA;
SV supplies physical memory and the selected CPU's integration boundary.
This keeps software-visible peripheral behavior native instead of rebuilding
the previous external UART/SPI/USB paths under new names.

```mermaid
flowchart LR
  P["Fixed pad ring"] <--> A["chip_core + native pad adapter"]
  A <--> N["Native lower subsystem<br/>lite, DMA, peripherals"]
  N <--> S["Physical SRAM services<br/>16 + 16 + 3 KiB usable"]
  C["Integer Ibex"] <--> B["Ordered bus / boot and update authority"]
  B <--> N
  B <--> R["Immutable ROM"]
```

The SRAM services are not merely macro instances: they preserve byte writes,
grant/response identity and native retained-memory protection. The update
controller is not a general debug master: running performance software arms
one descriptor before reset, and independent SRAM readback must validate
before restarted execution can use its one-shot staged entry.

```text
cold boot:       trusted lite start -> QSPI handoff -> ROM validates flash
                 -> CPU copies SRAM -> seal / fence.i -> application

DMA code update: application arms -> drain -> reset-held native RX copy
                 -> whole-bank CRC -> ROM consumes staged entry
                 -> fence.i -> staged application (no flash overwrite)

failure:         revoke staged authority; never release unvalidated code
```

For signal-by-signal reasoning and diagrams, use the
[pad map](../../asic/docs/pad_map.md); for bus/reset/memory internals, use the
[current architecture section](docs/architecture.md#current-one-page-view-composition-rather-than-another-mcu).

## Commands and evidence

From the workspace root:

```text
make -C hw/soc source-check
make -C hw/soc lint
make -C hw/soc lint-chip
make -C hw/soc sim-production-boot
make -C hw/soc sim-all
```

Source presence is not compile/elaboration or functional acceptance.
The lower subsystem manifest is emitted in place at
`hw/ip/deadhorse_mcu/build/asic/lower-update/filelist.f`.
The real hierarchy passed lint/elaboration and directed cold/reset boot reaches
the application's first retired instruction. Final frozen-input SoC/chip-top
lint and 26 directed simulation processes pass, including CPU-armed updates,
reset/restart and native pad traffic with timer compare/capture.
Six native USB sampling cases lack their authenticated witness; the native
matrix remains failed and full qualification is open. `sim-all` intentionally fails rather
than claiming acceptance. See the
[integration status](../ip/deadhorse_mcu/docs/deadhorse-asic-integration-status.md)
for exact commands, hashes and freshness limitations. Old targets or saved XML
from the Riscay/mesh design do not validate this MCU.

See [architecture](docs/architecture.md), [verification](docs/verification.md)
and [TODO](docs/TODO.md) for retained history and the exact current scope.
Their previous packet-mesh test counts are historical until new native
source fingerprints, commands and asserted results are published.

Compile/elaboration, native pad-level RX/TX, memory/update/reset and production
boot tests are required before synthesis-readiness handoff. No synthesis/PnR,
physical CDC, USB electrical compliance, timing or tapeout sign-off is implied.

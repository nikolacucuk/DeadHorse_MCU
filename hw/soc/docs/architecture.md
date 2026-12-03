# Deadhorse Native MCU Architecture and Retained Design History

## Native Deadhorse replacement: qualification pending

The approved replacement uses the selected integer Ibex and native Deadhorse
lower peripheral/lite subsystem, 8-MHz main clock, split 16-KiB instruction/data
SRAM and 3-KiB retained lite SRAM. Production ROM-backed lite bootstrap,
CRC32 A/B/golden QSPI boot, native recovery and coordinated executable DMA
updates are required. See the [current integration contract](../README.md)
and [dedicated pad map](../../../asic/docs/pad_map.md).

The current closure uses the integer `build/asic/asic`
manifest and native `build/asic/lower-update` manifest in place. A thin
`chip_core.u_soc` instantiates the Ibex/native platform, 36 physical SRAM
lanes (32 performance + 4 retained), immutable boot ROM and CPU-armed reset-held update controller.
See the [implementation/evidence ledger](../../ip/deadhorse_mcu/docs/deadhorse-asic-integration-status.md)
for the current protocol and directed checks; full acceptance remains blocked.

## Current one-page view: composition rather than another MCU

The selected generated `ibex_top` is a CPU, not the native MCU's peripheral
top. Instantiating it alone would leave UART, QSPI, USB, lite supervision and
DMA to be recreated elsewhere. Instantiating the whole F-enabled native MCU
as well would add the wrong performance CPU/software contract. The integration
therefore joins **one integer CPU** to **one emitted native lower subsystem**.

```mermaid
flowchart TD
  PAD["Unchanged chip_top pad ring"] <--> CC["chip_core<br/>fixed-vector adapter"]
  CC <--> TOP["soc_top"]
  TOP --> ROM["Immutable integer boot ROM"]
  TOP --> IP["soc_ibex_platform"]
  IP --> CPU["Selected integer ibex_top<br/>17-file CPU closure"]
  IP --> BUS["Ordered instruction/data interconnect"]
  IP --> UP["CPU-private update controller<br/>drain / reset hold / staged validation"]
  IP --> NP["soc_native_platform"]
  NP --> N["SocI1Peripherals<br/>native lite, fabrics, DMA and peripherals"]
  NP --> PERF["soc_split_sram<br/>IMEM and DMEM"]
  NP --> RET["soc_retained_sram<br/>native retained-memory socket"]
  BUS <--> ROM
  BUS <--> NP
  UP <--> PERF
  N <--> PERF
  N <--> RET
```

Arrows describe service/control relationships rather than an exhaustive port
list. Native peripheral implementation remains in the emitted subsystem;
the SV integration supplies the selected CPU, ordered bus adaptation,
physical storage, boot/update authority and pad adaptation.

| Boundary | Responsibility | Why this boundary exists |
| --- | --- | --- |
| [chip_core](../../../asic/src/chip_core.sv) | Preserve package-facing vectors and instantiate the SoC. | Keep physical pad-ring code unchanged while replacing the internal design. |
| [soc_top](../src/soc_top.sv) | Compose immutable ROM with the selected Ibex/native platform. | Have one synthesis top-level composition instead of duplicate CPU/peripheral implementations. |
| [soc_ibex_platform](../src/soc_ibex_platform.sv) | Connect integer CPU, ordered bus, boot seal and private update controls. | Keep executable-release authority outside ordinary peripheral software access. |
| [soc_native_platform](../src/soc_native_platform.sv) | Bind emitted lower subsystem, memory sockets and pad signals. | Reuse native ownership, IRQ, lite and peripheral behavior rather than old external substitutes. |
| [soc_split_sram](../src/soc_split_sram.sv) | Arbitrate CPU/DMA accesses to the split performance banks. | Coordinate write authorization and drain without losing accepted work. |
| [soc_retained_sram](../src/soc_retained_sram.sv) | Bind native retained-memory accesses to physical lanes. | Preserve protected lite-program/loader semantics while replacing inferred storage. |

## Physical memory: word width, byte masks and trust

```text
CPU address space                            physical organization
-----------------                            ---------------------
0x00000000  immutable ROM                    constant generated ROM
  0x00000080 reset fetch
0x10000000  native QSPI/XIP                   external flash service
0x20000000  IMEM, 16 KiB ----+                4 banks x 4 x (1024 rows x 8 bits)
0x20004000  DMEM, 16 KiB ----+---- 32-bit ---> 4 banks x 4 x (1024 rows x 8 bits)
0x20008000  (decode error)   |    word banks
0x30000000  retained, 3 KiB -+                4 x (1024 rows x 8 bits)
                                              only 768 retained rows used
```

IMEM and DMEM are each a `soc_sram_array` of four 1024x32 `soc_sram_bank`
instances. Byte-address bits `[13:12]` select the bank and `[11:2]` the row;
the bank number is captured at grant with the row, and only that bank's four
macros receive an active CEN. The read mux follows a bank register loaded on
the sampling edge. Explicit instance names give 32 placement paths:

```text
u_memory.u_imem.bank0.lane0..3   0x2000_0000..0x2000_0FFF
u_memory.u_imem.bank1.lane0..3   0x2000_1000..0x2000_1FFF
u_memory.u_imem.bank2.lane0..3   0x2000_2000..0x2000_2FFF
u_memory.u_imem.bank3.lane0..3   0x2000_3000..0x2000_3FFF
u_memory.u_dmem.bank0.lane0..3   0x2000_4000..0x2000_4FFF
   ...                           ...
u_memory.u_dmem.bank3.lane0..3   0x2000_7000..0x2000_7FFF
```

(The previous 4+4-KiB revision used one bank per array, at
`u_memory.u_{imem,dmem}.lane0..3`, with DMEM at `0x20001000`.)

Each bank assembles a word from four lanes:

```text
word address ----------------------> row address of all four lanes
write byte-enable[3:0] ------------> independent lane write selection

  lane3 Q       lane2 Q       lane1 Q       lane0 Q
  [31:24]       [23:16]       [15:8]        [7:0]
      +------------+------------+------------+
                        32-bit read word
```

This is 36 macros (32 performance, 4 retained), not 36 independent CPU-visible banks. The unused
retained rows are not another public SRAM region. The native loader controls
who may initialize protected lite program storage; retention alone is not
validation or executable-update authorization.

The memory wrappers must respect the real macro's synchronous sampling
contract. A bus grant means a request was accepted, not that combinational
read data is already valid. Address, mask and enable staging must survive
the macro sampling phase. The earlier enable-at-grant sampling defect is why
the integration uses the pinned functional model rather than a zero-latency
array to justify correctness.

## Ordered CPU traffic and drain: accepted work is an obligation

[soc_ibex_interconnect](../src/soc_ibex_interconnect.sv) adapts Ibex
instruction/data transactions to ROM, performance SRAM and native services.
An address can decode correctly yet still be wrong if a late XIP response is
delivered as the response to a newer IMEM fetch. Outstanding identity/order
and reset epochs therefore matter as much as the address map.

```mermaid
sequenceDiagram
  participant C as CPU or DMA requester
  participant A as Adapter / arbiter
  participant T as Selected target
  C->>A: Offer request with stable payload
  Note over C,A: No grant: requester must retain the offer
  A->>T: Admit request when capacity exists
  A-->>C: Grant records acceptance
  Note over A,T: Accepted request remains an obligation during drain
  T-->>A: Response data / write completion / error
  A-->>C: Exactly one matching response
  Note over A: Drained only after pending obligations clear
```

Stopping new admission is different from withdrawing an already-offered DMA
item. Reset/update control must allow an offered native whole item to reach
its terminal grant/response before declaring the epoch drained. A peer that
never accepts an offer can prevent completion indefinitely; no timeout is
silently treated as successful drain.

## Boot and executable updates share storage, not authority

```mermaid
flowchart LR
  C["Cold reset"] --> L["Trusted lite bootstrap"]
  L --> H["Native lite QSPI handoff<br/>performance release"]
  H --> R["Integer ROM at 0x80"]
  R --> B["Bounded A / B / golden validation<br/>CPU copies XIP to SRAM"]
  B --> S["Boot seal and fence.i"]
  S --> A["Application execution"]
  A --> U["CPU-private keyed ARM<br/>capture RX descriptor and expected CRC"]
  U --> D["Drain, reset-hold CPU<br/>one native DMA update"]
  D --> V["Read back both banks<br/>independent staged CRC"]
  V -->|valid| T["One-shot staged entry"]
  T --> R
  R -->|staged entry valid: do not reload flash| S
  V -->|invalid / interrupted| F["Fail closed; revoke staged authority"]
```

The native DMA is not a QSPI-to-SRAM copier. Cold boot copies flash through
CPU XIP reads and CPU SRAM writes. Executable DMA updates use existing native
RX endpoints and a separately armed, bounded control path.

### Why pre-reset arming is necessary

Native DMA registers are performance-owned. Once the CPU is reset-held it
cannot configure a transfer or poll status. The implementation therefore
captures authority **before** reset; it does not impersonate a CPU bus origin
or grant lite general DMA privileges.

| Phase | Authority and safety condition |
| --- | --- |
| Configure | Running sealed application establishes intended bank contents and descriptor/CRC/entry. |
| Arm | Private full-word keyed request is acknowledged; invalid, early or overlapping requests error. |
| Quiesce | Stop new work while preserving offered/accepted transactions until drained. |
| Transfer | Hold CPU reset; authorize only the captured bounded RX descriptor. |
| Validate | Read back all 16384 IMEM bytes followed by all 16384 DMEM bytes and compare CRC. |
| Restart | Give ROM a one-shot entry; ROM bypasses flash overwrite, executes `fence.i` and enters staged code. |
| Reject | Revoke staged authority on error/reset/abort; do not execute unvalidated bytes. |

The full-bank CRC binds untouched bytes as well as newly received bytes.
This is corruption detection, not secure boot/authentication. The register
layout, keys and exact failure/recovery behavior are documented in the
[integration protocol](../../ip/deadhorse_mcu/docs/deadhorse-asic-integration-status.md#cpu-armed-update-integration-checkpoint).

## Dedicated peripherals, independent clocks and reset reasons

```text
8-MHz main       CPU / ordered bus / performance memory services
      |                  native handshakes and isolation
      +--------------------+--------------------------+
                           |                          |
32.768-kHz AON        lite / recovery             48-MHz USB
target                loader supervision         USB engine

Three clocks are provided externally; no synchronous phase relation assumed.
```

The [pad map](../../../asic/docs/pad_map.md) shows every native RX/TX route
and all six reset inputs. The following distinctions prevent plausible but
incorrect restart assumptions:

- Main-core reset does not guarantee native QSPI reverted to raw-command
  mode. Restart ROM explicitly disables XIP before raw reinitialization.
- Main-service reset can return QSPI ownership to lite. Lite must hand it
  back before the restarted performance ROM uses flash.
- AON-service-only reset isolates its service while the open main epoch may
  continue; it must not be treated as an unconditional performance reset.
- Warm reset retains the loader lock. The current policy fails closed and
  requires cold recovery rather than promising autonomous warm boot.
- USB-service reset and VBUS loss affect native USB transport; neither is
  proof of USB electrical reset timing or CDC/RDC closure.

These are architectural purposes and directed model-backed observations.
Asynchronous clock constraints and reset synchronizers are not themselves a
proof that all crossings or physical reset release meet timing.

## Source preparation and evidence boundary

```mermaid
flowchart TD
  CPU["Selected CPU manifest<br/>build/asic/asic/filelist.f"] --> COMP["One non-overlapping source closure"]
  LOWER["Native emitter manifest<br/>build/asic/lower-update/filelist.f"] --> COMP
  FW["Reproducible lite/ROM firmware"] --> COMP
  SV["SV integration wrappers"] --> COMP
  COMP --> SIM["Simulation: functional SRAM model"]
  COMP --> ASIC["ASIC config: macro views / PDN / SDC"]
  SIM --> P["Lint and 26 directed processes passed<br/>historical frozen-input receipt"]
  P --> Q["Full acceptance still BLOCKED"]
  W["Missing authenticated native USB sampling witness"] --> Q
  ASIC --> X["Physical flow not run<br/>no timing or power closure inferred"]
```

The final directed run and its input digest are retained in the
[ledger](../../ip/deadhorse_mcu/docs/deadhorse-asic-integration-status.md).
Comment/documentation edits change byte fingerprints; they do not
retroactively replace that historical receipt. Current lint and
comment-equivalence validation must be reported separately.

---

## Historical Riscay/packet-mesh architecture (not the current design)

The remaining diagrams and detailed inventory are preserved for provenance,
not reused as a description of the native MCU. Their clocks, peripherals,
memory organization, cores and test counts belong to the previous design.
In particular, links to a replaced top file do not make those historical
statements current.

This architecture is derived from the connected RTL, interfaces, package definitions, and the source manifest. Existing documentation was not treated as the behavioral source of truth. The implementation top is [`soc_top`](../src/soc_top.sv), included by [`chip_core`](../../../asic/src/chip_core.sv) and [`chip_top`](../../../asic/src/chip_top.sv).

## Source set and reading scope

- [`soc_top.f`](../src/soc_top.f) is the workspace-root-relative simulation/lint manifest. It selects the project SoC modules, the two Riscay core implementations and FourPhase helpers, native QSPI/UART/USB/Manchester RTL, and a **test-only** SRAM model.
- ASIC elaboration binds the SRAM macro black box and retained pad wrappers; the test model is not an ASIC implementation.
- This document describes the hierarchy instantiated beneath `soc_top`, then explains how the SoC is exposed by the chip wrapper.
- Every architectural statement is based on the referenced RTL. Links below resolve relative to the document.

## What the top module is

`soc_top` composes two RV32E cores, four logical 1 KiB memories implemented by four `gf180mcu_ocd_ip_sram__sram1024x8m8wm1` macros, an SPI-NOR boot sequencer, a 4-by-2 packet mesh, a host UART/debug gateway, five MMIO endpoints, and package-pad assignments. Both cores are held in reset until the boot loader validates all four SRAM image segments. The endpoints and mesh use `clk_i`; USB also uses its external 48 MHz clock. `FourPhaseCore` itself has no clock input and connects through a clocked bridge.

The implementation has no interrupt lines (software polls mailboxes), no production firmware/runtime or ported FPGA flow, and no backend/PnR, electrical, or physical CDC sign-off. USB `ffff:0001` is an unallocated lab placeholder with the enable parameter defaulting off. Manchester is a digital research loopback, not an Ethernet MAC, PHY, or 10BASE-T implementation. CRCs detect corruption but are not authentication.

## One-page view

```mermaid
flowchart TD
  CT["chip_top pad cells"] --> CC["chip_core"]
  CC --> ST["soc_top"]
  ST --> BOOT["SPI-NOR boot and four SRAM banks"]
  ST --> CORE0["ClockedCore endpoint 0"]
  ST --> CORE1["FourPhaseCore and bridge endpoint 1"]
  ST --> NODE0["core packet node 0"]
  ST --> NODE1["core packet node 1"]
  ST --> HOST["Host UART debug endpoint 2"]
  ST --> MESH["4 by 2 XY mesh"]
  ST --> PERIPH["QSPI, UART, USB, Manchester, mailbox endpoints 3 to 7"]
  CORE0 --> NODE0 --> MESH
  CORE1 --> NODE1 --> MESH
  HOST --> MESH
  PERIPH --> MESH
  BOOT -.->|writes private SRAM| NODE0
  BOOT -.->|writes private SRAM| NODE1
```

```text
                  40 MHz system domain
   +----------------+----------------+-------------------+
   | SPI boot FSM  | ClockedCore +  | mesh, SRAM service,|
   | and flash pins| private SRAM    | MMIO and UART/QSPI |
   +-------+--------+--------+-------+---------+---------+
           |                 |                 |
      4 x 1 KiB         endpoint 0/1       endpoints 2..7
           |                 +-------+---------+
           |                         |
           |                   4 x 2 packet mesh
           |                         |
           +---- boot hold/release --+---- logical pads
                                     |
  clockless FourPhaseCore -- four-phase bridge -- 40 MHz side
  48 MHz pad clock -------- USB device logic --- 40 MHz app side
```

The block drawing is logical composition, not a physical floorplan. See [Logical pad mapping](#logical-pad-mapping).

## Exact live hierarchy

Instance names are from [`soc_top.sv`](../src/soc_top.sv); reusable helpers are shown under their immediate wrappers.

```mermaid
flowchart TD
  CT["chip_top"] --> CC["chip_core / u_soc"] --> ST["soc_top"]
  ST --> BOOT["u_boot_loader: soc_spi_nor_boot"]
  ST --> C0["u_clocked_core: ClockedCore"]
  ST --> N0["u_clocked_node: soc_core_packet_node"]
  ST --> C1["u_four_phase_core: FourPhaseCore"]
  ST --> BR["u_four_phase_bridge: soc_four_phase_bridge"]
  ST --> N1["u_four_phase_node: soc_core_packet_node"]
  ST --> HOST["u_host_debug: soc_uart_host_debug"]
  ST --> QSPI["u_qspi_slave and u_qspi_endpoint"]
  ST --> UART["u_peripheral_uart and u_uart_endpoint"]
  ST --> USB["u_usb_device and u_usb_endpoint"]
  ST --> MAN["u_manchester_codec and endpoint"]
  ST --> MB["u_mailbox_endpoint: soc_mailbox_endpoint"]
  ST --> MESH["u_router_mesh: soc_mesh"]
  N0 --> PL0["soc_packet_link_endpoint"]
  N1 --> PL1["soc_packet_link_endpoint"]
  N0 --> I0["u_imem and u_dmem: soc_sram_word_service"]
  N1 --> I1["u_imem and u_dmem: soc_sram_word_service"]
  I0 --> SRAM0["1024x8 SRAM macro per service"]
  I1 --> SRAM1["1024x8 SRAM macro per service"]
  HOST --> PL2["soc_packet_link_endpoint"]
  QSPI --> EP3["soc_stream_mmio_endpoint + packet link + FIFOs"]
  UART --> EP4["soc_stream_mmio_endpoint + packet link + FIFOs"]
  USB --> USBRTL["usb_fs_cdc_device -> usb_cdc -> PHY, SIE, control and bulk"]
  USB --> EP5["soc_stream_mmio_endpoint + packet link + FIFOs"]
  MAN --> EP6["soc_stream_mmio_endpoint + packet link + FIFOs"]
  MB --> PL7["soc_packet_link_endpoint"]
  MESH --> ROUTERS["8 x soc_mesh_router"]
  ROUTERS --> RF["5 ports x 2 VC FIFOs per router"]
```

```text
Endpoint IDs: 0 ClockedCore | 1 FourPhaseCore | 2 Host debug | 3 QSPI
              4 UART        | 5 USB           | 6 Manchester  | 7 Mailbox
```

Each `soc_core_packet_node` contains two `soc_sram_word_service` instances (IMEM and DMEM), so four logical private memories map one-to-one to four macro instances. `soc_mesh` generates one `soc_mesh_router` per row-major endpoint. Each router has N/S/E/W/local inputs and two request/response ingress queues per input.

### Complete source inventory and live status

The project-owned modules below are live beneath `soc_top`, except the explicitly test-only SRAM model; packaging ancestors and imported sources are identified separately. `soc_top.f` is the authoritative ordered external source list.

| File or source group | Status under `soc_top` | RTL role |
|---|---|---|
| [`soc_config_pkg.sv`](../src/soc_config_pkg.sv) | Live dependency | Dimensions, IDs, packet types, addresses, timing and boot constants |
| [`soc_top.sv`](../src/soc_top.sv) | Live top | Composition, clocks/resets, endpoint integration and pad assignments |
| [`soc_mesh.sv`](../src/soc_mesh.sv), [`soc_mesh_router.sv`](../src/soc_mesh_router.sv) | Live | Links, XY routing, arbitration and packet locks |
| [`soc_sync_fifo.sv`](../src/soc_sync_fifo.sv) | Live helper | Bounded first-word-fall-through synchronous FIFO |
| [`soc_packet_link_endpoint.sv`](../src/soc_packet_link_endpoint.sv) | Live helper | Packet/flit framing and malformed-order accounting |
| [`soc_core_packet_node.sv`](../src/soc_core_packet_node.sv) | Two live instances | Core adapter, local memory request/response and boot write arbitration |
| [`soc_sram_word_service.sv`](../src/soc_sram_word_service.sv) | Four live instances | 32-bit requests serialized over one 1024x8 macro |
| [`soc_spi_nor_boot.sv`](../src/soc_spi_nor_boot.sv) | Live | Mode-0 SPI-NOR reader, CRC validation and boot writes |
| [`soc_four_phase_bridge.sv`](../src/soc_four_phase_bridge.sv) | Live | Clockless native handshake to 40 MHz ready/valid service |
| [`soc_stream_mmio_endpoint.sv`](../src/soc_stream_mmio_endpoint.sv) | Four live instances | QSPI, UART, USB and Manchester FIFO MMIO adapters |
| [`soc_mailbox_endpoint.sv`](../src/soc_mailbox_endpoint.sv) | Live | Boot status and two polled one-word mailboxes |
| [`soc_uart_host_debug.sv`](../src/soc_uart_host_debug.sv) | Live | Dedicated host serial frame parser/response serializer |
| [`soc_sram_1024x8_sim.sv`](../test/soc_sram_1024x8_sim.sv) | Test-only | Functional model; excluded from ASIC macro binding |
| [`chip_core.sv`](../../../asic/src/chip_core.sv), [`chip_top.sv`](../../../asic/src/chip_top.sv) | Packaging ancestors | Preserve signal-pad ordering and instantiate the SoC |
| [`ClockedCore.sv`](../../../hw/ip/risc-v/riscay-mcu/src/rtl/clocked/core/ClockedCore.sv), [`FourPhaseCore.sv`](../../../hw/ip/risc-v/riscay-mcu/src/rtl/four-phase-bd/core/FourPhaseCore.sv) | Live imported cores | Selected generated Riscay RV32E implementations |
| Selected `FourPhaseCore` child files in `soc_top.f` | Live imported core hierarchy | `FourPhaseFifo`, `FourPhaseFork`, `FourPhaseStage`, `FourPhaseJoin`, `FourPhaseStage_1`, `ArchitecturalRegisters`, two `ChiselAsyncControlGate_v1` instances |
| [`qspi_peripheral.sv`](../../../hw/ip/QSPI/src/qspi_peripheral.sv), [`uart_telemetry.sv`](../../../hw/ip/UART/src/uart_telemetry.sv) | Live imported peripherals | Native QSPI slave and peripheral UART engines |
| [`usb_fs_cdc_device.sv`](../../../hw/ip/USB_FS_CDC/src/usb_fs_cdc_device.sv) and ordered vendor `usb_cdc/*.v` entries | Live imported implementation | USB CDC control/bulk device and its SIE/PHY/endpoints |
| [`manch_10mbps_codec.sv`](../../../hw/ip/manch_10mbps_codec/src/manch_10mbps_codec.sv) | Live imported codec | Manchester digital encoder/decoder in internal loopback |

## Appendix: Nearby generated SoCs not used under `soc_top`

These same-project alternatives are present in the Riscay RTL tree but are neither selected by `soc_top.f` nor instantiated beneath `soc_top`. The status is based on the selected source manifest and the connected instance path; this appendix does not describe their independent behavior.

| File | Status under this top | Role indicated by module/source name |
|---|---|---|
| [`ClockedSoc.sv`](../../../hw/ip/risc-v/riscay-mcu/src/rtl/clocked/soc/ClockedSoc.sv) | Not selected / not instantiated | Separate generated clocked SoC composition |
| [`FourPhaseSoc.sv`](../../../hw/ip/risc-v/riscay-mcu/src/rtl/four-phase-bd/soc/FourPhaseSoc.sv) | Not selected / not instantiated | Separate generated four-phase SoC composition |
| [`ClickSoc.sv`](../../../hw/ip/risc-v/riscay-mcu/src/rtl/two-phase-click/soc/ClickSoc.sv) | Not selected / not instantiated | Separate generated click-based SoC composition |

Other peer files in the Riscay tree are not included in this classification unless listed in the selected manifest or this appendix.

## Top-level ports, clocks and reset

[`soc_top.sv`](../src/soc_top.sv) has `clk_i`, active-low `rst_n_i`, `input_pad_i[11:0]`, `bidir_pad_i[39:0]`, output/value/control vectors for the 40 bidirectional pads, and `boot_done_o`, `boot_error_o`, `boot_error_code_o`. Optional `VDD`/`VSS` ports exist under `USE_POWER_PINS`. [`chip_core.sv`](../../../asic/src/chip_core.sv) binds the vectors without changing the existing 12/40/2 pad contract. Boot status is consumed inside `chip_core`, not exported as separate chip pins.

```mermaid
flowchart LR
  SYS["clk_i: 40 MHz system"] --> CORE["ClockedCore"]
  SYS --> BRIDGE["four-phase bridge"]
  SYS --> SYNC["mesh, SRAM services, boot, host UART, QSPI and UART"]
  UCLK["input_pad_i[0]: external 48 MHz"] --> USBPHY["USB full-speed device logic"]
  SYS --> USBAPP["USB application interface"]
  FOUR["FourPhaseCore: no clock port"] <-->|"four-phase controls and held bundle"| BRIDGE
  RESET["rst_n_i, active low"] --> HOLD["boot completion gates both cores"]
  BOOT["boot_done_o"] --> HOLD
  HOLD --> CORE
  HOLD --> FOUR
```

The USB wrapper sets `USE_APP_CLK=1` and passes the system clock as `app_clk_i`; the vendor block provides its own application-side handling. This is a clock-input view, not verified clock quality, CDC constraints, or metastability protection. The four-phase bundled-data boundary is described in [its handshake section](#core-nodes-and-the-four-phase-bridge).

## Packet and flit contract

[`soc_config_pkg.sv`](../src/soc_config_pkg.sv) defines packet version 1. `soc_packet_t` is 128 bits, emitted as exactly two ordered 64-bit flits: header first, payload second. There is no packet interleaving within a link endpoint. Requests use VC 0; response/error use VC 1. Reserved payload bits are transmitted as zero and validated by endpoints.

| Header field | Width | Packet bits | Meaning |
|---|---:|---:|---|
| `version` | 4 | 127:124 | Version 1 |
| `packet_type` | 4 | 123:120 | READ=0, WRITE=1, RESPONSE=2, ERROR=3, EVENT=4 |
| `source_id` | 8 | 119:112 | Source endpoint |
| `destination_id` | 8 | 111:104 | Destination endpoint/router |
| `transaction_id` | 8 | 103:96 | Source-selected tag |
| `address` | 32 | 95:64 | Byte address |

| Payload field | Width | Packet bits | Meaning |
|---|---:|---:|---|
| `data` | 32 | 63:32 | Request write data or response data |
| `byte_enable` | 4 | 31:28 | Byte lane mask |
| `status` | 4 | 27:24 | Status/error code |
| `reserved` | 24 | 23:0 | Transmit zero |

The package status enum declares `OK=0`, `BAD_ADDRESS=1`, `BAD_PACKET=2`, `FIFO_FULL=3`, `FIFO_EMPTY=4`, `BOOT_INVALID=5`, `BOOT_CRC=6`, and `NOT_SUPPORTED=7`.

```text
One transaction (128 bits)
+-------------------------- 64-bit header flit --------------------------+
| version | type | source | destination | tag | byte address            |
+------------------------------------------------------------------------+
+-------------------------- 64-bit payload flit ------------------------+
| data (32) | byte_enable (4) | status (4) | reserved (24)                |
+------------------------------------------------------------------------+
```

The packet-link wrapper captures an outgoing packet before either flit and holds each offered flit until `valid && ready`. On receive, a header is latched, then the matching-VC payload reconstructs a packet. Unexpected header/payload order or VC increments a saturating malformed counter. See [`soc_packet_link_endpoint.sv`](../src/soc_packet_link_endpoint.sv).

## 4 by 2 mesh and routing

Endpoint IDs are row-major router numbers in `soc_config_pkg`. The default geometry is four columns by two rows; routers have N/S/E/W/local directions. [`soc_mesh.sv`](../src/soc_mesh.sv) ties missing edge neighbors inactive. [`soc_mesh_router.sv`](../src/soc_mesh_router.sv) routes dimension-order X then Y, uses separate request/response queues, and propagates downstream backpressure. Each ingress queue is depth 2; a physical output is locked for the payload after accepting a header. Round-robin candidate selection resumes after the second flit completes. Invalid destinations and orphan payload flits are forwarded locally for endpoint parsing instead of being sent to a nonexistent coordinate.

```text
                         X increases east
       +----------------+----------------+----------------+----------------+
       | 0 ClockedCore  | 1 FourPhase    | 2 Host debug   | 3 QSPI slave  |
       |                |   Core          |                |                |
       +----------------+----------------+----------------+----------------+
       | 4 UART         | 5 USB           | 6 Manchester   | 7 Mailbox     |
       +----------------+----------------+----------------+----------------+
                         Y increases south
```

```mermaid
stateDiagram-v2
  [*] --> Free: reset clears all output locks
  Free --> Arbitrate: candidate ingress queues inspected
  Arbitrate --> Free: no eligible flit or output stalls
  Arbitrate --> LockedPayload: header accepted downstream
  LockedPayload --> LockedPayload: payload is backpressured
  LockedPayload --> Free: payload accepted; advance round-robin pointer
```

The connected positions are adjacent router coordinates; horizontal links connect each row and vertical links join matching columns:

```text
[0]---[1]---[2]---[3]
 |     |     |     |
[4]---[5]---[6]---[7]
```

The lock is per physical output, while the packet route selected from the header is remembered per input/VC until that payload is consumed. The diagram abstracts lock/arbitration behavior; RTL represents output locks and round-robin pointers as registers, not an enum FSM.

## Address and memory maps

### Private SRAM

The two cores each have 1 KiB IMEM and 1 KiB DMEM, private to that core node. Each is a single 1024x8 macro; the wrapper serializes a 32-bit read over four byte addresses and performs masked byte writes only for selected lanes. SRAM contents are not reset. Fetch reset PC is zero. Normal core writes to IMEM are rejected; the boot path owns all four memories until `boot_done_i` is asserted. A core memory request is packetized to its own endpoint ID, traverses the local mesh router, and returns to that core node for SRAM service. Boot writes use the node's dedicated boot-write inputs, not a mesh transaction.

| Region | Address range | Per core | RTL service |
|---|---|---:|---|
| IMEM | `0x00000000..0x000003ff` | 1024 bytes | Node rejects ordinary core writes; boot path writes while held |
| DMEM | `0x10000000..0x100003ff` | 1024 bytes | `soc_sram_word_service(READ_ONLY=0)` |
| All four logical SRAM banks | — | 4096 bytes / 32768 bits | Four macro instances total |

```mermaid
flowchart LR
  REQ["32-bit core or boot request"] --> SEL["word service selects byte lanes"]
  SEL --> MACRO["one 1024 x 8, 1RW SRAM macro"]
  MACRO --> BYTES["four byte reads or selected byte writes"]
  BYTES --> RSP["aligned 32-bit completion held until accepted"]
```

[`soc_sram_word_service.sv`](../src/soc_sram_word_service.sv) rejects out-of-range byte addresses, rejects masked writes with a zero mask, and rejects writes when configured read-only. Read responses are rebuilt from four sequential byte reads. A completion remains asserted in `RESPOND` until the consumer raises `rsp_ready_i`.

```mermaid
stateDiagram-v2
  [*] --> IDLE
  IDLE --> RESPOND: out of range or invalid write
  IDLE --> READ_BYTES: accepted read
  READ_BYTES --> READ_FINISH: all four bytes captured
  READ_FINISH --> RESPOND
  IDLE --> WRITE_BYTES: accepted masked write
  WRITE_BYTES --> WRITE_FINISH: selected lanes complete
  WRITE_FINISH --> RESPOND
  RESPOND --> IDLE: response accepted
```

### MMIO windows and stream offsets

The core node maps 4 KiB windows using address bits `[15:12]`. Stream offsets are decoded in [`soc_stream_mmio_endpoint.sv`](../src/soc_stream_mmio_endpoint.sv).

| Base | Endpoint ID | Function | Stream data width / depth |
|---|---:|---|---|
| `0x40000000` | 3 | QSPI slave | 32 bits / 4 words |
| `0x40001000` | 4 | Peripheral UART | 32 bits / 4 words |
| `0x40002000` | 5 | USB CDC app bytes | 8 bits / 16 bytes |
| `0x40003000` | 7 | Mailbox and boot status | Two one-word mailboxes |
| `0x40004000` | 6 | Manchester digital loopback | 1 bit / 4 entries |

| Offset | Access | Stream endpoint meaning |
|---:|---|---|
| `0x0` | Read | Status: `[15:11]` TX count, `[10:6]` RX count, `[3]` TX full, `[2]` TX empty, `[1]` RX full, `[0]` RX empty |
| `0x4` | Read | Pop and return one RX word/byte; empty returns `FIFO_EMPTY` |
| `0x8` | Write | Push low `DATA_W` bits to TX FIFO; full returns `FIFO_FULL` |
| `0xC` | Read | Saturating drop count for non-backpressurable stream RX overflow |

QSPI, UART and Manchester RX adapters are non-backpressurable (`RX_HAS_READY=0`) and drop/count overflow. USB RX uses ready/backpressure. The mailbox is not a stream endpoint: offset 0 reports boot status (`bit 0 done`, `bit 1 error`, `bits 4:2 error code`); offsets 4 and 8 are CPU0-to-CPU1 and CPU1-to-CPU0, with read-to-clear full flags. Access is source-ID restricted and software polls; there are no interrupt outputs.

```mermaid
sequenceDiagram
  participant C0 as "ClockedCore endpoint 0"
  participant Mesh as "packet mesh"
  participant MB as "mailbox endpoint 7"
  participant C1 as "FourPhaseCore endpoint 1"
  C0->>Mesh: "WRITE offset 4 with one word"
  Mesh->>MB: "request packet, source ID 0"
  MB-->>Mesh: "OK response; CPU0-to-CPU1 slot becomes full"
  Mesh-->>C0: "write completion"
  C1->>Mesh: "READ offset 4"
  Mesh->>MB: "request packet, source ID 1"
  MB-->>Mesh: "word response; slot full flag clears on read"
  Mesh-->>C1: "polled word result"
```

The reverse mailbox uses offset 8 with source IDs reversed: endpoint 1 writes and endpoint 0 reads. A write to a full slot returns `FIFO_FULL`; a read by the wrong core or from an empty slot returns `FIFO_EMPTY`.

```mermaid
sequenceDiagram
  participant Core as "RV32E core"
  participant Node as "core packet node"
  participant Mesh as "4 by 2 mesh"
  participant EP as "target MMIO endpoint"
  participant FIFO as "RX or TX FIFO"
  Core->>Node: "READ or WRITE request with address, data and mask"
  Node->>Mesh: "two-flit request packet"
  Mesh->>EP: "route by destination endpoint ID"
  EP->>FIFO: "read status/pop RX or push TX"
  FIFO-->>EP: "word/byte or full/empty status"
  EP-->>Mesh: "two-flit response on response VC"
  Mesh-->>Node: "response packet"
  Node-->>Core: "ready/valid response"
```

## Core nodes and the four-phase bridge

`ClockedCore` is a single generated module at this boundary. The selected generated `FourPhaseCore.sv` directly instantiates `FourPhaseFifo` (`ca_child_state`), `FourPhaseFork` (`ca_child_fork`), `FourPhaseStage` (`ca_child_address`), `FourPhaseJoin` (`ca_child_join`), `FourPhaseStage_1` (`ca_child_execute`), `ArchitecturalRegisters` (`ca_child_register_file`), and two `ChiselAsyncControlGate_v1` helpers. Their selected source files are [`FourPhaseFifo.sv`](../../../hw/ip/risc-v/riscay-mcu/src/rtl/four-phase-bd/core/FourPhaseFifo.sv), [`FourPhaseFork.sv`](../../../hw/ip/risc-v/riscay-mcu/src/rtl/four-phase-bd/core/FourPhaseFork.sv), [`FourPhaseStage.sv`](../../../hw/ip/risc-v/riscay-mcu/src/rtl/four-phase-bd/core/FourPhaseStage.sv), [`FourPhaseJoin.sv`](../../../hw/ip/risc-v/riscay-mcu/src/rtl/four-phase-bd/core/FourPhaseJoin.sv), [`FourPhaseStage_1.sv`](../../../hw/ip/risc-v/riscay-mcu/src/rtl/four-phase-bd/core/FourPhaseStage_1.sv), [`ArchitecturalRegisters.sv`](../../../hw/ip/risc-v/riscay-mcu/src/rtl/four-phase-bd/core/ArchitecturalRegisters.sv), and [`ChiselAsyncControlGate_v1.sv`](../../../hw/ip/risc-v/riscay-mcu/src/rtl/four-phase-bd/core/ChiselAsyncControlGate_v1.sv), all selected in [`soc_top.f`](../src/soc_top.f).

```mermaid
flowchart LR
  FC["FourPhaseCore, clockless"] --> SF["ca_child_state: FourPhaseFifo"]
  FC --> FK["ca_child_fork: FourPhaseFork"]
  FC --> AS["ca_child_address: FourPhaseStage"]
  FC --> JN["ca_child_join: FourPhaseJoin"]
  FC --> EX["ca_child_execute: FourPhaseStage_1"]
  FC --> RF["ca_child_register_file: ArchitecturalRegisters"]
  FC --> G1["ChiselAsyncControlGate_v1 instance 1"]
  FC --> G2["ChiselAsyncControlGate_v1 instance 2"]
```

At the next layer in the selected clockless core, `FourPhaseFifo` contains `InitialTokens` and `FourPhaseMerge`; the merge uses `LongHoldBuffer` and asynchronous control/guard primitives. `FourPhaseJoin` uses `LongHoldBuffer_1` and `LongHoldBuffer_2`. The address/execute stages and long-hold buffers instantiate the selected control-gate, asymmetric-control, closing-latch, passive-data-allowance and timing-marker primitives. `ArchitecturalRegisters` instantiates event-register and asymmetric-control logic for the architectural registers. These generated helper files are selected in the manifest; they are part of the imported core hierarchy, not additional SoC endpoints.

```mermaid
flowchart LR
  SF["FourPhaseFifo"] --> IT["InitialTokens"]
  SF --> FM["FourPhaseMerge"]
  FM --> LH["LongHoldBuffer"]
  JN["FourPhaseJoin"] --> LH1["LongHoldBuffer_1"]
  JN --> LH2["LongHoldBuffer_2"]
  AS["FourPhaseStage"] --> ASYNC["async control, latch, data-allowance and timing primitives"]
  EX["FourPhaseStage_1"] --> ASYNC
  RF["ArchitecturalRegisters"] --> EVT["ChiselAsyncEventRegister_v1 instances"]
  RF --> SEL["ChiselAsyncAsymmetricC_v1 selectors"]
  IT --> ASYNC
  FM --> ASYNC
  LH --> ASYNC
```

`ClockedCore` is attached directly to `clk_i` and connects to endpoint 0 with a ready/valid request and response. `FourPhaseCore` exports native `request_req/request_ack` and `response_req/response_ack` controls without a clock port; [`soc_four_phase_bridge.sv`](../src/soc_four_phase_bridge.sv) synchronizes request and response-ack controls into the 40 MHz domain. Its multi-bit request bundle is sampled after the request passes the two-flop synchronizer; response bits remain stable while native `response_req` is asserted. This describes the RTL protocol only and is not physical CDC sign-off.

| Core operation encoding | Meaning | Response behavior |
|---:|---|---|
| 0 | Fetch | One response |
| 1 | Read | One response |
| 2 | Write | One response |
| 3 | Halt | Accepted without a response |

```mermaid
sequenceDiagram
  participant FC as "clockless FourPhaseCore"
  participant B as "soc_four_phase_bridge on clk_i"
  participant N as "endpoint 1 node and mesh"
  participant M as "SRAM or MMIO target"
  FC->>B: "request_req rises; hold request bundle stable"
  B->>B: "two-flop synchronize request_req, then sample bundle"
  B->>N: "ready/valid request"
  B-->>FC: "raise request_ack after acceptance"
  FC-->>B: "lower request_req after observing ack"
  B->>FC: "lower request_ack after synchronized request low"
  N->>M: "two-flit request packet"
  M-->>N: "response packet"
  N-->>B: "ready/valid response"
  B-->>FC: "hold response_req and response data stable"
  FC-->>B: "raise response_ack"
  B->>FC: "lower response_req after synchronized ack-high"
  FC-->>B: "lower response_ack"
  B->>B: "wait for synchronized ack-low, then return idle"
```

```mermaid
stateDiagram-v2
  [*] --> ST_IDLE
  ST_IDLE --> ST_SEND_REQUEST: synchronized native request observed and sampled
  ST_SEND_REQUEST --> ST_ACK_REQUEST: ready/valid request accepted
  ST_ACK_REQUEST --> ST_WAIT_RESPONSE: request withdrawn; response not buffered
  ST_ACK_REQUEST --> ST_ASSERT_RESPONSE: request withdrawn; response buffered
  ST_WAIT_RESPONSE --> ST_ASSERT_RESPONSE: response accepted from clocked side
  ST_ASSERT_RESPONSE --> ST_WAIT_RESPONSE_ACK_LOW: synchronized response ack is high
  ST_WAIT_RESPONSE_ACK_LOW --> ST_IDLE: synchronized response ack returns low
```

In `ST_ACK_REQUEST` the bridge lowers `native_request_ack_o` after the synchronized request drops, then proceeds to wait for the response. A response may be captured earlier and held pending. Reset clears bridge state and is also used to hold the candidate core until boot finishes.

## SPI-NOR boot loader and boot image

[`soc_spi_nor_boot.sv`](../src/soc_spi_nor_boot.sv) issues single-I/O SPI-NOR `READ (0x03)` from 24-bit address 0, mode 0, with 5 MHz SCLK from a 40 MHz input. IO0 drives command/address/dummy bytes and IO1 is sampled. CS remains asserted while the byte engine pauses between transfers. The loader reads the header, then four fixed 1024-byte segments in IMEM0, DMEM0, IMEM1, DMEM1 order. Every segment is CRC checked before the core reset release; header/segment write failures lead to sticky boot error status. Boot CRC is error detection, not authentication.

```mermaid
sequenceDiagram
  participant R as "reset and SoC"
  participant B as "SPI-NOR boot FSM"
  participant F as "external SPI-NOR"
  participant N as "four core packet nodes and SRAMs"
  participant C as "two RV32E cores"
  R->>B: "release reset; boot_done is low"
  B->>F: "READ 0x03, address 0, mode 0"
  F-->>B: "32-byte header"
  B->>B: "check magic/version/reserved/header CRC"
  loop "four 1024-byte segments"
    B->>F: "read segment bytes"
    F-->>B: "serial byte stream"
    B->>N: "assemble word; write selected private SRAM"
    N-->>B: "write ready/done/error"
    B->>B: "compare full-segment CRC"
  end
  alt "all checks pass"
    B-->>C: "boot_done releases both cores"
  else "header, write, or segment error"
    B-->>R: "sticky boot_error and code; cores remain held"
  end
```

```mermaid
stateDiagram-v2
  [*] --> ST_IDLE
  ST_IDLE --> ST_CMD_START
  ST_CMD_START --> ST_CMD_WAIT
  ST_CMD_WAIT --> ST_ADDR2_START
  ST_ADDR2_START --> ST_ADDR2_WAIT
  ST_ADDR2_WAIT --> ST_ADDR1_START
  ST_ADDR1_START --> ST_ADDR1_WAIT
  ST_ADDR1_WAIT --> ST_ADDR0_START
  ST_ADDR0_START --> ST_ADDR0_WAIT
  ST_ADDR0_WAIT --> ST_HEADER_START
  ST_HEADER_START --> ST_HEADER_WAIT
  ST_HEADER_WAIT --> ST_HEADER_START: more header bytes
  ST_HEADER_WAIT --> ST_HEADER_CHECK: byte 31 received
  ST_HEADER_CHECK --> ST_SEGMENT_START: header valid
  ST_SEGMENT_START --> ST_SEGMENT_WAIT
  ST_SEGMENT_WAIT --> ST_SEGMENT_START: more bytes outside word completion
  ST_SEGMENT_WAIT --> ST_WRITE_ACCEPT: fourth byte of word
  ST_WRITE_ACCEPT --> ST_WRITE_DONE: target ready
  ST_WRITE_DONE --> ST_SEGMENT_START: word done; segment incomplete
  ST_WRITE_DONE --> ST_SEGMENT_CHECK: final word of segment
  ST_SEGMENT_CHECK --> ST_SEGMENT_START: segment valid; more segments
  ST_SEGMENT_CHECK --> ST_FINISH: last segment valid
  ST_FINISH --> ST_FINISH: boot_done remains asserted
  ST_HEADER_CHECK --> ST_ERROR: bad header
  ST_WRITE_DONE --> ST_ERROR: SRAM write error
  ST_SEGMENT_CHECK --> ST_ERROR: CRC mismatch
  ST_ERROR --> ST_ERROR: sticky failure until reset
```

The fixed image is 4128 bytes (`0x1020`) total. Multi-byte fields are little-endian. Header bytes 0–23 are covered by header CRC; bytes 24–27 hold that CRC and bytes 28–31 must be zero.

```text
SPI-NOR image, address 0, byte offsets
0x0000  +------------------------------+ 0x001f
        | 32-byte MCU2 v1 header       |
        | magic, version, 4 segment CRCs|
        | header CRC, reserved zero     |
0x0020  +------------------------------+ 0x041f  IMEM0, 1024 bytes
0x0420  +------------------------------+ 0x081f  DMEM0, 1024 bytes
0x0820  +------------------------------+ 0x0c1f  IMEM1, 1024 bytes
0x0c20  +------------------------------+ 0x101f  DMEM1, 1024 bytes
0x1020  image end (exclusive)
```

| Error code | RTL condition |
|---:|---|
| 1 | Header magic/version/reserved/header-CRC validation failed |
| 2 | SRAM write error while loading a segment |
| 3 | Segment CRC mismatch |

## Host UART debug and peripheral endpoints

[`soc_uart_host_debug.sv`](../src/soc_uart_host_debug.sv) implements the host/debug UART, separate from the peripheral telemetry UART. It is 2 Mbaud 8N1 with a 16-byte frame. The receiver synchronizes RX, validates the stop bit, collects fixed-length frames, checks CRC-16/CCITT-FALSE over bytes 0–13, then injects a mesh packet. Invalid CRCs are counted and invalid/unsupported frames are discarded. The response serializer sends `0x80 | status` in the same fixed frame format. The frame CRC is an integrity check, not an authentication mechanism.

| Byte offset | Request field |
|---:|---|
| 0–1 | Sync `A5 5A` |
| 2 | Op: READ `01`, WRITE `02`, boot status `03` |
| 3 | Destination endpoint (boot status selects mailbox) |
| 4 | Transaction tag |
| 5–8 | 32-bit little-endian byte address |
| 9–12 | 32-bit little-endian data |
| 13 | Byte mask in low nibble |
| 14–15 | CRC16-CCITT-FALSE over bytes 0–13, low byte first |

```mermaid
stateDiagram-v2
  [*] --> RX_IDLE
  RX_IDLE --> RX_START: synchronized start bit low
  RX_START --> RX_BITS: start bit confirmed at mid-bit
  RX_START --> RX_IDLE: false start
  RX_BITS --> RX_STOP: eight LSB-first bits sampled
  RX_STOP --> RX_IDLE: stop bit high; byte valid
  RX_STOP --> RX_IDLE: stop bit low; framing counter increments
```

The serial sampler uses the RX enum above; the frame collector itself is an index-driven parser (not a separate RTL enum). Its logical progress is:

```mermaid
stateDiagram-v2
  [*] --> SEEK_A5
  SEEK_A5 --> SEEK_5A: byte A5
  SEEK_A5 --> SEEK_A5: other byte discarded
  SEEK_5A --> COLLECT: byte 5A
  SEEK_5A --> SEEK_5A: another A5
  SEEK_5A --> SEEK_A5: other byte
  COLLECT --> COLLECT: collect through byte 15
  COLLECT --> VALIDATE: complete frame
  VALIDATE --> INJECT: CRC and opcode valid and TX slot available
  VALIDATE --> SEEK_A5: invalid CRC/opcode or no TX slot; discarded
  INJECT --> SEEK_A5: packet submitted
```

```mermaid
flowchart LR
  UART["2 Mbaud host UART byte receiver"] --> FRAME["A5 5A sync and 16-byte collector"]
  FRAME --> CRC["CRC and opcode validation"]
  CRC -->|"valid READ/WRITE/boot status"| PACKET["host packet endpoint ID 2"]
  CRC -->|"invalid frame"| DROP["discard; count CRC or framing error"]
  PACKET --> MESH["mesh and destination service"]
  MESH --> RESPONSE["packet response"]
  RESPONSE --> SERIAL["16-byte UART response frame"]
```

The native [`qspi_peripheral.sv`](../../../hw/ip/QSPI/src/qspi_peripheral.sv) slave is mode 0, connected to the QSPI pad group, and streams 32-bit words through endpoint 3. [`uart_telemetry.sv`](../../../hw/ip/UART/src/uart_telemetry.sv) uses the 40 MHz system clock and 2 Mbaud; it streams 32-bit words through endpoint 4. Mailbox direction and source restrictions are defined in [`soc_mailbox_endpoint.sv`](../src/soc_mailbox_endpoint.sv). No peripheral or host parser has an IRQ output.

## USB control and bulk paths

The USB wrapper ([`usb_fs_cdc_device.sv`](../../../hw/ip/USB_FS_CDC/src/usb_fs_cdc_device.sv)) connects the external 48 MHz clock to the vendor full-speed CDC device and `clk_i` to the 40 MHz app interface. It uses one CDC channel and 64-byte bulk IN/OUT limits. VBUS gates device reset and pad output; the top additionally gates device reset, app TX/RX acceptance, pad output-enable, and external D+ pull-up with `USB_LAB_DEVELOPMENT_ENABLE`. That parameter defaults to zero. `VID=0xffff` and `PID=0x0001` are **unallocated lab placeholders**; they are not production IDs. Tests exercise digital transactions and software MMIO only. No USB electrical, compliance, or board qualification is claimed.

```mermaid
sequenceDiagram
  participant H as "digital USB host model"
  participant D as "USB control endpoint"
  participant C as "USB CDC device and 48 MHz SIE"
  participant A as "40 MHz CDC app interface"
  participant E as "USB MMIO endpoint ID 5"
  participant M as "host UART, mesh and USB MMIO"
  H->>D: "SETUP token and DATA0 request"
  D-->>H: "ACK"
  H->>D: "IN token for descriptor or status"
  D-->>H: "DATA1 or DATA0; host ACKs and toggles"
  H->>D: "OUT DATA1 status stage for control read"
  D-->>H: "ACK; address/configuration state updates"
  H->>C: "bulk OUT token and DATA0/DATA1 payload"
  C-->>H: "ACK; duplicate DATA PID is ACKed but not enqueued again"
  C->>A: "valid OUT bytes with ready/valid"
  A->>E: "RX FIFO write with backpressure"
  M->>E: "host UART read status then offset 4 pop"
  E-->>M: "queued OUT bytes in order"
  M->>E: "host UART writes offset 8 TX bytes"
  E->>A: "TX FIFO byte stream"
  H->>C: "bulk IN token"
  C-->>H: "NAK while TX empty; DATA0/DATA1 when bytes queued"
  H->>C: "ACK received IN data"
```

Separate control and bulk exchanges used by the digital test are shown here; the host-model steps do not claim USB electrical qualification.

```mermaid
sequenceDiagram
  participant H as "host model"
  participant D as "control endpoint 0"
  H->>D: "SETUP token, DATA0 standard request"
  D-->>H: "ACK"
  H->>D: "IN token for descriptor or configuration"
  D-->>H: "DATA1 then DATA0 as needed"
  H->>D: "ACK each data packet"
  H->>D: "OUT token and DATA1 zero-length status packet"
  D-->>H: "ACK; address/configuration state is retained"
  H->>D: "unsupported string request"
  D-->>H: "STALL"
```

```mermaid
sequenceDiagram
  participant H as "host model"
  participant USB as "bulk endpoints"
  participant APP as "CDC app interface"
  participant MMIO as "USB stream MMIO FIFO"
  participant DBG as "host UART and mesh"
  H->>USB: "OUT DATA0 payload"
  USB-->>H: "ACK and enqueue payload once"
  H->>USB: "duplicate DATA0 payload"
  USB-->>H: "ACK; duplicate not enqueued"
  H->>USB: "OUT DATA1 payload"
  USB->>APP: "accepted bytes with ready/valid"
  DBG->>MMIO: "read status and pop RX at offset 4"
  MMIO-->>DBG: "OUT bytes in order"
  DBG->>MMIO: "push IN bytes at offset 8"
  MMIO->>APP: "TX byte stream"
  H->>USB: "IN token; empty queue polls"
  USB-->>H: "NAK until data is available"
  USB-->>H: "DATA0/DATA1 payload; host ACKs"
```

The digital host test parses bulk endpoint addresses from the configuration descriptor, checks control descriptors/address/configuration and unsupported-string STALL, and exercises packet toggles and CRCs. It sends OUT DATA0, duplicate DATA0, and DATA1; only nonduplicate payload is returned through USB MMIO. The reverse path writes TX bytes through real host-UART/debug-to-mesh transactions and reads bulk IN. See [`test_soc_usb_host.py`](../test/test_soc_usb_host.py) for exact evidence and bounded retry behavior.

## Logical pad mapping

[`chip_core.sv`](../../../asic/src/chip_core.sv) preserves the 12-input/40-bidirectional/2-analog package vectors. [`soc_top.sv`](../src/soc_top.sv) drives assigned bidirectional outputs and leaves unassigned bidirectional pads with output enable zero; it drives no input pullups or pulldowns. `input_pad_i[6:11]` are unassigned.

```text
INPUT PADS                         BIDIRECTIONAL PADS
index 0  USB external 48 MHz        index 0   Host UART TX
index 1  VBUS present               index 1   Peripheral UART TX
index 2  Host UART RX               index 2-5 QSPI IO0-IO3
index 3  Peripheral UART RX         index 6-7 USB D+ / D-
index 4  QSPI slave SCLK            index 8   USB external pull-up control
index 5  QSPI slave CS              index 9   Flash SCLK
index 6-11 Unassigned               index 10  Flash CS_n
                                     index 11-14 Flash IO0-IO3
                                     index 15-39 Unassigned, high impedance
```

| Vector index | Direction at SoC | Function | Notes |
|---|---|---|---|
| `input[0]` | Input | USB external 48 MHz clock | USB path disabled by default |
| `input[1]` | Input | VBUS-present indication | USB wrapper gates reset/output with VBUS |
| `input[2]` | Input | Host UART RX | 2 Mbaud serial debug input |
| `input[3]` | Input | Peripheral UART RX | Separate from host UART |
| `input[4]` | Input | QSPI slave SCLK | Native QSPI slave |
| `input[5]` | Input | QSPI slave CS | Active low |
| `input[6:11]` | Input | Unassigned | Not consumed by `soc_top` |
| `bidir[0]` | Output | Host UART TX | Output enabled |
| `bidir[1]` | Output | Peripheral UART TX | Output enabled |
| `bidir[2:5]` | Bidirectional | QSPI IO0:IO3 | Native peripheral controls output enable |
| `bidir[6:7]` | Bidirectional | USB D+/D- | Output enable gated by lab parameter |
| `bidir[8]` | Output | USB pull-up control | Low unless lab parameter and device pull-up are active |
| `bidir[9]` | Output | Flash SCLK | Boot output |
| `bidir[10]` | Output | Flash CS_n | Boot output |
| `bidir[11:14]` | Bidirectional | Flash IO0:IO3 | Boot IO0 output, IO1 sampled; remaining OE low |
| `bidir[15:39]` | Undriven | Unassigned | Output enable remains low |
| `analog[1:0]` | Analog | Unchanged analog pads | SoC does not assign analog behavior |

These are logical signal assignments, not a pinout certification or electrical I/O guarantee. Pad-cell definitions, separate clock/reset pads, analog pads, power ordering, and marker cells remain in [`chip_top.sv`](../../../asic/src/chip_top.sv).

## Verification references and practical reading order

[`verification.md`](verification.md) maps simulation/formal jobs to these blocks and preserves the exact recorded counts and limitations. For system behavior, read in this order:

1. [`soc_config_pkg.sv`](../src/soc_config_pkg.sv) for addresses, IDs, packet layout, and image constants.
2. [`soc_top.sv`](../src/soc_top.sv) for instance wiring, reset/clock gates, and pads.
3. [`soc_mesh.sv`](../src/soc_mesh.sv), [`soc_mesh_router.sv`](../src/soc_mesh_router.sv), [`soc_packet_link_endpoint.sv`](../src/soc_packet_link_endpoint.sv), then [`soc_sync_fifo.sv`](../src/soc_sync_fifo.sv) for data movement.
4. [`soc_core_packet_node.sv`](../src/soc_core_packet_node.sv), [`soc_sram_word_service.sv`](../src/soc_sram_word_service.sv), and [`soc_spi_nor_boot.sv`](../src/soc_spi_nor_boot.sv) for execution and startup.
5. [`soc_four_phase_bridge.sv`](../src/soc_four_phase_bridge.sv) and the host, mailbox, and stream endpoint sources for boundary protocols.
6. [`chip_core.sv`](../../../asic/src/chip_core.sv) and [`chip_top.sv`](../../../asic/src/chip_top.sv) for logical pad integration.
7. [`sw/firmware/README.md`](../../../sw/firmware/README.md) for linker/image conventions; [`verification.md`](verification.md) for checked and unchecked behavior.

## Bottom line

The RTL implements a boot-gated two-core RV32E SoC with independent private SRAMs, packetized memory/MMIO access over an eight-router XY mesh, an SPI-NOR image loader, a clockless FourPhaseCore bridged to synchronous services, and polled serial/peripheral interfaces. Digital simulation, strict lint/elaboration, tooling tests, and bounded leaf formal evidence do not imply production software readiness, board/electrical qualification, physical CDC sign-off, or backend/PnR completion.

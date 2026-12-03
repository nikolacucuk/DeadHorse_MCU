# Deadhorse MCU pad-ring and memory integration map

> **Qualification status: integration in progress.** This is the approved
> native-MCU integration contract. The real hierarchy passed lint/elaboration
> and 26 directed processes cover boot, DMA updates, reset/restart and native
> pad traffic. Full acceptance remains blocked by the missing native USB
> sampling witness; electrical/physical qualification is open. See the
> [integration status](../../hw/ip/deadhorse_mcu/docs/deadhorse-asic-integration-status.md).
> Historical Ibex-only or Riscay-mesh results do not qualify this integration.

The physical 1x1 pad ring is unchanged: **12 input-only, 40 bidirectional,
2 analog**, dedicated clock/reset, and 18 supply cells. This map assigns
every native peripheral a dedicated interface, exposes six reset controls,
and leaves two bidirectional pads spare. No cross-peripheral pad mux or
working JTAG transport is implied.

This is a pad-ring map, not package bump IDs, bond-wire coordinates or a board
connector assignment. USB/pad electrical and physical sign-off remain open.
See the [USB pad feasibility assessment](usb_pad_feasibility.md) for the
documented IE/OE and 3.3-V operating-range blockers.

## Design intent: why this mapping changed

The previous map described peripherals implemented outside the MCU. Keeping
those labels after replacing the SoC would make a pad appear usable even when
its driver, receiver or software register no longer belonged to the selected
design. This map therefore follows the **native peripheral signal all the way
to the existing pad vector**, while preserving the physical pad cells.

| Decision | Purpose | Consequence for board/software users |
| --- | --- | --- |
| Keep the integer Ibex; emit only the native lower subsystem | Reuse the requested CPU without adding the whole MCU's second performance-core instance or F-enabled software dependency. | Integer application/ROM images; native peripheral registers and lite supervision. |
| Give each peripheral a dedicated interface | RX and TX must remain usable without switching unrelated peripheral functions onto the same pads. | All interfaces are connected concurrently; timer mode and bus turnaround still apply locally. |
| Keep input-only pads for external receive/clock/reset signals | Avoid spending output-capable pads on signals that never need to drive the board. | Twelve input-only pads are fully allocated. |
| Use bidirectional pads for open-drain, QSPI, GPIO, timers and USB | These interfaces need either direction changes or simultaneous sensing of the wire. | Correct OE/IE is part of the interface, not just the output-data assignment. |
| Spend two remaining bidirectional pads on service resets | Preserve distinct native reset controls instead of collapsing their isolation/recovery semantics. | Two spares remain; every external reset needs a defined inactive level. |
| Split primary Ibex SRAM into 16-KiB IMEM and 16-KiB DMEM | Implement the requested 32-KiB total using real byte-wide macros. | Linker, image limits, DMA bounds and physical macro bindings must agree; lite memory is unchanged. |

### Die-side functional pinout

This is an orientation aid, **not** a bond diagram. Signal groups are shown on
their actual die edges; the exact ordering, interspersed supplies and markers
are retained in [the edge lists below](#unchanged-physical-edge-order).

```text
                         NORTH
             analog[1:0] (unused), bidir[39:26]
        spare x2 | AON/USB resets | USB | timers | GPIO
       +--------------------------------------------------+
       |                FIXED PAD RING                    |
 WEST  |                                                  |  EAST
 input |     chip_core -> soc_top -> native MCU            |  bidir[14:25]
 [11:0]|                                                  |  QSPI SCLK/CS
 resets|    16-KiB IMEM + 16-KiB DMEM + 3-KiB retained     |  PWM[0:8]
 clocks|                                                  |
 RX    |     ROM + integer Ibex + native lite/peripherals   |
       +--------------------------------------------------+
          clk/reset | UART TX | SPI | I2C | QSPI DQ[0:3]
                         bidir[0:13]
                            SOUTH
```

```mermaid
flowchart LR
  I["12 input-only pads<br/>RX, sense, clocks, resets"] --> A["Pad adapter<br/>data, OE, IE"]
  B["40 bidirectional pads<br/>36 peripheral + 2 reset + 2 spare"] <--> A
  A <--> N["Native MCU peripherals<br/>no cross-peripheral pad mux"]
  N <--> C["Integer Ibex / lite / DMA"]
  C <--> M["Physical SRAM services"]
  X["2 analog pads<br/>unassigned"] -.-> U["No digital function inferred"]
```

## Source and hierarchy contract

- [chip_top.sv](../src/chip_top.sv): unchanged pad cells and vector ordering.
- [chip_core.sv](../src/chip_core.sv): thin pad/control adapter for
  [soc_top.sv](../../hw/soc/src/soc_top.sv).
- [soc_pad_adapter.sv](../src/soc_pad_adapter.sv): actual native signal-to-vector
  assignments, open-drain equations, OE/IE and reset input routing.
- [ibex_top.sv](../../hw/ip/deadhorse_mcu/build/asic/asic/ibex_top.sv):
  selected integer-only performance CPU, not the whole MCU.
- [SocI1Peripherals.scala](../../hw/ip/deadhorse_mcu/hw/top/reference/src/main/scala/deadhorse/top/SocI1Peripherals.scala):
  native lite hart, peripheral fabrics, UART/SPI/I2C/QSPI/USB, GPIO/timers/PWM,
  DMA and recovery subsystem; emit it without another performance CPU.
- [soc.yaml](../../hw/ip/deadhorse_mcu/hw/top/reference/soc.yaml):
  native map description; split-memory adaptation must agree with RTL/software.
- [slot_defines.svh](../src/slot_defines.svh) and
  [slot_1x1.yaml](../librelane/slots/slot_1x1.yaml): physical counts and edge order.
- [config.yaml](../librelane/config.yaml) and
  [macros_3v3.yaml](../librelane/macros/macros_3v3.yaml): actual synthesis source
  selection and SRAM views/instance placement, to be aligned at handoff.

Logical hierarchy:

```text
chip_top (unchanged pads)
  i_chip_core (pad adapter)
    u_soc
      selected integer ibex_top
      generated native lower MCU subsystem, including lite hart
      split instruction/data SRAM and retained SRAM services
      immutable boot ROM, trusted bootstrap and executable-update control
```

The previous external UART word engine, single-I/O SPI-NOR master, USB CDC
wrapper, Riscay packet mesh and Manchester loopback are not substitutes for
native Deadhorse peripheral instances. There is no dedicated native ADC
player: external ADC traffic uses the general SPI host/DMA.

```mermaid
flowchart TD
  P["chip_top<br/>unchanged GF180 pad cells"] <--> C["chip_core.u_soc<br/>fixed vectors into SoC"]
  C <--> I["u_ibex_platform<br/>integer CPU, ordered bus, boot/update authority"]
  I <--> N["u_platform.u_native<br/>emitted SocI1Peripherals"]
  I <--> R["Immutable ROM"]
  N <--> L["Native lite + recovery + fabrics + DMA"]
  N <--> E["Native UART / SPI / I2C / QSPI<br/>USB / PWM / GPIO / timers"]
  I <--> S["u_platform.u_memory<br/>IMEM and DMEM"]
  N <--> T["u_platform.u_retained<br/>protected lite memory"]
```

The diagram distinguishes composition from implementation: the pad adapter
does not recreate a UART or USB engine, and the selected CPU file is not a
replacement for the native peripheral subsystem. The exact compiled source
closures are the CPU and `lower-update` manifests recorded in the
[evidence ledger](../../hw/ip/deadhorse_mcu/docs/deadhorse-asic-integration-status.md).

## Exact signal assignment

Ascending pad index maps to ascending native vector index within each group.
The [pad adapter](../src/soc_pad_adapter.sv) implements these assignments;
post-synthesis names and connectivity still require physical-flow review.
`OE`/`IE` below refer to core-side output/input enables, not extra pins.

### Capacity accounting

```text
Input-only vector:  [0........6] [7..8] [9.....11] = 12 / 12
                    RX / sense  clocks  resets

Bidir vector:      [0........................35] [36..37] [38..39]
                    peripheral interfaces        resets   spare
                    36                            2        2
                    <----------- 38 allocated ---------->  = 40

Dedicated clock + cold reset: outside both vectors
Analog vector:                2 available, 0 assigned
Supply cells:                 18, not counted as signal I/O
```

### Dedicated clock/reset

| Pad | Native function | Contract |
| --- | --- | --- |
| `clk_PAD` | `mainClock` | 8 MHz main/system clock. |
| `rst_n_PAD` | `coldReset_n` | Active-low cold reset of all domains and loader lock. |

The USB clock is independent 48 MHz. AON uses its approved clock configuration
(nominal 32 kHz); recovery SCL must allow at least eight AON edges per SCL period.
There is no assumed main/USB phase relation.

### Input-only pads: West

| Pad | Native function | Receive/reset intent |
| --- | --- | --- |
| `input_PAD[0]` | Main `uartRx` | UART0 RX; external idle high. |
| `input_PAD[1:2]` | `i1.uartRx[0:1]` | UART1/2 RX; external idle high. |
| `input_PAD[3]` | `i1.spiMiso` | General SPI host MISO. |
| `input_PAD[4]` | `i1.recoveryScl` | Recovery I2C SCL; external pull-up. |
| `input_PAD[5]` | IMU `imuDrdy` | Data-ready input. |
| `input_PAD[6]` | `i1.usbVbus` | Qualified VBUS sense circuit; do not wire USB 5 V directly without review. |
| `input_PAD[7]` | `i1.aonClock` | External AON clock. |
| `input_PAD[8]` | `i1.usbClock` | External 48-MHz USB clock. |
| `input_PAD[9]` | `warmReset_n` | Whole-chip warm reset; loader lock retained. |
| `input_PAD[10]` | `mainCoreReset_n` | Performance epoch reset; accepted work drains. |
| `input_PAD[11]` | `mainServiceReset_n` | Main core/fabric/peripheral reset and USB application flush. |

Internal input pulls remain disabled unless explicitly verified otherwise.
Every external active-low reset needs a defined high inactive board level.

### Bidirectional pads

| Pad | Side | Native function | Drive/receive contract |
| --- | --- | --- | --- |
| `bidir_PAD[0:2]` | South | Main UART TX, UART1/2 TX | Native corresponding TX enables; no RTS/CTS interface. |
| `bidir_PAD[3]` | South | SPI SCLK | `spiEnable` gates output. |
| `bidir_PAD[4]` | South | SPI MOSI | `spiEnable` gates output. |
| `bidir_PAD[5:6]` | South | SPI CS#[0:1] | Two native chip selects with host enable. |
| `bidir_PAD[7]` | South | Host I2C SCL | Receive enabled; output zero; OE only when enabled and SCL pull-low asserted. |
| `bidir_PAD[8]` | South | Host I2C SDA | Receive enabled; output zero; OE only when enabled and SDA pull-low asserted. |
| `bidir_PAD[9]` | South | Recovery I2C SDA | Receive enabled; output zero; OE follows recovery pull-low. |
| `bidir_PAD[10:13]` | South | QSPI DQ[0:3] | Receive enabled; native per-lane output enables. |
| `bidir_PAD[14]` | East | QSPI SCLK | Native clock output and enable. |
| `bidir_PAD[15:16]` | East | QSPI CS#[0:1] | Native per-select enables. |
| `bidir_PAD[17:19]` | East | Actuator[0:2] | Native PWM output/enable. |
| `bidir_PAD[20:25]` | East | Actuator[3:8] | Native PWM output/enable. |
| `bidir_PAD[26:28]` | North | GPIO[0:2] | Receive enabled; native per-bit OE; selector fixed to GPIO. |
| `bidir_PAD[29:32]` | North | Timer[0:3] | Native capture **or** compare per channel; receive enabled, compare OE follows native mode. |
| `bidir_PAD[33:34]` | North | USB D+/D- | Receive enabled; shared native USB TX enable gates both drivers. |
| `bidir_PAD[35]` | North | USB pull-up control | External qualified D+ pull-up switch circuit. |
| `bidir_PAD[36]` | North | `aonServiceReset_n` | Input only, OE=0/IE=1; resets lite/loader/AON transport while preserving lock. |
| `bidir_PAD[37]` | North | `usbServiceReset_n` | Input only, OE=0/IE=1; USB engine/application transport reset. |
| `bidir_PAD[38:39]` | North | Spare | Drivers disabled; no undocumented peripheral assignment. |

There are 36 native peripheral bidirectional-capable pins plus two reset inputs
using bidirectional pads: **38 allocated / 40 available**.
Timers' native capture-or-compare mode is not independent simultaneous capture
and compare on one pin. Different peripheral interfaces remain dedicated.

The selected FD `bi_24t` binding uses active-high OE/IE. Keep `CS`, `SL` and
internal pulls at the reviewed defaults. I2C high level means released, never
actively driven high. Verify reset idle levels and USB/QSPI turnaround using
the actual native IP and pad models.

### RX/TX paths and ownership of the wire

The output enable is a **permission to drive**, not another data bit.
Connecting TX data without its native enable can fight an external device;
connecting only TX leaves a seemingly present peripheral unable to receive.

```text
TRANSMIT
native TX/data -----> adapter -----> pad data -----> board wire
native enable -----> adapter -----> pad OE --------^

RECEIVE
native RX/data <----- adapter <----- pad receiver <-- board wire
                                      ^
                         pad IE must remain enabled

OPEN DRAIN
constant 0 --------> pad data
enabled AND pullLow -> pad OE -----> wire pulled LOW
not driving ----------------------> external resistor pulls HIGH
wire --------------> pad receiver -> native sample (ACK / arbitration / stretch)
```

| Interface | TX path | RX path / turnaround reason |
| --- | --- | --- |
| UART0/1/2 | Dedicated bidirectional-pad TX outputs | Separate input-only RX pads; TX/RX can operate simultaneously. |
| General SPI | SCLK, MOSI and two CS outputs | Dedicated MISO input; two selects share the same SPI wires, not another peripheral's pad assignment. |
| Host I2C | SCL/SDA pull-low controls | Both receivers stay enabled so the host sees stretching, ACK and bus data. |
| Recovery I2C | SDA pull-low control | Dedicated SCL input and sensed SDA; AON service must keep sampling while main is unavailable. |
| QSPI | SCLK/CS outputs plus four independently enabled DQ drivers | All four DQ inputs reach the native controller; enable changes implement command/data turnaround. |
| GPIO | Per-bit data and native OE | Receive path remains available for external inputs. |
| Timers | Compare-mode output and enable | Capture mode releases the driver and samples an external edge. |
| USB FS | Native D+/D- outputs under shared TX enable | Both inputs remain connected for line-state/packet reception; pull-up control is a separate board circuit. |
| PWM/actuators | Nine native output/enable pairs | Output-only function; no fictitious PWM receive capability is claimed. |

```mermaid
sequenceDiagram
  participant H as Native QSPI host
  participant P as DQ pads
  participant F as Selected flash
  H->>P: Command/address with native lane OE asserted
  P->>F: Drive command/address
  H->>P: Release appropriate DQ drivers for read
  F->>P: Return data on active lanes
  P->>H: Sample through enabled receivers
  H->>F: Deassert selected CS at transfer completion
```

This sequence is an ownership sketch, not a new flash timing specification:
lane width, dummy cycles and instruction format come from native QSPI
configuration. CS0 and CS1 select devices on the same bus; boot slots are on
the first device and do not consume the second select.

For I2C the only legal driven level is zero:

| Enabled | Native pull-low | Pad data | Pad OE | Wire intent |
| --- | --- | --- | --- | --- |
| 0 | either | 0 | 0 | Release |
| 1 | 0 | 0 | 0 | Release and sense external high/low |
| 1 | 1 | 0 | 1 | Pull low and sense the actual wire |

For the four timer pads, capture and compare are alternate native modes:

```text
                   same dedicated timer pad
capture mode:   external edge ---> receiver ---> timestamp
                                 driver OFF
compare mode:   compare event ---> driver ------> external signal
                 not independent simultaneous capture + compare
```

### Analog pads

`analog_PAD[1:0]` remain unassigned. Their `asig_5p0` cells do not turn them
into extra digital I/O or establish board-voltage compatibility.

## Memory and production-boot contract

| Region | Address / capacity | Physical intent |
| --- | --- | --- |
| Immutable ROM | Base `0x00000000`, Ibex reset fetch `0x80` | Reproducible production code, not the F-enabled I0 test image. |
| Native QSPI XIP | Base `0x10000000` | Native flash service; both chip selects retain peripheral use. |
| IMEM | `0x20000000..0x20003fff`, 16 KiB | Four banks, each with four parallel 1024x8 byte-lane SRAM macros. |
| DMEM | `0x20004000..0x20007fff`, 16 KiB | Four banks, each with four parallel 1024x8 byte-lane SRAM macros. |
| Retained lite SRAM | Base `0x30000000`, 3 KiB | Four parallel 1024x8 macros, 768 used rows; protected 2-KiB program plus 1-KiB working region. |

The November 27 resize expands the former split 4+4-KiB memory to
16+16 KiB for the primary Ibex only. DMA bounds, arbitration, origin/error
handling, image limits and linker maps change together. There are **36 physical SRAM macros**,
excluding ROM. Placement/PDN paths must match final emitted hierarchy.

CPU and DMA may access both performance banks. Executable IMEM writes require
quiescence, transaction drain and instruction-state invalidation; DMA executable
updates use a controlled reset-held restart, not transparent live hot-patching.
ROM loading executes `fence.i` before entering newly written instructions.
Ordinary resets retain SRAM contents and preserve native reset/loader semantics.

### Why thirty-six macros are required

A 1024x8 macro is **1 KiB**, not a 1024-word 32-bit bank. Four byte lanes
operate at the same row address to supply each 32-bit word. Byte enables
select which lanes are written; they must not be interpreted as row enables.

```text
                   word address selects the same row
                              |
       +----------------------+----------------------+
       |                      |                      |
  +---------+  +---------+  +---------+  +---------+
  | lane 3  |  | lane 2  |  | lane 1  |  | lane 0  |
  |1024 x 8 |  |1024 x 8 |  |1024 x 8 |  |1024 x 8 |
  +----+----+  +----+----+  +----+----+  +----+----+
       |           |           |           |
    [31:24]     [23:16]      [15:8]       [7:0]
       +-----------+-----------+-----------+
                    32-bit bank word

  IMEM:     4 banks x 4 lanes x 1 KiB = 16 KiB
  DMEM:     4 banks x 4 lanes x 1 KiB = 16 KiB
  Retained: 4 lanes x 1 KiB = 4 KiB physical, 3 KiB addressable
                                      768 rows used, 256 unused
  TOTAL:   36 macros, 36 KiB physical, 35 KiB addressable
```

Retained-program protection belongs to the native loader/service boundary,
not to a different memory technology. Leaving spare physical rows unused
does not authorize CPU or DMA access to them. SRAM retention also does not
make arbitrary retained bytes trusted executable code after a reset.

Autonomous cold boot uses a trusted ROM-backed lite bootstrap, then native lite
release of Ibex. Integer ROM reads native QSPI/XIP, verifies and loads an image.
Native DMA does not implement direct QSPI-to-SRAM copying.

First-flash A/B/golden slots are 64 KiB at offsets `0x10000`, `0x20000`,
`0x30000`, subject to adequate device capacity. A versioned image validates
segment bounds, entry, header/payload CRC32 and deterministic fallback.
All-invalid or transport failure stops application execution and preserves
native I2C recovery. CRC provides integrity checking, not authentication.

### Cold-boot trust and fallback flow

```mermaid
flowchart TD
  C["Cold reset"] --> L["Trusted ROM-backed bootstrap<br/>populate protected lite program"]
  L --> S["Native lite starts<br/>QSPI owner handoff and performance release"]
  S --> R["Integer Ibex ROM at reset fetch 0x80"]
  R --> Q{"QSPI initialization succeeds?"}
  Q -->|yes| A["Read and validate slot A at 0x10000"]
  Q -->|no| F
  A --> AV{"Valid bounded image?"}
  AV -->|no| B["Try B at 0x20000"]
  B --> BV{"Valid bounded image?"}
  BV -->|no| G["Try golden at 0x30000"]
  G --> GV{"Valid bounded image?"}
  AV -->|yes| M["CPU copies native XIP data<br/>to IMEM and DMEM; checks CRC"]
  BV -->|yes| M
  GV -->|yes| M
  GV -->|no| F["Stop application execution<br/>native recovery remains the recovery path"]
  M --> V{"Loaded image passes checks?"}
  V -->|no| N["Reject candidate<br/>continue bounded fallback policy"]
  V -->|yes| J["Seal boot / fence.i / enter IMEM"]
```

Slot validation and loading are implemented in integer ROM; this diagram
does not turn native DMA into a QSPI copy engine. See the
[ROM source](../../hw/ip/deadhorse_mcu/sw/boot/asic/rom.c) and
[integration protocol](../../hw/ip/deadhorse_mcu/docs/deadhorse-asic-integration-status.md)
for exact checks, entry handling and recovery limitations.

### Executable DMA update: why arming precedes reset

Ordinary DMA configuration belongs to the performance CPU. Giving lite the
same privilege, or forging the performance origin after reset, would defeat
that ownership boundary. Instead, the running application arms one bounded
descriptor through its private control target. Only that captured descriptor
can run while the CPU is held reset.

```mermaid
sequenceDiagram
  participant A as Performance application
  participant U as Private update controller
  participant D as Native DMA / SRAM
  participant V as Independent staged validator
  participant R as Restart ROM
  A->>U: Descriptor + expected full-bank CRC + entry
  A->>U: Keyed ARM with normal MMIO acknowledgement
  U->>D: Quiesce and drain previously accepted work
  Note over A,U: CPU reset-held before executable writes
  U->>D: Authorize one captured native RX descriptor
  D-->>U: Complete and drain while keeping stalled offers stable
  U->>V: Validate IMEM then DMEM from SRAM readback
  alt CRC and bounds valid
    V-->>U: Valid
    U->>R: One-shot staged entry on restart
    R->>R: Consume handoff, fence.i, enter staged code
    Note over R: Do not reload flash over the staged image
  else Corruption, error or interruption
    V-->>U: Reject or revoke
    Note over A,U: No staged execution and remain fail-closed
  end
```

The expected staged CRC covers both complete 16-KiB memories, not only the
transferred bytes. Software therefore establishes the intended bank contents
before arming. This catches corruption outside the copied subrange too, but
still provides integrity rather than authenticity. Once reset-held, the CPU
cannot poll private status; this is not an external failure-notification ABI.

## Clock/reset domains and restart expectations

The board must provide all three clocks. Merely declaring clocks asynchronous
in SDC prevents invalid synchronous timing assumptions; it does **not** prove
the native crossings or reset release safe.

```mermaid
flowchart LR
  M["clk_PAD<br/>8 MHz"] --> MAIN["Ibex / main bus / SRAM services"]
  A["input_PAD 7<br/>32.768 kHz target"] --> AON["Lite / loader / recovery service"]
  U["input_PAD 8<br/>48 MHz"] --> USB["USB engine"]
  AON <-->|"native handoff / isolation"| MAIN
  MAIN <-->|"native USB transport"| USB
  R["rst_n_PAD<br/>cold reset"] -.-> MAIN
  R -.-> AON
  R -.-> USB
```

| Reset control | Why it remains separate | Interpretation of current directed evidence |
| --- | --- | --- |
| Cold reset | Reestablish bootstrap and loader trust from a known state. | Cold flash boot and application-entry retirement exercised. |
| Warm reset | Reset without silently discarding the retained loader lock. | Current locked-loader policy fails closed; cold recovery is required, not an automatic warm reboot promise. |
| Main-core reset | Restart execution while native service state may persist. | ROM must reinitialize QSPI/XIP; restart and reset-during-XIP exercised. |
| Main-service reset | Reset main service ownership as well as execution. | Lite re-hands QSPI to performance before ROM can use it again. |
| AON-service reset | Isolate/reset lite/loader transport without inventing a main reset. | Continuing main execution and service isolation exercised. |
| USB-service reset | Reset USB engine/application transport independently. | Digital peer exercises reset, VBUS loss and pull-up/turnaround behavior. |

These are functional model-backed witnesses, not exhaustive reset sequences
or physical recovery/removal checks. AON is accelerated in the directed
fixtures; recovery SCL on the board must respect the real AON sampling rate.

### SRAM sampling and physical timing caveat

The functional wrapper deliberately stages memory controls across clock
edges; the macro is not a combinational array. This was necessary to avoid
dropping enable at the same edge on which the actual model samples it.

```text
Performance-bank request
  rising edge N       falling edge N       rising edge N+1
       |                    |                    |
  capture granted      present/stage        macro samples
  bus payload          macro enable         stable controls

Retained-memory socket
                       falling edge N       rising edge N+1
                            |                    |
                       capture request      macro samples
```

See [soc_split_sram](../../hw/soc/src/soc_split_sram.sv),
[soc_retained_sram](../../hw/soc/src/soc_retained_sram.sv) and
[soc_sram_bank](../../hw/soc/src/soc_sram_bank.sv).
These half-cycle paths need explicit physical timing review; passing the
functional model does not establish their setup/hold margin.

## Unchanged physical edge order

The die is 3932 x 5122 um; core bounds are [442, 442, 3490, 4680] um.
[slot_1x1.yaml](../librelane/slots/slot_1x1.yaml) is authoritative for
pad order, not package coordinates.

### South

```text
clk_pad, rst_n_pad,
bidir[0].pad, bidir[1].pad, bidir[2].pad, bidir[3].pad,
bidir[4].pad, bidir[5].pad, dvss_pads[0].pad,
bidir[6].pad, bidir[7].pad, bidir[8].pad, bidir[9].pad,
bidir[10].pad, bidir[11].pad, bidir[12].pad, bidir[13].pad
```

### East

```text
dvdd_pads[0].pad, dvss_pads[1].pad,
bidir[14].pad, bidir[15].pad, bidir[16].pad, bidir[17].pad,
bidir[18].pad, bidir[19].pad,
dvdd_pads[1].pad, dvss_pads[2].pad,
bidir[20].pad, bidir[21].pad, bidir[22].pad, bidir[23].pad,
bidir[24].pad, bidir[25].pad,
vss_pads[0].pad, vdd_pads[0].pad,
dvss_pads[3].pad, dvdd_pads[2].pad
```

### North

```text
analog[1].pad, analog[0].pad,
bidir[39].pad, bidir[38].pad, bidir[37].pad, bidir[36].pad,
bidir[35].pad, bidir[34].pad, dvss_pads[4].pad,
bidir[33].pad, bidir[32].pad, bidir[31].pad, bidir[30].pad,
bidir[29].pad, bidir[28].pad, bidir[27].pad, bidir[26].pad
```

### West

```text
dvdd_pads[5].pad, dvss_pads[7].pad,
vdd_pads[1].pad, vss_pads[1].pad,
inputs[11].pad, inputs[10].pad, inputs[9].pad,
inputs[8].pad, inputs[7].pad, inputs[6].pad,
dvdd_pads[4].pad, dvss_pads[6].pad,
inputs[5].pad, inputs[4].pad, inputs[3].pad, inputs[2].pad,
dvdd_pads[3].pad, dvss_pads[5].pad,
inputs[1].pad, inputs[0].pad
```

## Supply and qualification boundary

Supply groups remain six DVDD, eight DVSS, two VDD and two VSS cells.
With power pins/default FD pads, the retained wrapper joins core and I/O
supplies. Verify that topology against actual board and library limits.

Final acceptance requires current generated inputs, full hierarchy compilation/
elaboration, twelve recognized memory instances, real boot/image-failure tests
and each native peripheral's pad-level RX/TX or applicable input/output witness.
Source presence or old XML is not a pass. USB electrical compliance, physical
CDC, timing, DRC/LVS, package bonding and tapeout sign-off are separate.

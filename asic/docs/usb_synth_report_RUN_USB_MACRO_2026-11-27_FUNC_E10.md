# USB peripheral hard-macro synthesis and physical implementation report

**Run:** `RUN_USB_MACRO_2026-11-27_FUNC_E10`  
**Design:** generated native `Usb` | GF180MCU D | `gf180mcu_fd_sc_mcu7t5v0`  
**Status:** isolated macro flow reports its configured gating checks clear under the saved functional-clock profile and output multicycle exceptions; **parent integration and final qualification remain open**.

The study identifies E10 as the best completed macro experiment in its recorded comparison. It is an improved isolated physical candidate, not an unconditional proof of USB timing, functional correctness, electrical compliance, or full-chip sign-off. This report reads saved evidence; no EDA flow, functional test, or formal proof was rerun for its preparation.

**Area reference:** **12.901981 mm² = 100%**, as requested. Every area percentage below uses this same reference, not the USB boundary or nominal die. Tool utilization and instance-count distributions are different quantities and are not represented as reference-area percentages. Boundary, mapped and physical area figures are nested or alternative snapshots, not quantities to add.

[Overview](#1-at-a-glance) · [Architecture](#2-architecture-and-boundary) · [Area and memory](#3-area-and-memory) · [Mapping](#4-mapped-synthesis) · [Source attribution](#5-source-and-endpoint-attribution) · [Constraints](#6-clocks-and-constraint-qualification) · [Stage audit](#7-flow-stage-audit) · [Physical and timing](#8-timing-and-physical-results) · [Comparison](#9-candidate-comparison) · [Views](#10-views-and-provenance)

## 1. At a glance

| Metric | Saved result | % of reference | Scope |
|---|---:|---:|---|
| Macro boundary | **0.385330983 mm²** | **2.98660%** | LEF `611.855 × 629.775 µm`; excludes parent halo and routes |
| Macro core rectangle | 0.356360 mm² | 2.76206% | Inside boundary |
| Yosys mapped cells | **0.179049293 mm²** | **1.38777%** | 5,461 mapped cells; before physical optimization |
| Yosys mapped FFs | 0.091987661 mm² | 0.71297% | 1,323 FFs; included within mapped cells |
| Final physical standard cells | 0.229150 mm² | 1.77608% | Final physical metric, not additional to mapped cells |
| Final fill cells | 0.127210 mm² | 0.98597% | Physical filler classification, not a separate design block |
| Internal hard SRAM | **0 mm²** | **0.00000%** | Logical packet storage mapped into standard cells |
| Worst setup / hold slack | **+1.057837 / +0.281884 ns** | — | Merged worst slack with saved exceptions |
| Setup / hold TNS | **0 / 0 ns** | — | Saved merged metrics |
| Slew / capacitance / fanout violations | **0 / 0 / 0** | — | Saved macro metrics, not parent-level electrical closure |
| Local route DRC / Magic / KLayout / LVS | **0 / 0 / 0 / 0** | — | Isolated configured checks, not full-chip sign-off |

```mermaid
flowchart LR
    A["Native Usb RTL<br/>26 ports / 124 signal bits"] --> B["Yosys mapped<br/>5,461 cells"]
    B --> C["Floorplan, PDN,<br/>place and CTS"]
    C --> D["Route and extraction"]
    D --> E["Nine-corner STA<br/>saved 4/3 output exception"]
    D --> F["GDS / LEF / DEF / render"]
    E --> G["Configured macro checks clear<br/>qualification still open"]
    F --> G
```

```mermaid
pie showData
    title USB boundary vs requested reference (mm²)
    "USB boundary" : 0.385330983
    "Reference minus boundary" : 12.516650017
```

The reference remainder is only arithmetic; it does not establish available placeable area.

### Saved layout view

![Saved E10 USB macro render](../final/usb_macro/RUN_USB_MACRO_2026-11-27_FUNC_E10/render/Usb.png)

*Saved KLayout render of the isolated digital block. See its [GDSII](../final/usb_macro/RUN_USB_MACRO_2026-11-27_FUNC_E10/gds/Usb.gds), [alternate KLayout GDS](../final/usb_macro/RUN_USB_MACRO_2026-11-27_FUNC_E10/klayout_gds/Usb.klayout.gds), [LEF](../final/usb_macro/RUN_USB_MACRO_2026-11-27_FUNC_E10/lef/Usb.lef) and [DEF](../final/usb_macro/RUN_USB_MACRO_2026-11-27_FUNC_E10/def/Usb.def). This is not a die, pad ring, package or electrical interface.*

## 2. Architecture and boundary

The native USB macro combines a bus-facing register block, a USB engine, clock-domain-crossing queues and synchronization, and always-on resume/wake logic. D+/D− are represented at the digital boundary by receive inputs, transmit outputs, an enable and a pull-up control; external analog behavior is not established by this view.

```mermaid
flowchart LR
    BUS["App bus / IRQ"] <--> REG["UsbRegisters<br/>adapter + register block"]
    REG --> TX["TX CDC"] --> IN["IN packet buffer"] --> SIE["SIE / USB engine"]
    SIE --> OUT["OUT packet buffer"] --> RX["RX CDC"] --> REG
    SIE --> PIN["dpTx / dnTx<br/>txEnable / pullupEnable"]
    RXPIN["dpRx / dnRx"] --> SIE
    SIE --> E["event / snapshot CDC"] --> REG
    AON["AON resume / wake"] --> REG
```

```text
Usb
├── UsbRegisters
│   ├── RegBlock_17
│   └── BusRegAdapter_17
├── UsbEngine
│   ├── sie and receive/transmit PHY logic
│   ├── UsbControl
│   ├── UsbInBuffer  ── UsbPacketMemory ── 3 × banks_8x8
│   ├── UsbOutBuffer ── UsbPacketMemory ── 3 × banks_8x8
│   ├── UsbBitEnable / ResetRelease
│   └── UsbPadSafety
├── TX, RX, event and snapshot CDC logic
└── reset synchronization and resume/wake logic
```

This source-level navigation tree is not a retained post-map hierarchy. See [Usb.sv](../../hw/ip/deadhorse_mcu/build/asic/lower-update/Usb.sv), [UsbEngine.sv](../../hw/ip/deadhorse_mcu/build/asic/lower-update/UsbEngine.sv), [UsbRegisters.sv](../../hw/ip/deadhorse_mcu/build/asic/lower-update/UsbRegisters.sv) and the [mapped JSON](../librelane/runs/RUN_USB_MACRO_2026-11-27_FUNC_E10/06-yosys-synthesis/06-yosys-synthesis__try01/Usb.nl.v.json). Connectivity diagrams are not evidence of CDC or functional verification.

### Selected physical interface signals

The saved synthesis header has **26 named ports / 124 signal bits**. LEF/DEF include VDD and VSS in addition to the signal bits. Coordinates and all vector pins should be taken from the saved DEF, not from this simplified conceptual boundary.

```text
           North edge: y ≈ 629.50 µm
      dpRx    dnRx      dpTx   dnTx    txEnable  pullupEnable
        │       │         │      │         │          │
    ┌──────────────────────────────────────────────────────────┐
West│ usbClock, aonClock, vbus, usbReset_n, aonReset_n,        │
edge│ wake, usbClockRequest             Usb                    │
    └──────────────────────────────────────────────────────────┘
      appClock   appReset_n   irq   bus pins (not all shown)
           South edge: y ≈ 0.28 µm
```

The sketch locates selected scalar pins by DEF edge, not every signal, vector bit or power rail; it is not a package pinout. For example `dpRx` is at x = 50.68 µm, `dpTx` at x = 254.52 µm, and `pullupEnable` at x = 560.28 µm on the north edge.

In the current [pad adapter](../src/soc_pad_adapter.sv), USB D+/D− transmit and receive share bidirectional pads 33 and 34, receive input enables are high, and pad 35 carries pull-up control. The saved study warns that parent pad Liberty D+/D− transmit arcs require `!IE`; when IE is held high those parent arcs are **untimed, not proven passing**. This adapter is external to the USB hard macro. Parent wiring and electrical assumptions require separate validation.

## 3. Area and memory

```mermaid
flowchart TD
    R["Reference<br/>12.901981 mm² / 100%"] --> B["USB boundary<br/>0.385331 mm² / 2.98660%"]
    B --> C["Macro core rectangle<br/>0.356360 mm² / 2.76206%"]
    C --> P["Physical stdcells<br/>0.229150 mm² / 1.77608%"]
    C --> F["Physical fill<br/>0.127210 mm² / 0.98597%"]
    Y["Earlier mapped-cell snapshot<br/>0.179049 mm² / 1.38777%"] --> FF["Mapped FFs<br/>0.091988 mm² / 0.71297%"]
    Y --> O["Other mapped cells<br/>0.087062 mm² / 0.67479%"]
```

The mapped and physical snapshots have different stages and accounting rules. Neither the core rectangle nor the fill and physical standard-cell figures should be summed with the boundary. The physical figures do not represent exact inclusive RTL-module footprints.

| Final implementation metric | Result |
|---|---:|
| Reported total component count | 17,795 |
| Reported standard-cell count | 8,016 |
| Fill / tap / endcap instances | 9,779 / 2,312 / 304 |
| Internal hard macros / pad cells | 0 / 0 |
| Route wirelength | 233,561 µm |
| Single-cut vias | 33,659 |

OpenROAD class metrics can overlap; in particular, physical classes must not be added as if they were a disjoint logic hierarchy.

### Packet storage

```text
    IN packet path                          OUT packet path
       UsbInBuffer                            UsbOutBuffer
            │                                      │
       UsbPacketMemory                        UsbPacketMemory
         ├─ 8 × 8 bank                         ├─ 8 × 8 bank
         ├─ 8 × 8 bank                         ├─ 8 × 8 bank
         └─ 8 × 8 bank                         └─ 8 × 8 bank
                  └─────── Yosys mapping ─────────┘
                           standard cells
                        no hard SRAM macros
```

The generated [UsbPacketMemory](../../hw/ip/deadhorse_mcu/build/asic/lower-update/UsbPacketMemory.sv) instantiates three [banks_8x8](../../hw/ip/deadhorse_mcu/build/asic/lower-update/banks_8x8.sv) per buffer; each declared bank contains 64 bits before optimization. The saved mapping reports **zero remaining behavioral memories** and final physical metrics report **zero internal macros**. Storage is implemented in digital cells, but its complete inclusive area cannot be recovered exactly after flattening. Do not equate the direct `UsbPacketMemory.sv` tag with all its storage and access logic.

## 4. Mapped synthesis

The [saved Yosys statistics](../librelane/runs/RUN_USB_MACRO_2026-11-27_FUNC_E10/06-yosys-synthesis/06-yosys-synthesis__try01/reports/stat.json) show **5,461 mapped cells**, 81 master types, **1,323 FFs**, no mapped submodules, no inferred latches, no behavioral memories and no processes. The [Yosys check](../librelane/runs/RUN_USB_MACRO_2026-11-27_FUNC_E10/06-yosys-synthesis/06-yosys-synthesis__try01/reports/chk.rpt) reports zero problems; no unmapped cells are recorded. These structural checks are not a functional pass.

| Mapping detail | Saved result |
|---|---|
| Synthesis / ABC | Yosys 0.69, ABC `DELAY 4`, flattened hierarchy |
| Wires / wire bits | 5,445 / 5,543 |
| Mapping time | 5.665 s saved step runtime |
| Synthesis process peak RSS / VMS | 104 MiB / 822 MiB |
| Mapped-cell area | 0.179049293 mm² / 1.38777% |
| Sequential area | 0.091987661 mm² / 0.71297% |
| Other mapped-cell area | 0.087061632 mm² / 0.67479% |

```mermaid
pie showData
    title Mapped cell categories vs requested reference (mm²)
    "Mapped flip-flops" : 0.091987661
    "Other mapped cells" : 0.087061632
    "Reference minus mapped cells" : 12.722931707
```

The remainder is not a placeable-area calculation.

| Dominant mapped master, library prefix omitted | Count | Area mm² | % reference |
|---|---:|---:|---:|
| `dffrnq_1` | 678 | 0.050603750 | 0.39222% |
| `dffq_1` | 624 | 0.039724339 | 0.30789% |
| `mux2_2` | 802 | 0.026408256 | 0.20469% |
| `buf_1` | 849 | 0.011182349 | 0.08667% |
| `mux4_1` | 99 | 0.006954394 | 0.05390% |

## 5. Source and endpoint attribution

The synthesis output is flattened, so exact inclusive per-module mapped areas are **not available**. This analysis counts cells with a single retained source filename and multiplies each master count by its library area. A filename can combine multiple instances. Direct rows are local lower bounds, not complete hierarchical ownership. Multiple/missing source tags remain anonymous.

| Source filename / bucket | Cells | FFs | Area mm² | % reference |
|---|---:|---:|---:|---:|
| Anonymous / mixed | 4,604 | 466 | 0.117122701 | 0.90779% |
| `UsbControl.sv` | 228 | 228 | 0.016319117 | 0.12649% |
| `sie.v` | 79 | 79 | 0.005896307 | 0.04570% |
| `phy_rx.v` | 60 | 60 | 0.004482598 | 0.03474% |
| `UsbPacketMemory.sv` | 52 | 52 | 0.003376218 | 0.02617% |
| `CdcWrite_7.sv` | 50 | 50 | 0.003336704 | 0.02586% |
| `UsbInBuffer.sv` | 44 | 44 | 0.003292800 | 0.02552% |
| `UsbOutBuffer.sv` | 37 | 37 | 0.002770342 | 0.02147% |
| `CdcSync_2.sv` | 36 | 36 | 0.002686925 | 0.02083% |
| `RegBlock_17.sv` | 32 | 32 | 0.002392768 | 0.01855% |
| `BusRegAdapter_17.sv` | 33 | 33 | 0.002265446 | 0.01756% |
| `CdcRead_7.sv` | 30 | 30 | 0.002239104 | 0.01735% |
| `UsbResume.sv` | 29 | 29 | 0.002164467 | 0.01678% |
| `ResetRelease.sv` | 28 | 28 | 0.002089830 | 0.01620% |
| `CdcWrite_5.sv` | 26 | 26 | 0.001699085 | 0.01317% |
| `UsbEngine.sv` | 22 | 22 | 0.001655181 | 0.01283% |
| `Usb.sv` | 18 | 18 | 0.001347853 | 0.01045% |
| `phy_tx.v` | 15 | 15 | 0.001141504 | 0.00885% |
| `CdcRead_5.sv` | 15 | 15 | 0.001119552 | 0.00868% |
| `CdcSync.sv` | 12 | 12 | 0.000895642 | 0.00694% |
| `banks_8x8.sv` | 6 | 6 | 0.000381965 | 0.00296% |
| `UsbBitEnable.sv` | 4 | 4 | 0.000298547 | 0.00231% |
| `UsbRegisters.sv` | 1 | 1 | 0.000074637 | 0.00058% |
| **Total** | **5,461** | **1,323** | **0.179049293** | **1.38777%** |

Areas use the [same-library master histogram](soc_synth_report_RUN_2026-11-23_10-23-40_NATIVE.md), supplemented for seven absent masters by rounded E10 per-master totals in [stat.rpt](../librelane/runs/RUN_USB_MACRO_2026-11-27_FUNC_E10/06-yosys-synthesis/06-yosys-synthesis__try01/reports/stat.rpt). The aggregate differs from Yosys by about 0.0000000004 mm² due to rounding.

The E6 mapped JSON and `stat.json` in the retained `E:\deadhorse_asic_usb_macro_exports\RUN_USB_MACRO_2026-11-27_FUNC_E6` export independently match E10's respective files byte-for-byte by SHA-256. Thus the mapped attribution is the same in these two snapshots; their later physical implementation and timing constraints are not interchangeable. The E6 checkout run folder was absent when this report was prepared.

### 5.1 Anonymous logic: reachable endpoint groups

The following rows partition the **anonymous/mixed** bucket, not additional area. For each anonymous combinational cell, follow all fanout to the first FF, other hard-cell boundary or top-level output/inout. A named row means all reachable first endpoints belong to that one retained FF-source group. Cones reaching multiple groups, unattributed FF endpoints, and FFs without their own source tags stay separate. An independent deterministic forward traversal checked 250 sampled gates against the reverse propagation; this is not formal ownership proof.

```mermaid
flowchart LR
    A["4,604 anonymous / mixed cells<br/>0.117123 mm² / 0.90779%"] --> N["2,464 → one named FF group<br/>0.048029 mm² / 0.37226%"]
    A --> U["1,279 → unattributed FF endpoints<br/>0.031696 mm² / 0.24567%"]
    A --> F["466 anonymous FFs<br/>0.030061 mm² / 0.23300%"]
    A --> S["370 → multiple endpoint groups<br/>0.007086 mm² / 0.05492%"]
    A --> P["25 → top-level boundary only<br/>0.000250 mm² / 0.00194%"]
```

| Exclusive first-endpoint group | Cells | Area mm² | % reference |
|---|---:|---:|---:|
| Unattributed FF endpoints | 1,279 | 0.031696493 | 0.24567% |
| `UsbControl.sv` FF endpoints | 792 | 0.015149075 | 0.11742% |
| `sie.v` FF endpoints | 338 | 0.007531731 | 0.05838% |
| `phy_rx.v` FF endpoints | 192 | 0.003213773 | 0.02491% |
| `UsbInBuffer.sv` FF endpoints | 141 | 0.002873517 | 0.02227% |
| `CdcWrite_7.sv` FF endpoints | 119 | 0.002473990 | 0.01918% |
| `UsbOutBuffer.sv` FF endpoints | 111 | 0.002291789 | 0.01776% |
| `CdcRead_7.sv` FF endpoints | 96 | 0.002171053 | 0.01683% |
| `RegBlock_17.sv` FF endpoints | 120 | 0.002050317 | 0.01589% |
| `phy_tx.v` FF endpoints | 103 | 0.001865920 | 0.01446% |
| `UsbResume.sv` FF endpoints | 94 | 0.001661766 | 0.01288% |
| `UsbPacketMemory.sv` FF endpoints | 80 | 0.001365414 | 0.01058% |
| `BusRegAdapter_17.sv` FF endpoints | 69 | 0.001292973 | 0.01002% |
| `CdcWrite_5.sv` FF endpoints | 59 | 0.001271021 | 0.00985% |
| `CdcRead_5.sv` FF endpoints | 46 | 0.001117357 | 0.00866% |
| `Usb.sv` FF endpoints | 41 | 0.000845152 | 0.00655% |
| `UsbEngine.sv` FF endpoints | 33 | 0.000502701 | 0.00390% |
| `ResetRelease.sv` FF endpoints | 21 | 0.000212934 | 0.00165% |
| `UsbBitEnable.sv` FF endpoints | 6 | 0.000083418 | 0.00065% |
| `UsbRegisters.sv` FF endpoints | 3 | 0.000054880 | 0.00043% |
| Top-level output/inout only | 25 | 0.000250253 | 0.00194% |
| Shared across endpoint groups | 370 | 0.007086106 | 0.05492% |
| Anonymous FFs | 466 | 0.030061069 | 0.23300% |
| **Total anonymous/mixed bucket** | **4,604** | **0.117122701** | **0.90779%** |

The largest named endpoint association is `UsbControl.sv`: direct tags plus uniquely associated upstream anonymous gates sum to **0.031468192 mm² / 0.24390%**. That is a navigation aid, **not an exact or exclusive module footprint**. Optimization can move logic across RTL boundaries, shared cones are excluded, and FF clock/reset inputs are included among endpoints.

## 6. Clocks and constraint qualification

| Domain | Saved period | Frequency | Purpose |
|---|---:|---:|---|
| USB | 20.8333 ns | 48 MHz | USB engine |
| Application | 125 ns | 8 MHz | Bus/register domain |
| Always-on | 30,517.5781 ns | 32.768 kHz | Resume and wake |

```mermaid
flowchart LR
    APP["Application domain<br/>125 ns"] <-->|"FIFO / synchronizers"| USB["USB domain<br/>20.8333 ns"]
    AON["Always-on domain<br/>30,517.5781 ns"] <-->|"wake / resume paths"| APP
    USB --> OUT["Digital USB outputs<br/>4-cycle setup / 3-cycle hold exception"]
```

The saved [SDC](../final/usb_macro/RUN_USB_MACRO_2026-11-27_FUNC_E10/sdc/Usb.sdc) applies **setup 4 / hold 3 multicycle exceptions** to `dpTx`, `dnTx`, `txEnable` and `pullupEnable`, as well as CDC maximum-delay bounds and hold cuts and false paths from resets and `vbus`. The saved study attributes the exception to a divide-by-four bit-enable cadence and unchanged pad/output budgets. This is a timing **assumption needing independent endpoint, enable-cadence, reset, protocol and parent-capture validation**, not a blanket claim that every external transition has a four-period deadline. A changed cadence can invalidate it.

The maximum output delay remains **15.3377 ns**, with an assumed load of **0.0729** in the tool's capacitance units. The parent SDC was not changed to apply an equivalent exception, and pad arcs and parent routing are not proved by the isolated macro result. The generated Liberty/SDF lack qualified reset/VBUS timing arcs. CDC/RDC, USB electrical behavior and parent pad timing remain open.

```text
48 MHz clock:   ↑         ↑         ↑         ↑         ↑
                launch      1         2         3      setup 4
Saved exception └──────────────────────────────────────►
Hold adjustment:                                      3 cycles
```

The diagram illustrates the SDC cycle count, not measured output waveforms or proof of a protocol deadline. In the generated source, `phy_tx` updates `tx_state_q`, `data_q` and `nrzi_q` under `clk_gate_i`; `phy_rx` similarly updates `dp_pu_q`. [UsbPadSafety](../../hw/ip/deadhorse_mcu/build/asic/lower-update/UsbPadSafety.sv) also gates drive and pull-up controls combinationally with reset and VBUS, whose port paths are false-pathed. Those asynchronous effects require separate timing and safety treatment.

## 7. Flow-stage audit

The [logical-stage ledger](../librelane/runs/RUN_USB_MACRO_2026-11-27_FUNC_E10/logical-stages.csv) records **80 logical stages and 78 attempts**: 61 completed-state entries, 16 clear checkers, one lint-warning violation entry, and two skipped stages. The flow log records final-view saving and **“Flow complete.”** A completed state is not itself a physical sign-off claim.

```mermaid
flowchart LR
    A["01–05 lint / header<br/>41 warnings"] --> B["06–12 mapping / checks / pre-STA"]
    B --> C["13–30 floorplan / PDN / placement"]
    C --> D["31–39 repair / placement / CTS / route"]
    D --> E["40–58 antenna / detailed route / RCX / STA"]
    E --> F["59–74 IR / GDS / DRC / LVS"]
    F --> G["75 equivalence skipped"]
    G --> H["76–79 setup / hold / slew / cap checkers clear"]
    H --> I["80 manufacturability report"]
```

| IDs | Steps covered | Saved disposition and qualification |
|---|---|---|
| 01–05 | Verilator lint; timing-construct, error and warning checkers; JSON header | 01 and 05 completed; 02–03 clear; **04 reports 41 non-gating lint warnings** |
| 06–09 | Yosys synthesis, unmapped/synthesis checks, netlist assignment checker | 06 completed; 07–08 clear; 09 completed |
| 10–12 | SDC and macro-instance checks; pre-PNR STA | Completed; completion alone is not timing closure |
| 13–23 | Floorplan, RC values, macro antenna properties, power connections and placement, rows, taps/endcaps and PDN/route obstructions | Completed; there are no internal hard macros |
| 24–30 | Initial/global and IO placement, custom IO, DEF template, Verilog header, power-grid checker | 24–29 completed; 30 power-grid check clear |
| 31–39 | Mid-PNR STA, design repair, manual/detailed placement, CTS, post-CTS timing repair and global routing | Completed |
| 40–49 | Antenna check, global-route repair, port diodes, heuristic insertion, antenna repair, resizer/STA, detailed routing, obstruction removal and recheck | All completed **except 43 heuristic diode insertion skipped**; one pre-repair antenna violation and no post-repair net/pin violations |
| 50–58 | Route DRC, disconnected-pin and wirelength reports/checkers, fill, cell frequencies, RC extraction, post-PNR STA | 50 and 52 clear; other stages cataloged completed, but **54 wirelength checker was internally skipped** because its threshold was unset |
| 59–66 | IR drop, Magic/KLayout streamout, render, LEF, antenna properties, XOR and checker | 59–65 completed; 66 XOR check clear |
| 67–74 | Magic/KLayout DRC and checkers, SPICE extraction, overlap check, Netgen LVS and checker | 67–68 and 71/73 completed; 69–70, 72 and 74 clear |
| 75–80 | EQY, setup, hold, slew, max-cap checkers and manufacturability report | **75 EQY skipped**; 76–79 clear; 80 completed |

The configured skips correspond to disabled heuristic diode insertion and `RUN_EQY=false`. A skipped EQY stage is **not equivalence verification**. The saved lint log breaks its 41 warnings into **34 `UNUSEDSIGNAL`, 4 `SYNCASYNCNET`, and 3 `PINCONNECTEMPTY`**. The catalog does not contain a separate density result: **density is unverified**.

```text
Recorded attempt runtime sum: 287.85 s (not an independent wall-clock measurement)
  KLayout DRC         107.340 s   ██████████████████████
  detailed routing     37.161 s   ████████
  post-PNR STA         22.445 s   █████
  Yosys synthesis       5.665 s   █
```

Grouped archive directory numbers are logical-stage indices, whereas original attempt directories are compactly numbered after skipped stages. Use the ledger and stage-status mapping, not directory numbers alone, to identify an attempted step. The grouped archive is evidence, not a native resume directory.

## 8. Timing and physical results

### 8.1 Post-route timing

The nine-row table is from the saved [post-PNR STA summary](../librelane/runs/RUN_USB_MACRO_2026-11-27_FUNC_E10/58-openroad-stapostpnr/58-openroad-stapostpnr__try01/summary.rpt). All reported setup and hold violation counts are zero under the saved constraints.

| RC / PVT corner | Setup worst slack ns | Hold worst slack ns |
|---|---:|---:|
| nominal / TT 25°C 3.30 V | +8.7881 | +0.7982 |
| nominal / FF −40°C 3.60 V | +11.9651 | +0.2956 |
| nominal / SS 125°C 3.00 V | +1.0811 | +1.8529 |
| min / TT 25°C 3.30 V | +8.7978 | +0.7846 |
| min / FF −40°C 3.60 V | +11.9703 | +0.3067 |
| min / SS 125°C 3.00 V | +1.1012 | +1.8282 |
| max / TT 25°C 3.30 V | +8.7767 | +0.8147 |
| max / FF −40°C 3.60 V | +11.9589 | **+0.2819** |
| max / SS 125°C 3.00 V | **+1.0578** | +1.8829 |

```text
worst setup  0 ├─► +1.058 ns  max / SS
worst hold   0 ├►  +0.282 ns  max / FF
```

Worst setup is `dnRx → _9421_` in the USB path group; worst hold is `dpRx → _9337_`. These are mapped instance names, not source module ownership. `timing__setup__ws` and `timing__hold__ws` are worst-slack metrics; clipped WNS metrics report zero when there is no negative slack.

The corner reports record **76 unannotated drivers per corner**, with `timing__unannotated_net_filtered__count=0`; the filter report includes bus-interface signals. Parent routing and interface parasitics must be independently qualified. Output multicycle/false-path assumptions and incomplete reset/VBUS timing arcs remain material to the result.

### 8.2 Route, DRC, LVS and power

| Check or metric | Saved result | Scope / caveat |
|---|---|---|
| Detailed-route DRC | 0 final errors | Iterations recorded 9, 1, 1, then 0 |
| Magic DRC / KLayout DRC / XOR | 0 / 0 / 0 | Configured isolated-block checks |
| Illegal overlap / power-grid violations | 0 / 0 | Power-grid check includes VDD and VSS |
| Netgen LVS | Circuits match uniquely | Tool invoked with `-blackbox`; no separately black-boxed macro internals claimed |
| Final antenna net / pin violations | 0 / 0 | One prior violation repaired; 27 input pins lack antenna-gate information |
| Critical / other disconnected pins | 0 / 27 | Saved study identifies the latter as unused bus inputs; recheck parent connectivity |
| Density / long-wire limit | **Unverified** | No density checker; wirelength threshold unset and checker internally skipped |
| Modeled merged total power | 20.505425 mW | Activity/model estimate, not measured workload power |
| Nominal-TT VDD / VSS IR drop | 1.061 / 0.833 mV | Source locations absent; not package-aware supply sign-off |

The pre-repair antenna violation was on `bus_bits_wdata[5]` at `hold1064/I`; the saved post-repair report records zero net/pin violations. Final metrics record five antenna-cell instances and two diode insertions. The run also reports unsupported `LEF58_ENCLOSURE` handling for Via1–Via4 and unknown IO-site warnings; clean configured DRC reports do not erase those modeling caveats.

```mermaid
flowchart TD
    R["Routing: final DRC 0"] --> A["Antenna repair<br/>final net / pin count 0"]
    A --> G["KLayout / Magic streamout"]
    G --> D["DRC / XOR / LVS checkers clear"]
    D --> L["Isolated layout evidence"]
    L --> O["Still open: density, parent integration,<br/>pad / package, CDC and functional qualification"]
```

## 9. Candidate comparison

The [saved study](usb_hardmacro_feasibility_20261126.md) compares E6, E9 and E10 under their respective recorded constraints:

| Run | Worst SS / TT setup (ns) | SS register-to-register (ns) | Max-SS slew / cap / fanout | Hold violations |
|---|---:|---:|---|---:|
| E6 | −5.400 / −0.193 | +0.487 | 0 / 2 / 2 | 0 |
| E9 | +1.081 / +8.788 | +1.738 | 3 / 0 / 0 | 0 |
| **E10** | **+1.058 / +8.777** | **+1.867** | **0 / 0 / 0** | **0** |

```text
                  E6            E9            E10
SS overall      −5.400 ns     +1.081 ns     +1.058 ns
SS reg→reg      +0.487 ns     +1.738 ns     +1.867 ns
slew/cap/fanout   0/2/2         3/0/0         0/0/0
```

These are not a like-for-like physical-speedup measurement: E9/E10 apply the multicycle output exception, while E6 used the earlier constraint. Relative to E6, the study records `CTS_DISTANCE_BETWEEN_BUFFERS: 100` and `GRT_DESIGN_REPAIR_MAX_SLEW_PCT: 20`; the latter addresses the residual E9 slew issue. E10's overall SS slack is slightly lower than E9's while its SS register-to-register slack is higher. The constraint changes and physical changes are both essential context.

## 10. Views and provenance

The [published E10 directory](../final/usb_macro/RUN_USB_MACRO_2026-11-27_FUNC_E10/) has **37 files totaling 112,658,250 bytes**. Every published file was independently matched by SHA-256 and size with the saved [run final directory](../librelane/runs/RUN_USB_MACRO_2026-11-27_FUNC_E10/final/): **37 matched, 0 missing, 0 differing, 0 source-only**. This verifies equality of these two saved copies, not the correctness of the flow or a fresh comparison with the native volume.

All **30 locally available RTL/config entries** in the [saved input manifest](../librelane/run-control/RUN_USB_MACRO_2026-11-27_FUNC_E10/usb_macro_inputs.sha256) match the current checkout. The three referenced PDK Liberty hashes use Linux `/workspace` paths and were not independently rehashed from the Windows host. The manifest identifies GF180MCU D and PDK commit `792ef67037d74c8c51811eab3ce23cf793491296`; this does not independently establish current PDK-content identity.

| View | Size | SHA-256 |
|---|---:|---|
| Primary GDS and KLayout GDS, each | 4,971,636 bytes | `d49aef514518a5cf75b3dd2db15540264ee30b3855775ef041c624cc9ffb8553` |
| Saved PNG render | 383,556 bytes | `46c407d4cd107461f7c85595902a923fd08974c536aa33e75b074f78c2535820` |
| E10 mapped JSON | — | `66347f3dc9979cf04f3b8ba3abd350bec359306e131a6cd31f95abebd2179046` |

See also the saved [metrics](../final/usb_macro/RUN_USB_MACRO_2026-11-27_FUNC_E10/metrics.json), [SDC](../final/usb_macro/RUN_USB_MACRO_2026-11-27_FUNC_E10/sdc/Usb.sdc), [LEF](../final/usb_macro/RUN_USB_MACRO_2026-11-27_FUNC_E10/lef/Usb.lef), [DEF](../final/usb_macro/RUN_USB_MACRO_2026-11-27_FUNC_E10/def/Usb.def), [Liberty](../final/usb_macro/RUN_USB_MACRO_2026-11-27_FUNC_E10/lib/), [SDF](../final/usb_macro/RUN_USB_MACRO_2026-11-27_FUNC_E10/sdf/) and [SPEF](../final/usb_macro/RUN_USB_MACRO_2026-11-27_FUNC_E10/spef/) views.

| Saved view type | Count |
|---|---:|
| GDS streams | 3 |
| Liberty / SDF / SPEF | 9 / 9 / 3 |
| Netlist / powered netlist | 1 / 1 |
| DEF / LEF / ODB / Magic / SPICE / Verilog header | 1 each |
| Render / SDC | 1 / 1 |
| JSON / CSV, including header and metrics | 2 / 1 |

## 11. Bottom line

E10 is a compact **0.385331 mm² / 2.98660%** digital hard-macro candidate with no internal hard SRAM. Its configured isolated timing and physical checks are clear under the saved multicycle assumptions. It is **not** qualified for full-chip integration or USB sign-off: validate the exception and pad arcs, restore qualified reset/VBUS timing models, and complete functional, CDC/RDC, parent physical and electrical checks.
 
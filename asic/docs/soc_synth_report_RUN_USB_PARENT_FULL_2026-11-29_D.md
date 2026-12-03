# Deadhorse MCU SoC synthesis and physical implementation report

**Run:** `RUN_USB_PARENT_FULL_2026-11-29_D`  
**Target:** wafer.space 1×1, GF180MCU D / `gf180mcu_fd_sc_mcu7t5v0`  
**Disposition:** flow completed and GDS generated; **not full timing, electrical or manufacturing sign-off**.

The [saved run](../librelane/runs/RUN_USB_PARENT_FULL_2026-11-29_D/) and its [published views](../final/usb_parent/RUN_USB_PARENT_FULL_2026-11-29_D/) are the measured evidence. The [November 17 report](soc_synth_report_RUN_2026-11-17_18-55-02.md) supplies the report structure and visual style, not run-specific results. No synthesis, physical flow, functional test or formal proof was rerun for this report.

**Area reference: 12.901981 mm² = 100%**, as specified for this report series. All area percentages below use that fixed reference. It is not necessarily the placeable core area: IO and marker footprints extend outside the core, while OpenROAD utilization uses its own accounting. Mapped cell area, physical cell area and macro rectangles are different stage measurements and must not be blindly added.

[Overview](#1-at-a-glance) · [Hierarchy](#2-run-specific-hierarchy) · [Synthesis](#3-mapped-synthesis) · [Area](#4-memory-macro-and-area-breakdown) · [Logic attribution](#5-digital-logic-attribution) · [Physical](#6-physical-implementation) · [Timing](#7-clocks-timing-and-electrical-results) · [Stages](#8-flow-stages-and-checks) · [Views](#9-views-and-provenance)

## 1. At a glance

| Metric | Saved result | Scope |
|---|---:|---|
| Die rectangle | 20.139704 mm² | 3,932 × 5,122 µm |
| Mapped parent digital cells | **2.493121568 mm² / 19.32356%** | 91,798 digital cells; excludes IO, USB, SRAM and markers |
| Mapped parent FFs | 1.084305869 mm² / 8.40418% | 15,099 FFs, included in digital area |
| 36 SRAM macro rectangles | **5.594887908 mm² / 43.36456%** | 36 × 1024 × 8 physical macros |
| USB macro rectangle | **0.383780508 mm² / 2.97459%** | One `Usb` hard macro including its internal layout |
| Digital + SRAM + USB | **8.471789984 mm² / 65.66271%** | Area arithmetic across mapped logic and macro rectangles, not utilization |
| Final reported stdcell area | 4.478860 mm² / 34.71451% | Physical-stage metric; not additive to mapped digital |
| Post-route setup / hold WNS | **+1.223979 / +0.139670 ns** | Worst saved result across nine STA corners |
| Setup / hold violation counts | **0 / 0 in all nine corners** | Post-route checker result under saved run constraints |
| Electrical-rule violations | **47 slew / 130 cap / 24 fanout** | Worst per-corner counts; some checks are non-gating |
| KLayout DRC | **957 raw, 957 pad-waived, 0 unwaived** | Raw DRC remains nonzero |
| Primary GDS | **203,348,366 bytes** | Published final view SHA-256 verified against run copy |

```mermaid
flowchart LR
    A["RTL / lint"] --> B["Yosys mapping<br/>91,798 parent digital cells"]
    U["USB macro views"] --> C["Floorplan<br/>36 SRAM + USB + markers"]
    B --> C --> D["Placement / CTS / route"]
    D --> E["RCX / nine-corner STA"]
    D --> F["Stream-out / physical checks"]
    E --> G["Setup and hold checks clear<br/>under saved PnR constraints"]
    F --> H["Raw KLayout DRC 957<br/>waived as pad CUP.3"]
    E --> I["Slew/cap/fanout findings remain"]
```

### Actual saved full-chip view

![Saved parent D chip layout render](../final/usb_parent/RUN_USB_PARENT_FULL_2026-11-29_D/render/chip_top.png)

*Saved flow render, not reconstructed artwork. See the [primary GDSII](../final/usb_parent/RUN_USB_PARENT_FULL_2026-11-29_D/gds/chip_top.gds) and [DEF](../final/usb_parent/RUN_USB_PARENT_FULL_2026-11-29_D/def/chip_top.def). The image does not establish sign-off.*

```mermaid
pie showData
    title Mapped parent logic and macro footprints against 12.901981 mm²
    "Mapped parent digital" : 2.493121568
    "36 SRAM rectangles" : 5.594887908
    "USB boundary" : 0.383780508
    "Reference minus these figures" : 4.430191016
```

The remaining slice is arithmetic, **not available routable area**. It includes the pad-ring and five marker/branding footprints because those are not broken out in this chart. USB internal cell area is already inside the USB boundary and is not added separately.

## 2. Run-specific hierarchy

The mapped netlist is flattened except for hard macro leaves. This hierarchy combines retained macro instance paths with the named source-level integration blocks; it is not an inclusive post-map area tree.

```mermaid
flowchart TD
    T["chip_top<br/>pad ring / markers"] --> C["i_chip_core"]
    C --> S["u_soc"]
    S --> I["u_ibex_platform<br/>Ibex / boot / interconnect"]
    I --> P["u_platform"]
    P --> M["u_memory<br/>IMEM and DMEM"]
    P --> R["u_retained"]
    P --> N["u_native<br/>LiteCore / DMA / peripherals"]
    M --> IM["IMEM<br/>4 banks × 4 byte lanes"]
    M --> DM["DMEM<br/>4 banks × 4 byte lanes"]
    R --> RT["Retained<br/>4 byte lanes"]
    N --> U["usb : Usb<br/>E14 hard macro"]
```

```text
chip_top
|-- pad ring / five wafer.space marker and identity macros
`-- i_chip_core.u_soc.u_ibex_platform.u_platform
    |-- u_memory.u_imem.bank0..3.lane0..3   16 SRAM leaves
    |-- u_memory.u_dmem.bank0..3.lane0..3   16 SRAM leaves
    |-- u_retained.u_retained.lane0..3       4 SRAM leaves
    |-- u_pads
    `-- u_native
        |-- LiteCore / DMA / peripheral logic
        `-- usb                                  1 E14 macro
```

The [mapped netlist JSON](../librelane/runs/RUN_USB_PARENT_FULL_2026-11-29_D/06-yosys-synthesis/chip_top.nl.v.json) establishes 36 SRAM leaves and one USB leaf. These are physical macro counts, not a software-visible memory map or functional test result.

## 3. Mapped synthesis

| Setting / check | Run D result |
|---|---:|
| Yosys | 0.70, git `28ba3cb926fe376fa05ebfc1b921747d011d4557` |
| Top ports / bits | 5 / 56 |
| Mapped wires / bits | 92,187 / 92,238 |
| Total mapped leaves | **91,914** |
| Parent digital / IO / hard macro leaves | **91,798 / 74 / 42** |
| Parent FFs | **15,099** |
| Unmapped / inferred latches / Yosys check errors | **0 / 0 / 0** |
| Lint errors / warnings | **0 / 852** |
| Synthesis runtime | **2 min 33.314 s** |

The [Yosys stat](../librelane/runs/RUN_USB_PARENT_FULL_2026-11-29_D/06-yosys-synthesis/reports/stat.json) Liberty-known total is **4.435621568 mm² / 34.37938%**: parent digital cells **2.493121568 mm² / 19.32356%** plus 74 IO cells **1.942500000 mm² / 15.05583%**. IO cell area is at the die boundary and is not necessarily inside the reference core. SRAM, USB and marker leaf geometries are not included in this Liberty-known sum.

| Common mapped master | Count |
|---|---:|
| `nand2_1` | 12,869 |
| `buf_1` | 12,411 |
| `dffrnq_1` | 10,863 |
| `mux2_2` | 8,468 |
| `oai21_1` | 7,005 |
| `nor2_1` | 4,878 |
| `aoi22_1` | 4,025 |
| `dffq_1` | 3,971 |

The parent contains one `Usb` hard-macro leaf; E14's internal gates are not counted in the parent mapping table.

## 4. Memory, macro and area breakdown

| Component | Count | Footprint mm² | % reference | Accounting basis |
|---|---:|---:|---:|---|
| Parent mapped digital | 91,798 | 2.493121568 | 19.32356% | Mapped Liberty area |
| IMEM SRAM | 16 | 2.486616848 | 19.27314% | Four banks, 16 KiB physical |
| DMEM SRAM | 16 | 2.486616848 | 19.27314% | Four banks, 16 KiB physical |
| Retained SRAM | 4 | 0.621654212 | 4.81828% | 4 KiB physical |
| **All SRAM** | **36** | **5.594887908** | **43.36456%** | Sum of three banks above |
| USB hard-macro boundary | 1 | 0.383780508 | 2.97459% | Includes internal USB layout |
| Five wafer.space markers | 5 | 0.124201903 | 0.96266% | Marker/identity rectangles |
| 74 synthesis IO cells | 74 | 1.942500000 | 15.05583% | Pad boundary cells, not pad spacers |

Each SRAM lane is `301.300 × 515.810 µm`, **0.155413553 mm² / 1.20457%**. Four lanes form a **0.621654212 mm² / 4.81828%** physical 4-KiB bank. The total is **36 KiB of physical SRAM macros**; do not infer CPU/software accessibility from the physical capacity alone.

```text
All SRAM       5.594888 mm²   43.36456%   ###########################################
  IMEM         2.486617 mm²   19.27314%   ###################
  DMEM         2.486617 mm²   19.27314%   ###################
  retained     0.621654 mm²    4.81828%   #####
Parent logic   2.493122 mm²   19.32356%   ###################
USB boundary   0.383781 mm²    2.97459%   ###
```

The three bank bars subdivide the SRAM total and must not be added a second time.

### 4.1 Saved macro placement

Resolved configuration places SRAMs north-facing. Coordinates are µm; row grouping is schematic and not to scale:

```text
  USB macro: (600,3900)
  Retained lanes                  x=520,870,1220,1570                    y=2920
  DMEM bank2 lanes / bank3 lanes  x=520..1570 / 1920..2970               y=2320
  DMEM bank0 lanes / bank1 lanes  x=520..1570 / 1920..2970               y=1720
  IMEM bank2 lanes / bank3 lanes  x=520..1570 / 1920..2970               y=1120
  IMEM bank0 lanes / bank1 lanes  x=520..1570 / 1920..2970               y=520
```

Macro rectangles exclude routing channels, halos, PDN and filler.

### 4.2 USB interior: do not double-count

The retained E14 USB macro's standalone mapped standard cells occupy **0.178302925 mm² / 1.38198%**, with FFs **0.092659392 mm² / 0.71818%** ([E14 parent-run area evidence](soc_synth_report_RUN_USB_PARENT_FULL_2026-11-27_F.md)). Those cells lie **inside** its **0.383780508 mm² / 2.97459%** LEF boundary and must not be added to either parent digital logic or the USB footprint.

![Saved E14 USB hard-macro render](../final/usb_macro/RUN_USB_MACRO_2026-11-27_FUNC_E14/render/Usb.png)

*Standalone macro view; this is not parent-level electrical or timing qualification. The USB macro was hardened against the earlier PDK revision; see the caveat in [provenance](#9-views-and-provenance).*

## 5. Digital logic attribution

Yosys flattened the parent, so exact inclusive per-module area cannot be recovered. The following table groups cells by a single retained `src` filename; filenames can aggregate instances and synthesis can propagate source tags. Rows are tagged contributions, **not full module area or proven exclusive ownership**. The USB hard macro is outside these parent digital totals.

| Source filename / bucket | Cells | FFs | Area mm² | % reference |
|---|---:|---:|---:|---:|
| Anonymous / mixed | 76,790 | 92 | 1.415717408 | 10.97287% |
| `PwmChannel.sv` | 1,215 | 1,215 | 0.090683712 | 0.70287% |
| `ibex_register_file_ff.sv` | 992 | 992 | 0.074039706 | 0.57386% |
| `LiteCore.sv` | 921 | 921 | 0.068744883 | 0.53282% |
| `RegBlock_4.sv` | 561 | 561 | 0.041875635 | 0.32457% |
| `ibex_cs_registers.sv` | 471 | 471 | 0.035180275 | 0.27267% |
| `DmaEngine.sv` | 480 | 480 | 0.035090272 | 0.27198% |
| `RegBlock.sv` | 396 | 396 | 0.029564954 | 0.22915% |
| `WatchdogChannel.sv` | 334 | 334 | 0.024928691 | 0.19322% |
| `MainTimers.sv` | 349 | 349 | 0.024643315 | 0.19100% |
| `SpiHost.sv` | 367 | 367 | 0.024599411 | 0.19066% |
| Other source-tagged cells | 8,922 | 8,921 | 0.628053306 | 4.86788% |
| **Parent digital total** | **91,798** | **15,099** | **2.493121568** | **19.32356%** |

Per-master values are reconstructed from the rounded per-type [Yosys stat report](../librelane/runs/RUN_USB_PARENT_FULL_2026-11-29_D/06-yosys-synthesis/reports/stat.rpt) with the inferred 2.1952 µm² cell-area quantum. The sum reconciles exactly to the Yosys digital total; arithmetic reconciliation does not establish ownership.

### 5.1 Anonymous gates by first reachable endpoint

For anonymous combinational gates, fanout is associated with the first sequential, macro, pad or top-port boundary. Shared terminal groups stay shared. This is endpoint association, not module ownership; clock/reset fanin and optimization across source boundaries affect interpretation. A separate forward-traversal cross-check was not run specifically for D.

```mermaid
flowchart LR
    A["Anonymous / mixed<br/>76,790 cells"] --> S["Shared endpoints<br/>11,008 / 0.221296 mm²"]
    A --> L["LiteCore FF endpoints<br/>7,955 / 0.135108 mm²"]
    A --> P["PwmChannel FF endpoints<br/>7,240 / 0.120053 mm²"]
    A --> I["Ibex register-file FF<br/>3,736 / 0.076819 mm²"]
    A --> O["Other endpoint groups<br/>33,132 cells"]
```

| Anonymous gate first-endpoint group | Cells | Area mm² | % reference |
|---|---:|---:|---:|
| Shared across endpoint groups | 11,008 | 0.221295917 | 1.71521% |
| `LiteCore.sv` FF endpoints | 7,955 | 0.135107974 | 1.04719% |
| `PwmChannel.sv` FF endpoints | 7,240 | 0.120053293 | 0.93050% |
| `ibex_register_file_ff.sv` FF endpoints | 3,736 | 0.076818829 | 0.59540% |
| `DmaEngine.sv` FF endpoints | 3,111 | 0.064505952 | 0.49997% |
| `WatchdogChannel.sv` FF endpoints | 2,427 | 0.043458374 | 0.33683% |
| `soc_ibex_interconnect.sv` FF endpoints | 2,501 | 0.042101741 | 0.32632% |
| `ibex_cs_registers.sv` FF endpoints | 2,535 | 0.040433389 | 0.31339% |
| `RegBlock_4.sv` FF endpoints | 1,789 | 0.032712870 | 0.25355% |
| `LoaderControl.sv` FF endpoints | 1,356 | 0.022355917 | 0.17328% |
| Other endpoint categories | 33,132 | 0.616873152 | 4.78197% |
| **Anonymous/mixed total** | **76,790** | **1.415717408** | **10.97287%** |

The residual endpoint bucket contains other named FF endpoints, **821 cells with no reachable terminal**, and **92 anonymous sequential/special cells**. No area is assigned to an invented module. The two attribution tables describe the same logic population from different angles; do not add them together.

## 6. Physical implementation

| Final metric | Result | Interpretation |
|---|---:|---|
| DEF component count | 350,361 | Includes physical-only instances |
| Final stdcells / macros / pad-ring cells | 170,009 / 42 / 1,136 | Physical categories, not a mapped logic-growth ratio |
| Fill / tap / endcap count | 179,174 / 40,420 / 12,368 | Fill area and class accounting differ from mapped area |
| Final stdcell area | **4.478860 mm² / 34.71451%** | Physical-stage metric |
| Final macro area | 6.102870 mm² / 47.30181% | 36 SRAM + USB + five markers |
| Pad-ring area | 5.271000 mm² / 40.85419% | Includes 1,062 pad spacers |
| Fill area | 2.286120 mm² / 17.71914% | Not spare area or an additive logic budget |
| Detailed-route wirelength | 12,995,537 µm | Saved detailed-route metric |
| Modeled power total | 36.190 mW | Activity/model estimate, not measured operating power |

OpenROAD utilization is **82.0163% total / 65.8742% stdcell** by its own metric. Do not interpret these as percentages of the user reference area.

```mermaid
pie showData
    title Final physical instance counts (350,361 total)
    "Fill cells" : 179174
    "Tap cells" : 40420
    "Endcap cells" : 12368
    "Pad-ring cells" : 1136
    "Hard macros" : 42
    "Other stdcells / repair cells" : 117221
```

The count classes can overlap in some OpenROAD metrics; this pie is a count partition constructed from the saved final census and is distinct from area percentages.

## 7. Clocks, timing and electrical results

The project [base SDC](../librelane/chip_top.sdc) constrains three asynchronous clock groups:

| Clock | Period / frequency | Interpretation |
|---|---:|---|
| `clk_PAD` | 500 ns / **2 MHz** | Diagnostic main clock; does not validate the native 8 MHz target |
| `usb_ext_48m` | 20.833333 ns / **48 MHz** | Independent USB clock |
| `aon_ext_32k` | 30,517.578 ns / **32.768 kHz** | Independent always-on clock |

The base SDC applies 100 ns main-clock IO delays and 4.1667 ns USB IO delays. Asynchronous clock groups mean these constraints do not establish CDC correctness.

The project base [chip_top.sdc](../librelane/chip_top.sdc) was not changed for this run. Physical implementation used the separate [PnR-only constraint file](../librelane/chip_top_pnr.sdc), which sources the base SDC and adds **1.6 ns hold uncertainty on the CLK pin of each of the 36 SRAM macros**. The saved `final/sdc/chip_top.sdc` is the exported PnR constraint snapshot and includes this SRAM uncertainty; it is not evidence that the base SDC itself was modified. The post-route report therefore demonstrates timing under that PnR constraint set; it must not be described as a base-SDC-only run. The guard targets the SRAM clock capture paths that failed in earlier candidates. USB macro SPEF annotation remains a qualification concern; configured SPEF paths alone do not prove successful consumption.

### 7.1 Nine-corner post-route timing

| Corner | Setup WNS / TNS (ns) | Hold WNS / TNS (ns) | Setup / hold violations | Cap / slew / fanout violations |
|---|---:|---:|---:|---:|
| `nom_tt_025C_3v30` | +9.1618 / 0 | +0.4491 / 0 | 0 / 0 | 130 / 0 / 24 |
| `nom_ff_n40C_3v60` | +12.0698 / 0 | **+0.1397 / 0** | 0 / 0 | 130 / 0 / 24 |
| `nom_ss_125C_3v00` | +1.2276 / 0 | +1.1964 / 0 | 0 / 0 | 130 / 47 / 24 |
| `min_tt_025C_3v30` | +9.1894 / 0 | +0.4491 / 0 | 0 / 0 | 130 / 0 / 24 |
| `min_ff_n40C_3v60` | +12.0873 / 0 | **+0.1397 / 0** | 0 / 0 | 130 / 0 / 24 |
| `min_ss_125C_3v00` | **+1.2240 / 0** | +1.1964 / 0 | 0 / 0 | 130 / 47 / 24 |
| `max_tt_025C_3v30` | +9.1300 / 0 | +0.4491 / 0 | 0 / 0 | 130 / 0 / 24 |
| `max_ff_n40C_3v60` | +12.0488 / 0 | **+0.1397 / 0** | 0 / 0 | 130 / 0 / 24 |
| `max_ss_125C_3v00` | +1.2335 / 0 | +1.1964 / 0 | 0 / 0 | 130 / 47 / 24 |

The saved post-route STA reports zero setup and hold violations at all nine corners. The tightest setup path is `bidir_PAD[33]` → USB macro FF `_9380_` at min-SS, with **+1.223979 ns** slack. Tightest hold is an AON-domain FF path `_159712_` → `_159444_` at FF, with **+0.139670 ns**. The SRAM hold repair was targeted by the added uncertainty; this report is not evidence that the earlier SRAM paths were analyzed without that margin.

### 7.2 Main-clock minimum-period estimates

The clock reports also compute clock-specific `period_min` / Fmax estimates. These are **diagnostic estimates**, not certified maximum operating frequencies.

| Process corner | RC views | `clk_PAD` min period / Fmax | USB min period range / Fmax range | AON min period / Fmax |
|---|---|---:|---:|---:|
| TT, 25°C / 3.3 V | min / nom / max | 61.82 ns / 16.18 MHz | 9.67–9.76 ns / 103.37–102.46 MHz | 31.39 ns / 31.86 MHz |
| FF, −40°C / 3.6 V | min / nom / max | 35.31 ns / 28.32 MHz | 5.59–5.71 ns / 178.79–175.28 MHz | 18.32 ns / 54.59 MHz |
| SS, 125°C / 3.0 V | min / nom / max | **124.54 ns / 8.03 MHz** | 19.41–19.58 ns / 51.51–51.08 MHz | 62.70 ns / 15.95 MHz |

```text
Estimated main-clock Fmax (diagnostic, MHz)
SS   8.03  ########
TT  16.18  ################
FF  28.32  ############################
```

The worst-corner main estimate is only slightly above the intended 8 MHz target, and the run's actual main constraint was 2 MHz. Do not claim 8 MHz operation is qualified from this estimate; the estimate does not close functional behavior, IO timing, CDC/reset, package effects, macro characterization or electrical rules.

### 7.3 Electrical constraints and open violations

Saved metrics report max capacitance **130 in every corner**, max slew **47 in each SS corner**, and max fanout **24 in each corner**. `MAX_SLEW_VIOLATION_CORNERS` and `MAX_CAP_VIOLATION_CORNERS` are empty/unrestricted selections in the resolved configuration; checker log messages saying “No max … violations found” must not be read as clearance when the metrics contain violations.

The SS electrical audit identifies:

- Slew: 36 pad PAD pins at about **1.62 ns** against a 1.0 ns limit, plus 11 pad output-enable pins about **0.147 ns** beyond the limit.
- Capacitance: 54 top-level PAD ports against a default 0.2 pF threshold, plus 34 `clk_PAD2CORE` CTS leaf buffers and four wire buffers.
- Fanout: 16 wire nets, three `load_slew` buffers, one Ibex clock leaf and four pad `Y` pins.

These are pad/clock-boundary findings, not evidence that the USB macro itself is the violating source. Any boundary-model or constraint changes require separate review.

## 8. Flow stages and checks

The saved [flow log](../librelane/runs/RUN_USB_PARENT_FULL_2026-11-29_D/flow.log) ends with **“Flow complete.”** All 80 numbered stage directories have `state_out.json`; no retry/attempt directories were found. Their serialized runtimes sum to **4:43:49.546** (not wall-clock elapsed time); KLayout DRC was longest at **2:19:09.442**. Stage completion means an output state exists, not that every metric is clear.

```mermaid
flowchart LR
    A["01–12<br/>lint / synthesis / initial STA"] --> B["13–39<br/>floorplan / PDN / placement / CTS"]
    B --> C["40–55<br/>route / RCX / post-route STA"]
    C --> D["56–65<br/>IR / stream-out / filler"]
    D --> E["66–75<br/>density / DRC / LVS"]
    E --> F["76–80<br/>timing & electrical checkers"]
    F --> G["Flow complete<br/>physical/electrical caveats remain"]
```

All 80 numbered stages completed with `state_out.json`; the exact stage-directory index is:

| ID | Stage directory |
|---:|---|
| 01 | `01-verilator-lint` |
| 02 | `02-checker-linttimingconstructs` |
| 03 | `03-checker-linterrors` |
| 04 | `04-checker-lintwarnings` |
| 05 | `05-yosys-jsonheader` |
| 06 | `06-yosys-synthesis` |
| 07 | `07-checker-yosysunmappedcells` |
| 08 | `08-checker-yosyssynthchecks` |
| 09 | `09-checker-netlistassignstatements` |
| 10 | `10-openroad-checksdcfiles` |
| 11 | `11-openroad-checkmacroinstances` |
| 12 | `12-openroad-staprepnr` |
| 13 | `13-openroad-floorplan` |
| 14 | `14-openroad-dumprcvalues` |
| 15 | `15-odb-checkmacroantennaproperties` |
| 16 | `16-odb-setpowerconnections` |
| 17 | `17-openroad-padring` |
| 18 | `18-odb-manualmacroplacement` |
| 19 | `19-openroad-cutrows` |
| 20 | `20-openroad-tapendcapinsertion` |
| 21 | `21-odb-addpdnobstructions` |
| 22 | `22-openroad-generatepdn` |
| 23 | `23-odb-removepdnobstructions` |
| 24 | `24-odb-addroutingobstructions` |
| 25 | `25-openroad-globalplacementskipio` |
| 26 | `26-odb-applydeftemplate` |
| 27 | `27-openroad-globalplacement` |
| 28 | `28-odb-writeverilogheader` |
| 29 | `29-checker-powergridviolations` |
| 30 | `30-openroad-stamidpnr` |
| 31 | `31-openroad-repairdesignpostgpl` |
| 32 | `32-odb-manualglobalplacement` |
| 33 | `33-openroad-detailedplacement` |
| 34 | `34-openroad-cts` |
| 35 | `35-openroad-stamidpnr-1` |
| 36 | `36-openroad-resizertimingpostcts` |
| 37 | `37-openroad-stamidpnr-2` |
| 38 | `38-openroad-globalrouting` |
| 39 | `39-openroad-checkantennas` |
| 40 | `40-odb-diodesonports` |
| 41 | `41-odb-macropindiodeinsertion` |
| 42 | `42-openroad-repairantennas` |
| 43 | `43-openroad-stamidpnr-3` |
| 44 | `44-openroad-detailedrouting` |
| 45 | `45-odb-removeroutingobstructions` |
| 46 | `46-openroad-checkantennas-1` |
| 47 | `47-checker-trdrc` |
| 48 | `48-odb-reportdisconnectedpins` |
| 49 | `49-checker-disconnectedpins` |
| 50 | `50-odb-reportwirelength` |
| 51 | `51-checker-wirelength` |
| 52 | `52-openroad-fillinsertion` |
| 53 | `53-odb-cellfrequencytables` |
| 54 | `54-openroad-rcx` |
| 55 | `55-openroad-stapostpnr` |
| 56 | `56-openroad-irdropreport` |
| 57 | `57-magic-streamout` |
| 58 | `58-klayout-streamout` |
| 59 | `59-klayout-xor` |
| 60 | `60-checker-xor` |
| 61 | `61-klayout-antenna` |
| 62 | `62-checker-klayoutantenna` |
| 63 | `63-klayout-sealring` |
| 64 | `64-klayout-render` |
| 65 | `65-klayout-filler` |
| 66 | `66-klayout-density` |
| 67 | `67-checker-klayoutdensity` |
| 68 | `68-magic-drc` |
| 69 | `69-klayout-drc` |
| 70 | `70-checker-magicdrc` |
| 71 | `71-checker-klayoutdrcpadwaiver` |
| 72 | `72-magic-spiceextraction` |
| 73 | `73-checker-illegaloverlap` |
| 74 | `74-netgen-lvs` |
| 75 | `75-checker-lvs` |
| 76 | `76-checker-setupviolations` |
| 77 | `77-checker-holdviolations` |
| 78 | `78-checker-maxslewviolations` |
| 79 | `79-checker-maxcapviolations` |
| 80 | `80-misc-reportmanufacturability` |

Three configured steps were explicitly gated off: `OpenROAD.RepairDesignPostGRT`, `OpenROAD.ResizerTimingPostGRT` and `Yosys.EQY`. The wirelength-threshold checker was skipped because no threshold was configured. These skipped checks are not passes. Stages 41–42 include nested macro-diode placement/rerouting and diode-insertion/check substeps.

### 8.1 Physical check scope

| Check | Saved result | Scope / caution |
|---|---|---|
| Route DRC / disconnected pins | 0 / 0 | Saved route and connectivity metrics |
| Magic DRC | 0 | Saved Magic deck result |
| KLayout DRC | **957 raw CUP.3 / 957 waived / 0 unwaived** | Waiver classifier identifies unchanged-PDK pad geometry; raw markers remain in the report |
| Manufacturability summary | **DRC failed** | Headline counts all 957 raw KLayout markers despite the waiver checker |
| KLayout antenna / density / XOR | 0 / 0 / 0 | Saved configured checkers |
| Netgen LVS | Match, zero reported differences | Black-box/internal macro scope limits; not proof of transistor-level SRAM/USB LVS |
| IR | Nominal-TT only; grids connected | VDD worst drop 0.545 mV; VSS rise 0.353 mV. `VSRC_LOC_FILES` is unset, so accuracy is limited |
| Functional / CDC / formal / official precheck | Not established by this report | No simulation, formal or precheck rerun |

The PDK CUP.3 pad-waiver classification is scoped; it does not waive user-design geometry or other rule findings.

## 9. Views and provenance

All **36** run `final/` files were compared with the corresponding published files by size and SHA-256: **36 matched, zero differed or were missing**, totaling **2,820,592,752 bytes**. The published directory also contains `VIEWS.sha256`; it is a manifest, not an extra run-view file. This verifies the saved checkout copies, not a fresh native-volume comparison.

| View | Size | SHA-256 |
|---|---:|---|
| [Primary GDSII](../final/usb_parent/RUN_USB_PARENT_FULL_2026-11-29_D/gds/chip_top.gds) | 203,348,366 bytes | `d5ed68a21d55475f9ae035fe160e894ac758b275f62f5e5bd8b1d00fbd83caa4` |
| [Chip render](../final/usb_parent/RUN_USB_PARENT_FULL_2026-11-29_D/render/chip_top.png) | 3,485,630 bytes | `60da014e44d7e07bdf202263b072855c213ea8cb514d697516dc8bbb1abaa980` |
| [DEF](../final/usb_parent/RUN_USB_PARENT_FULL_2026-11-29_D/def/chip_top.def) | 150,272,743 bytes | `7c8e2ce11d8c02b1819eaaef4ae01ca9737c5a6fdcdf311a7a65ac531f65f769` |

Other saved outputs include [metrics](../final/usb_parent/RUN_USB_PARENT_FULL_2026-11-29_D/metrics.json), the exported [PnR SDC snapshot](../final/usb_parent/RUN_USB_PARENT_FULL_2026-11-29_D/sdc/chip_top.sdc), [Liberty](../final/usb_parent/RUN_USB_PARENT_FULL_2026-11-29_D/lib/), [SPEF](../final/usb_parent/RUN_USB_PARENT_FULL_2026-11-29_D/spef/), [SDF](../final/usb_parent/RUN_USB_PARENT_FULL_2026-11-29_D/sdf/) and [SPICE](../final/usb_parent/RUN_USB_PARENT_FULL_2026-11-29_D/spice/).

The [run input manifest](../librelane/run-control/RUN_USB_PARENT_FULL_2026-11-29_D/usb_parent_inputs.sha256) identifies PDK revision `2fdf40d5736413bb321c31418462aefc17b919b8` and standard-cell library `gf180mcu_fd_sc_mcu7t5v0`. The manifest SHA-256 is `09f628ac282e665d2d351a9683bec99142498752d551b7aef7ec9951870cb690`; it records source and configuration inputs. Selected entries: `chip_top.sv` `fe6019f5e105d83fbe2979796fa55e2620c11ef159c12982f5fdb01a863f43e5`; `chip_core.sv` `c8c343a27d93baa4bdb8e881d1ce72b61e60cf042eac164decc0310e116d1b8a`; `config.yaml` `fea231226db0f62d4a6299e7eee366a21fd7039d86b82e33a7a4e36f2400cacb`; base SDC `ccd5a59c75d1d51ebb79a7b24bfa6cd45d015c0c76d222ac4d7983e4e8d5de32`; PnR SDC `358ff5b02b4fcf07fd07e9fe6ff9e95158bfbdfaf79e8db21057d701f0b575c1`.

The selected retained E14 USB macro GDS currently hashes to `b6a19da641a7b159e217172ddedf8683ee4bcee1b0155c0ba8cb7ebb85d67961`; it was hardened under PDK revision `792ef67037d74c8c51811eab3ce23cf793491296`. This mixed-revision integration requires qualification. A SPEF path in resolved configuration does not prove correct macro parasitic annotation.

## 10. Bottom line

Run D completes physical implementation; its nine-corner post-route reports show zero setup and hold violations, with **+0.1397 ns** minimum hold slack under the PnR-only **1.6 ns SRAM-clock hold uncertainty**. This changed constraint set means the clean checker disposition is not evidence of an RTL timing improvement over the previous run. Its worst-corner clock-path estimate is **8.03 MHz** for `clk_PAD`, but the actual main constraint is diagnostic **2 MHz**, so this is not an 8 MHz functional-frequency qualification.

Raw KLayout CUP.3 markers, max-slew/capacitance/fanout findings, USB macro annotation and cross-PDK qualification remain open. No DRC-clean, fully electrical, functional, CDC or tape-in sign-off claim follows from the generated GDS.

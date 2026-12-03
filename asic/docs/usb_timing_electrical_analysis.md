# USB timing and electrical analysis - RUN_2026-11-24_16-46-27_FULL_GDS

> **Update 2026-11-27.** The pad-boundary gaps recorded below are addressed in
> [usb_closure_report_20261127.md](usb_closure_report_20261127.md): the D+/D- adapter now drives
> `IE = ~txEnable` (no IE/OE overlap, and the `bi_24t` A->PAD / OE->PAD arcs, which exist only
> with IE low, become timed), the SIE sees its own transmit levels while the pad receivers
> are off, VBUS has a timed safety arc instead of a blanket false path, and a justified
> four-period settling window (`set_multicycle_path`) replaces the unconstrained/violating
> single-cycle output budget. The earlier statement that a USB multicycle is unsupported
> because the fan-in includes ungated registers is superseded by the two-class argument in
> the macro SDC. The analysis below remains the record of the pre-fix full-chip run.

Status: **PARTIAL**. The measured all-corner USB repair is now promoted on
explicit user authorization despite retained electrical violations. Candidate C
is preserved as the previous baseline. No production SDC, RTL or Chisel change
was made; the flow config now persists all-nine-corner resizer repair.
The later [isolated USB hard-macro feasibility study](usb_hardmacro_feasibility_20261126.md)
measured a promising seven-cell CRC mapping, but unbuffered reset/interface
checks still fail. That mapping remains pre-layout evidence, not an integrated
timing fix or a hardened macro.

## Implemented partial improvement - 2026-11-26

The existing routed/extracted USB checkpoint was continued from
`OpenROAD.IRDropReport` under the original run tag through attempts 125-149.
All 25 downstream attempts produced output states, through the final
manufacturability step; the installed flow has 83 logical stages. No synthesis
or upstream routing was repeated during promotion. Runtime was 3:07:27.328;
KLayout DRC was the largest stage at 2:04:52.815, with existing resource budgets.

| Metric | Preserved Candidate C | Promoted USB partial repair |
|---|---:|---:|
| Setup corner-entries | 146 | **137** |
| Worst setup slack (ns) | -5.1248 | **-4.8903** |
| Worst register-to-register setup slack (ns) | -3.5601 | **-3.497856** |
| Hold corner-entries | 0 | **0, all nine corners** |
| Minimum hold slack (ns) | +0.2278 | +0.168604 |
| Maximum slew count | 725 | 742 |
| Maximum capacitance count | 254 | 257 |
| Maximum fanout count | 575 | 577 |

The SS setup counts are max 77, nominal 38, minimum 22; TT/FF counts are zero.
This is a partial aggregate improvement, not improvement in every corner
or proof of nine permanently repaired unique paths. The actual resizer edits
were one buffer removal, one insertion and two pin swaps, with no cell resizing.
Fresh rerouting was part of the measured candidate, so the benefit is not
causally isolated. All 32 Candidate C hold-ECO cells remain retained.

The [flow config](../librelane/config.yaml) now sets `RSZ_CORNERS` explicitly
to the same nine entries as `STA_CORNERS`, making all-corner repair persistent
for future flows. This policy does not guarantee reproduction of these exact
counts from a fresh synthesis; the published physical checkpoint is the measured
implementation. No corner was removed, clock relaxed, reset-safety gate removed,
pad replaced, or standalone composite-USB feature added. There was no developed
RTL/Chisel fix to merge; the separate seven-gate block mapping is deferred.

Fresh downstream checks: routing/Magic DRC, antenna, XOR, density and illegal
overlap are zero. KLayout reports 957 raw CUP.3 markers, all verified pad findings
waived by the existing checker, with zero unwaived errors. Netgen reports unique
matching circuits, with SRAM macro internals excluded and **five disconnected
pins per compared circuit**; the OpenROAD disconnected-pin metric is zero.
The IR-drop report warns that `VSRC_LOC_FILES` is absent. Setup gating is TT-only
while hold gating covers all nine corners, so `Flow complete` is not SS setup
closure or electrical/tape-in approval.

The [promoted manifest](../final/RUN_2026-11-24_16-46-27_FULL_GDS/COLLATERAL_MANIFEST.json)
lists all 36 final views, 2,989,346,589 bytes, verified against native/staging
receipts. Primary GDS: 222,660,526 bytes, SHA-256
`d2c37ca374c517defde7ec288dd3965b5b125f2b87bb35a2395c4b2f38b619f7`.
The [previous Candidate C bundle](../final/RUN_2026-11-24_16-46-27_FULL_GDS__candidateC-before-usb-20261126/)
and earlier original baseline are retained unchanged.

With insufficient host space for another multi-gigabyte copy, 34 final views
use NTFS hardlinks to hash-verified **immutable generated archive/checkpoint
files**; the two small metrics files were copied. They are complete native-equal
views, not placeholder paths. Do not modify either hardlinked view or its
checkpoint source in place; new runs must write new attempt directories.
The exact sources are recorded in the
[publication plan](../librelane/run-control/RUN_2026-11-24_16-46-27_FULL_GDS/usb-improvement-promotion-20261126/final-publication-plan.json).
The [handoff receipt](../librelane/run-control/RUN_2026-11-24_16-46-27_FULL_GDS/usb-improvement-promotion-20261126/postrun-summary.json)
contains source/config/PDK hashes, all per-corner results, warnings and stage
runtimes. No functional, CDC/RDC, pad-output/electrical, macro-internal LVS or
production-frequency qualification was performed.

Host `wafer_shell.ps1 -Performance -ExportRun ... -KeepRun` completed and verified
all 149 attempts in the 83-stage grouped archive. Native checkpoints and prior
attempts remain retained. Append export preserves historical archive-root
logs/config/final bytes rather than overwriting them; use the latest canonical
manifest for current final views and the hash-verified
[native-root supplement](../librelane/run-control/RUN_2026-11-24_16-46-27_FULL_GDS/usb-improvement-promotion-20261126/native-root-supplement/)
for current `flow.log`, `error.log`, `warning.log` and `resolved.json`.
Their [inventory](../librelane/run-control/RUN_2026-11-24_16-46-27_FULL_GDS/usb-improvement-promotion-20261126/native-root-inventory.json)
records all four hashes. Precheck was not rerun for this new GDS.
The cumulative root `error.log` retains an older deferred four-antenna entry
and the raw 957 CUP count; these are not fresh checker results. Attempts 131
and 140 respectively verify antenna zero and zero unwaived pad-DRC errors.
The [final publication receipt](../librelane/run-control/RUN_2026-11-24_16-46-27_FULL_GDS/usb-improvement-promotion-20261126/final-publication-verification.json)
records independent verification of all 36 canonical and 36 retained C views,
all nine effective repair/signoff corners, and the archive-index digest.

## Preserved Candidate C diagnosis (before USB promotion)

Source: candidate C STA `timing-recovery-20261125/candC/73-openroad-stapostpnr-try2/<corner>/{max.rpt,violator_list.rpt,clock.rpt,checks.rpt}`
and `asic/librelane/chip_top.sdc`. Numbers marked *(derived)* are arithmetic on those reports.

## Scope of the failures

All 146 setup violations are in clock group `usb_ext_48m` (48 MHz on `input_PAD[8]`, 20.833 ns, propagated clock),
SS corners only: max_ss 87, nom_ss 37, min_ss 22. TT and FF USB setup slack is positive (worst TT +5.25 ns max_tt, +5.45 ns nom_tt).
Hold is 0 in all corners, including USB paths.

## SDC context

- USB D+/D-/pull-up pads `bidir_PAD[33..35]` have input delay (-max) and output delay of 20 % of the USB period = 4.1667 ns
  (the main 500 ns clock uses 100 ns). Clock uncertainty 0.25 ns, derate +/-5 %.
- Main, USB and AON groups are declared asynchronous; async board inputs are false paths.

## Path 1 - worst, -5.1248 ns (max_ss): reg-to-output

`_173291_` (dffrnq_2, `usb._usbUp_r_released`) -> nand3 -> inv -> and2_4 (`usb.engine.release_0.reset_n` gating) -> `bidir_PAD[35]` (`gf180mcu_fd_io__bi_24t`).
Pad 35 is the external pull-up control, not D+/D- transmit data.

| Term | ns |
|---|---|
| Launch clock latency (pad `in_c` 3.388 incl. slew 1.79, plus 4-level CTS tree 4.43) | 7.819 |
| Clk-to-Q | 3.476 |
| Logic (buf 0.88, nand3 0.61, buf 0.93, inv 0.41, and2_4 1.586 into 0.144 pF) | ~4.4 |
| Output pad cell | 5.786 |
| **Data arrival** | **21.541** |
| Required = 20.8333 - 0.25 - 4.1667 (capture latency 0: port delay is referenced at the port) | 16.417 |

The 7.82 ns internal insertion delay is charged against the output budget.
The earlier zero-logic calculation reused loaded clk-to-Q and pad delays;
it was not a physical lower bound. Read-only Liberty probes estimated about
2.96 ns unloaded clk-to-Q and 5.62 ns for a sharp pad input, giving about
16.40 ns against 16.417 ns required. Clock-leaf insertion delays also vary.
This does not prove physical closure is impossible, nor justify removing
the reset/VBUS safety gating. The generic clock-relative output budget on
this quasi-static board control needs an independently justified boundary
model before changing constraints.

## Reg-to-reg paths (86 of 87 in max_ss; worst -3.5601 ns)

Launch `_172714_` (`usb.engine._sie_out_data_o[0]`, dffrnq_2) -> capture `_161308_` (dffrnq_1 D): launch latency 7.710, capture 7.039
(capture 0.671 earlier; CRPR credit 0.471, net skew penalty ~0.20 ns *(derived)*), clk-to-Q 3.364, ~17 combinational cells totalling 16.3 ns
(xor3_2 3.588 + 1.372, or2_2 1.094/0.979, aoi221_1 1.691, or4_4 1.760, or4_2 1.761, ...), setup 0.923, period 20.833, uncertainty 0.25.
Startpoint groups among the top-60 listed violators: `_172714_` (most), `_172451_` (worst -0.867 to `_173416_`), `_172693_` (-0.606),
`_173455_` recovery/removal to `_172703_`/`_172695_` RN pins (-0.546, reset path), `_172711_`, `_172453_`, `_173315_`.
Logic depth, not wire or skew, dominates the CRC16/toggle path. Roughly 17 %
less logic delay is needed, but no fastest-cell bound was established.
Across max_ss there are 87 unique violating endpoints: 78 D, 7 RN recovery
and 1 SETN, plus the pull-up port. The 146 aggregate count sums corner
entries, not distinct endpoints.

## USB-related slew / capacitance / fanout (from `checks.rpt`, script `asic/scripts/sta_electrical_counts.py`)

Totals reproduce the metrics (max_ss slew 725, cap 254 at max_ss/max_ff, fanout 575). Name-matched USB counts
(`usb`, `bidir_PAD[33..35]`, `input_PAD[8]`) are **lower bounds**; most violating pins are anonymous `fanoutNNN`/`wireNNN` buffers
whose domain cannot be read from the name. Full-USB attribution: *not computed*.

| Check | Name-matched USB (lower bound) | Notes |
|---|---|---|
| Max slew | 0 in every corner | total 725 at max_ss; not attributable |
| Max cap | 5 (every corner) | includes `bidir_PAD[33..35]` (3.79 pF vs 0.2 pF limit) and `input_PAD[8]` (3.39 pF); every bidir pad shows the same pad-net load (e.g. `bidir_PAD[0]`), so this is a pad-net load artifact shared across all bidir pads, not USB-specific |
| Max fanout | 63 (every corner) | total 575 |

Per-corner raw numbers: `candC-promotion-20261125/sta-electrical-counts.json`.

## Decision

The consumed RTL is confirmed by the saved resolved config:
`hw/ip/deadhorse_mcu/build/asic/lower-update/UsbEngine.sv`, `Usb.sv`,
`UsbPadSafety.sv`, `sie.v` and their lower-update dependencies. The mapped
CRC path starts at `sie.data_q[8]` and ends at `sie.out_toggle_q[0]`.

An isolated resizer pass explicitly loaded all nine corners and retained
the 32 Candidate C hold ECO cells. It removed one buffer, added one buffer,
and swapped pins on two cells; it resized no cells. Fresh detailed routing,
RCX and nine-corner STA changed setup 146 -> 137, worst setup -5.125 ->
-4.89 ns, and worst register-to-register setup -3.560 -> -3.498 ns. Hold
remained zero with minimum slack +0.169 ns. Slew/cap counts increased to
742/257 from 725/254. This was not a closure result and was not promoted;
the cause of the small timing differences was not isolated by a control
reroute. Evidence is in
[`usb-all-corner-repair-20261126`](../librelane/run-control/RUN_2026-11-24_16-46-27_FULL_GDS/usb-all-corner-repair-20261126/).

D+/D- pads 33/34 have IE tied high, while the foundry Liberty transmit
arcs require `!IE`. Read-only STA probes found no timed paths to those
ports. The transmit outputs must therefore be treated as unverified,
not closed. A blanket USB multicycle is also unsupported: fan-in includes
ungated counters, memories and reset-release paths.

## Required follow-ups (blockers)

1. Review and approve a justified pull-up and D+/D- boundary timing model;
   do not simply false-path or relax internal USB failures.
2. If authorized, evaluate a protocol-preserving CRC/toggle cone
   restructuring and reset-recovery repair in the actual consumed source.
   Pipelining is a candidate, not a proven mandatory fix. Preserve reset
   and VBUS safety and validate functional latency before integration.
3. Re-route, extract all corners and execute all downstream checks for any
   accepted change.    The preserved Candidate C and the latest promoted USB partial repair remain PARTIAL.
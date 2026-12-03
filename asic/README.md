# DeadHorse_MCU ASIC - modified gf180mcu Project Template

Project template for wafer.space MPW runs using the gf180mcu PDK.

This tree vendors the locally modified wafer.space template for DeadHorse_MCU.
The current primary memory is 16+16 KiB with 3-KiB retained lite memory and
36 physical SRAM lanes. Historical twelve-lane configurations below are not
the current source binding. Current saved parent D views are published as
lossless archives; see [publication notes](../docs/publication.md) for
extraction, upstream provenance and the limits of the saved physical evidence.

## Deadhorse execution notes

### Template 1.6.1 and primary SRAM resize

The current Makefile pins PDK
`2fdf40d5736413bb321c31418462aefc17b919b8`; both Nix locks pin template
1.6.1's LibreLane `2221a87e7cebca6ce751e5f06125abef63c58c48`
(3.1.0.dev7). This PDK includes the RC-unit and Magic/Netgen updates.
Precheck 1.8.1 is a separate, still-unrun release gate.

The primary Ibex has **32 KiB total**: 16-KiB IMEM at
`0x20000000..0x20003fff` and 16-KiB DMEM at
`0x20004000..0x20007fff`. The lite core's 3-KiB retained memory is unchanged.
The [macro bindings](librelane/macros/macros_3v3.yaml) and
[PDN grids](librelane/pdn/pdn_3v3_sram.tcl) now describe 36 SRAM leaves:
four four-lane banks per performance memory plus four retained lanes.
Placement is provisional, not physical closure.

Run `make -C asic usb-parent-synth RUN_TAG=RUN_USB_PARENT_FULL_<tag>` for
macro-backed synthesis through `Checker.NetlistAssignStatements`, without
PnR or saved final views. The preserved E14 Usb macro is consumed, not
resynthesized. Its old-PDK qualification does not establish new-PDK
integration or correct macro SPEF annotation. No clock, timing exception
or physical checker is weakened by this target. See the
[resize TODO](docs/template_1_6_1_sram32_todo.md) for current evidence and
remaining gates. Earlier twelve-lane/template-1.6.0 results below are historical.

### November 24 final collateral (historical; not included in publication)

The [run-qualified final bundle](final/RUN_2026-11-24_16-46-27_FULL_GDS/)
contains all 36 saved native final views; its
[manifest](final/RUN_2026-11-24_16-46-27_FULL_GDS/COLLATERAL_MANIFEST.json)
indexes hashes, gate status, and links to the 83-stage/149-attempt
[archive](librelane/runs/RUN_2026-11-24_16-46-27_FULL_GDS/) and
[run-control evidence](librelane/run-control/RUN_2026-11-24_16-46-27_FULL_GDS/).
This is **PARTIAL**, not tape-in approval: USB SS setup and electrical
violations remain; hold is zero in all nine corners. The manufacturability report counts all 957 raw
CUP.3 markers as failed, while the separate pad-waiver checker waived 957 and
found zero unwaived. SRAM internals were excluded from LVS. The 500 ns main
constraint was diagnostic. No top-level LEF or CDL was saved.

### Template 1.6.0 pad checks and precheck

The pinned GF180MCU D PDK is `792ef67037d74c8c51811eab3ce23cf793491296`,
matching template 1.6.0. Its example's two 512x8 SRAMs and their PDN grids
are not this design's twelve 1024x8 lanes; retain the design-specific
[macro bindings](librelane/macros/macros_3v3.yaml) and
[PDN grids](librelane/pdn/pdn_3v3_sram.tcl). The local edge straps also
start with POWER, whereas the template's north-oriented 512x8 example starts
with GROUND. The saved PDN run inserted all twelve grids, but that is not
proof that the adapted straps, power connectivity or IR drop are qualified.

The YAML default excludes CUP, as do template 1.6.0 and precheck 1.7.4.
Make-driven LibreLane runs deliberately override it to run CUP over the whole
design. The user authorizes a standing waiver for CUP.3 findings attributable
to unchanged PDK-provided pad geometry, including the 957 findings in
`RUN_2026-11-24_16-46-27_FULL_GDS`; preserve the raw report and
[isolated pad evidence](librelane/run-control/RUN_2026-11-24_16-46-27_FULL_GDS/template-pad-diagnostic/).
The [raw report](librelane/runs/RUN_2026-11-24_16-46-27_FULL_GDS/71-klayout-drc/71-klayout-drc__try01/reports/drc.klayout.lyrdb)
has SHA-256 `62f307b9b5ca5375e2228506496b8e05ffcc0a56280a1bde83dacf5d85793db8`;
the [candidate GDS](final/gds/chip_top.RUN_2026-11-24_16-46-27_FULL_GDS.candidate.gds)
has SHA-256 `2998082e21474ab7e61276866a69902823a9a755543bd7ad8a75b2f7e25ad31d`.
For each future layout, independently verify pad ownership and matching PDK
geometry before applying the waiver; a marker's location inside a pad
bounding box alone is insufficient. CUP findings from user design geometry,
unmatched CUP.3 findings, and other rules are not waived. This disposition
does not establish packaging or tape-in sign-off. The installed
`Checker.KLayoutDRC` checks only the total metric, so `librelane/config.yaml`
substitutes `Checker.KLayoutDRCPadWaiver` from the local plugin
`plugins/librelane_plugin_deadhorse_cup` (found via `PYTHONPATH`, exported by
the Makefile; the installed package is unchanged). The raw report and the raw
`klayout__drc_error__count` stay intact. The step reads the preceding
`KLayout.DRC` report, requires its input GDS and marker count to match, and
waives a CUP.3 marker only if it equals a pinned standalone marker
(`pad_cup3_baseline.json`, derived from the PDK pad GDS with the pinned CUP
deck) of a PDK pad master, placed by a hierarchical or chip-frame transform
read from the GDS. Each master's geometry must be identical to the PDK view on
every layer. Waived markers become the warning metric
`klayout__drc_error__count__pad_cup3_waived`; the rest become
`klayout__drc_error__count__unwaived` and fail the step. Changed deck or pad
GDS hashes, an unverified master or any unmatched marker waive nothing.
The pins cover `gf180mcu.drc`, its Ruby helpers and `rule_decks/cup.rb`. A hierarchical
marker also needs exactly one report cell entry whose reference is a genuine chip
placement under the report's top cell, and only that top cell's hierarchy is used.
A missing metric or report, a count or input-GDS mismatch, or any classification
failure raises a step error rather than passing; zero errors are still validated.
Isolated run of the real step on the saved checker state (no flow, no GDS or netlist change;
inputs staged under `librelane/run-control/<RUN_TAG>/pad-cup3-isolated-input`; the saved
DRC input recorded in the report's `COMMANDS` must still exist and be byte-identical (SHA-256) to the checked GDS, else the step refuses):
`cd /workspace/asic && PYTHONPATH=/workspace/asic/plugins python3 -m librelane_plugin_deadhorse_cup.isolated_step --state-in <checker state_in.json> --report <raw lyrdb> --gds <checked gds> --out-dir <new dir> --pdk-root /workspace/asic/gf180mcu --design-dir /workspace/asic/librelane librelane/slots/slot_1x1.yaml librelane/macros/macros_3v3.yaml librelane/config.yaml`
Resume under the original `RUN_TAG` with `make librelane-resume FROM=Checker.KLayoutDRCPadWaiver`
only when the flow lane is idle; it writes its own step directory. To classify
a saved raw report without any EDA stage (writes only under `run-control`):
`make pad-cup3-classify RUN_TAG=<run> REPORT=<drc.klayout.lyrdb> GDS=<checked gds>`.
The retained report classifies as 957 waived, 0 unwaived. Regenerate the baseline
with `make pad-cup3-baseline` only for an intentional PDK change and review the diff.
Tests: `python -m unittest tools.dev.tests.test_cup_pad_waiver`.

Official precheck 1.7.4 is available in its pinned Nix shell at
`librelane/run-control/RUN_2026-11-24_16-46-27_FULL_GDS/precheck-1.7.4-source`
(commit `9b4e7dab6af073d02b81ecc368069540d2f67db9`). Its own checks
exclude CUP; run the full-design CUP deck separately when that evidence is
required. CoB checks and the default diagnostic die ID do not establish an
actual packaging selection or production ID.

### USB partial-improvement repair policy

The [flow config](librelane/config.yaml) explicitly sets `RSZ_CORNERS` to
the same nine entries as `STA_CORNERS`, rather than repairing against nominal
TT alone. This retains FF hold coverage while considering SS USB setup.
The user-authorized partial USB repair is now published: setup 146 -> 137,
worst setup -5.1248 -> -4.8903 ns, hold zero in all nine corners. Slew,
capacitance and fanout regress to 742/257/577 and remain reported. Fresh
downstream checks completed; 957 raw pad CUP.3 markers remain waived with
zero unwaived errors. See the [USB analysis](docs/usb_timing_electrical_analysis.md)
for the complete scope, preserved Candidate C and remaining failures.

The [standalone block study](docs/usb_hardmacro_feasibility_20261126.md)
is not an integrated RTL/Chisel fix or a hardened macro. Its seven-cell CRC
mapping is pre-layout evidence only. Independent hardening, custom-pad
integration, corner reduction and composite-USB feature development are
separate work, not part of this partial-improvement promotion.

`make -C asic usb-macro RUN_TAG=RUN_USB_MACRO_<...>` hardens the native
`Usb` boundary on its own, using
[`librelane/usb_macro`](librelane/usb_macro/). The default app profile is the
functional 125-ns profile. `USB_MACRO_PROFILE=diagnostic` selects 500 ns.
**Update 2026-11-27:** `RUN_USB_MACRO_2026-11-27_FUNC_E14` (final RTL with endpoint Halt and
SET_INTERFACE, SDC pad-output multicycle and timed VBUS arc, reviewed lint waivers) has zero
DRC, LVS, antenna, XOR, setup, hold, slew, cap, fanout and lint violations in all nine
corners; the E6/E10 paragraphs below are history. The pad adapter now drives
`IE = ~txEnable` and loops transmit levels to the SIE. The Usb RTL is installed from
`deadhorse.usb.EmitUsbMacro` via `scripts/usb_macro_install_rtl.py`.
`make -C asic usb-parent RUN_TAG=RUN_USB_PARENT_FULL_<...>` runs the full chip with that
macro (saved views under `final/usb_parent/<RUN_TAG>`). Evidence, limits and external gates:
[usb_closure_report_20261127.md](docs/usb_closure_report_20261127.md).

**Preserved Usb hard macro.** E14's views are published verbatim in
[`ip/deadhorse_usb_macro`](ip/deadhorse_usb_macro/README.md) (GDS, LEF, VH,
netlist, 3 SPEF, 9 Liberty; `Usb.sha256` + `e14_inputs.sha256`). This is the
default `USB_PARENT_MACRO_DIR` for every future full chip flow: do not delete,
edit or regenerate it, and do not re-harden Usb unless the Usb RTL/config
changes. `usb-parent-args` verifies both manifests and that
`librelane/usb_parent/overlay.yaml` matches
`scripts/usb_parent_diag_overlay.py --macro-dir ../ip/deadhorse_usb_macro`;
regenerate the overlay after SRAM/macro-placement or source-list changes.
If the input check fails, harden a new macro run and publish a new directory.
The native E14 run stays in `deadhorse_mcu_perf_runs` only because parent
runs B-F (`USB_PARENT_MACRO_RUN=runs/RUN_USB_MACRO_2026-11-27_FUNC_E14`)
reference it; the Windows archive is under `librelane/runs/`.

History: the best 2026-11-27 run before E14 was E6, which adds timing-driven placement. It clears
DRC, LVS, antenna, XOR, hold, register-to-register setup and slew. It fails
setup only on the USB output ports, so it is not promoted and no macro view
is final:

- SS: -5.40 ns.
- TT: -0.19 ns.

Those budgets reuse SS pad delays at every corner, plus 1.0-ns route
allowances. D+/D- transmit timing is absent in the parent because of the
IE-high arc gap. These, and the reset/VBUS cuts and clock-crossing bounds,
are provisional and unqualified. No CDC or skew coverage exists.
Archives are verified in both the checkout and E:.
The coordinator separately published partial E6 and E8 copies under
`asic/final/usb_macro/*__PARTIAL`. Those are not sign-off views, and this
flow does not write them.

`make -C asic usb-parent-diag RUN_TAG=RUN_USB_PARENT_DIAG_<...>` is a
diagnostic-only integration of E6 into the unchanged `chip_top`. It stops
at STAPostPNR and never saves views. `RUN_USB_PARENT_DIAG_2026-11-27_E6_A`
measured -3.87 ns SS on the USB pull-up output (`bidir_PAD[35]`), against
-5.06 ns for the parent at the same stage. Its register-to-register setup
passes in every corner. It has 0 route DRC, 0 antenna violations and 0 GRT
overflow. D+/D- pads 33/34 remain untimed (the IE-high gap). It is PARTIAL.
See the
[macro flow section](docs/usb_hardmacro_feasibility_20261126.md#2026-11-27-independent-usb-macro-flow-not-promoted)
and the
[diagnostic integration](docs/usb_hardmacro_feasibility_20261126.md#diagnostic-chip_top-integration-of-e6-partial-2026-11-27).

### 2026-11-24 cancellation and physical-first recovery policy

The user stopped further synthesis/PnR experiments and reverted the
Scala/Chisel clock-profile changes. Do not restore or regenerate that
candidate. Synthesis already passed: recovery must prioritize SRAM-bank
spacing/orientation, CPU/controller locality, pad-facing placement, routing
channels, PDN and clock skew. RTL changes are a last resort requiring a
proven source defect and explicit approval. Logical signal-pad swaps are
allowed when beneficial, with consistent adapter/SDC/pin-map/test changes;
physical power/ground placement and pad electrical capabilities are preserved.

The published candidate under [`final/`](final/) remains PARTIAL, not a new
floorplan result. As of 2026-11-26 it holds the **all-corner USB partial repair**
(hold 0 in all nine corners; setup 137 USB-only SS; slew 742, cap 257, fanout 577
retained), promoted with explicit user authorization. Candidate C (the previous
hold-repair ECO, setup 146/hold 0) is preserved in
[`final/RUN_2026-11-24_16-46-27_FULL_GDS__candidateC-before-usb-20261126/`](final/RUN_2026-11-24_16-46-27_FULL_GDS__candidateC-before-usb-20261126/);
the original baseline (hold 17) remains preserved in
`final/RUN_2026-11-24_16-46-27_FULL_GDS__baseline-original-20261125/`. See the
[promotion report](docs/candidateC_promotion_report.md) and
[USB analysis](docs/usb_timing_electrical_analysis.md). The paragraph below describes the earlier
baseline publication. Antenna/density/Magic DRC passed; KLayout DRC has 957 CUP.3
markers traced to the pinned pad GDS. Isolated LVS matched with SRAM internals
excluded. Timing/electrical failures remain, and USB-specific work is deferred,
not waived. See the [collateral manifest](final/RUN_2026-11-24_16-46-27_FULL_GDS/COLLATERAL_MANIFEST.json) for identity
and scope, and the [runbook lessons](../docs/waferspace_librelane_flow_runbook.md#floorplan-first-recovery-and-cancellation).

On stop, terminate this run's parent and descendants, verify both lanes idle,
then export **all** attempts and isolated diagnostic/floorplan branches with
`-KeepRun`. Preserve incomplete outputs and native checkpoints. Verify complete
path/size/SHA-256 coverage, not just indexed stages. Do not replace canonical
final views with an unqualified experiment. An isolated full-flow resume can
still autosave native `<RUN_TAG>/final`; fingerprint native and canonical
bundles before/after rather than assuming an alternate save directory isolates
them. Current stopped-run export receipts belong under the original run tag.

The authoritative stopped native copy is
[`native-stop-export-20261124/RUN_2026-11-24_04-49-30_NATIVE500NS_X100`](perf-exports/native-stop-export-20261124/RUN_2026-11-24_04-49-30_NATIVE500NS_X100/):
83 logical stages / 88 attempts, all 1,617 native files verified. The older
default grouped archive has five stale root-log/metrics mappings and is
retained as historical evidence, not overwritten. Isolated floorplan and
timing collateral is already Windows-visible in the checkout-bound
[`run-control` tree](librelane/run-control/RUN_2026-11-24_04-49-30_NATIVE500NS_X100/).
Candidate C's post-route STA was cancelled; its missing output state is not a
pass. No experimental candidate was promoted to `final/`. The
[stop/export receipt](perf-exports/native-stop-export-20261124/stop-export-receipt.json)
records source/export and Windows/container-bind verification, cancellation
evidence, candidate results and retained native checkpoints.

### Historical 2026-11-23 stopped native run and closure plan

The complete current native run is now exported under
[`RUN_2026-11-23_10-23-40_NATIVE`](librelane/runs/RUN_2026-11-23_10-23-40_NATIVE/),
including all 161 numbered attempts; its native checkpoints are retained.
GDS streams were generated, but nine KLayout antenna markers remain, DRC was
cancelled, LVS is unfinished, and routed timing/electrical violations remain.
This is not physical sign-off or verified canonical-final publication.
See the [evidence-backed closure plan](docs/native_mcu_physical_closure_plan_20261123.md)
and its stage ledgers before another run.

The user-approved main-clock physical diagnostic is now 2 MHz (500 ns).
USB remains 48 MHz and AON remains 32.768 kHz. Native emission/timer logic is
still calibrated for 8 MHz; a functionally supported 2-MHz profile requires
the source and validation changes in the plan. The stopped run retains its
original 8-MHz constraints. No new physical run was launched for this change.
The migration evidence below predates this separately authorized flow.

### Approved native-MCU migration

The integration target is the existing integer-only Ibex plus native Deadhorse
lower peripheral/lite subsystems in `hw/soc/src/soc_top.sv`, instantiated from
a thin `chip_core.sv`. Keep `chip_top.sv` and physical pad order unchanged.
The [pad map](docs/pad_map.md) documents the accepted dedicated interfaces,
six reset inputs and two bidirectional spares.

Selected target: 8-MHz main, 48-MHz USB, 4-KiB IMEM, 4-KiB DMEM and 3-KiB
retained lite SRAM (twelve OCD 1024x8 macros). Production ROM must implement
autonomous lite bootstrap, native QSPI/XIP loading, CRC32 A/B/golden fallback
and native recovery. DMA executable writes require quiescence/flush and a
controlled restart; no live-hotpatch guarantee.

The real SoC and unchanged physical top have passed lint/elaboration, and a
directed real-top boot fixture retires the application's first instruction.
Final frozen-input checks include 26 passing directed simulation processes
for boot, DMA executable updates, reset/restart and native pad traffic.
This is not full production qualification: six native USB sampling cases
lack an authenticated witness, and CDC/RDC/exhaustive/physical checks remain
open. See the
[integration status](../hw/ip/deadhorse_mcu/docs/deadhorse-asic-integration-status.md)
for commands, source hashes and stale checkpoints.
Use `make -C asic compile` for both SoC and chip-top lint/elaboration;
`source-check` alone proves presence, not freshness or behavior.
`make -C hw/soc sim-all` deliberately fails until acceptance is complete.
No synthesis/PnR
was requested; do not publish previous final views as evidence for this target.
The retained execution/history notes below are not new-source validation.

### What changed, and why the physical top did not

```mermaid
flowchart LR
  C["Integer CPU manifest<br/>asic/asic"] --> W["SV SoC composition"]
  N["Native peripheral/lite manifest<br/>asic/lower-update"] --> W
  R["Reproducible ROM / bootstrap"] --> W
  W <--> S["12 byte-wide SRAM lanes"]
  W <--> A["Native pad adapter"]
  A <--> P["Unchanged chip_top<br/>same pad cells and edge order"]
```

The generated directories above are under the native IP's `build/` tree.
They are consumed in place so CPU and peripheral closures cannot silently
diverge from a copied snapshot. The lower subsystem is emitted separately
because the requested integer CPU must not be duplicated by the F-enabled
whole-MCU top.

Four SRAM byte lanes form one 32-bit bank. IMEM and DMEM each consume four
lanes; retained lite storage consumes four more, with only 768 rows exposed.
The [macro views/placements](librelane/macros/macros_3v3.yaml),
[PDN grids](librelane/pdn/pdn_3v3_sram.tcl) and
[timing constraints](librelane/chip_top.sdc) must describe that same hierarchy.
Matching twelve names is a useful consistency check, **not** evidence that
placement, power access, half-cycle SRAM paths or timing close.

```text
source-check        -> files present only
compile             -> SoC + unchanged chip-top lint/elaboration
individual sim-*    -> directed functional obligations
sim-all             -> directed tests, then explicit BLOCKED acceptance gate
authorized ASIC run -> separate synthesis / physical verification evidence
```

The gate remains red because a missing native USB sampling witness cannot be
replaced by the broader pad simulation. Preserve that distinction when
reviewing reports or preparing a later synthesis request.

The template guidance below is retained. From workspace-root PowerShell,
use `.\tools\dev\wafer_shell.ps1 -Performance` to enter container
`deadhorse_mcu_perf` with this checkout mounted read-write at `/workspace` and
the pinned `tools/dev/eda/shell.nix`. Runs use either the existing native run
volume or the checkout bind mount; final views, including GDSII, are exported
to `asic/final`. Export native-volume runs to the checkout after completion.
Reuse an available container without recreating it just to change its run
mount. Do not use another checkout's container. In that shell,
`cd /workspace/asic; make librelane-synth` runs synthesis
through `Checker.NetlistAssignStatements` without PnR or final export.
`librelane` and `librelane-condensed` remain full physical flows.
`make -C /workspace/asic librelane-timing` creates a new run through
`OpenROAD.STAPrePNR` using the production PDK, source list, clocks and
configured corners, without placement or final-view publication. Inspect its
STA reports and electrical metrics; reaching that stage is not a timing pass.
This is a pre-layout diagnostic, not routed closure, and does not replace the
nested MCU's separately pinned block-timing regression.
For pre-publication integration checks, the RTL Cocotb runner accepts
`IBEX_GENERATED_DIR` pointing to an isolated emitter output containing
`filelist.f`, and `SIM_BUILD` for its simulator output directory. Both default
to the existing canonical paths; these overrides do not regenerate or copy
RTL and do not apply to gate-level source selection.
They also do not override LibreLane's explicit `VERILOG_FILES`: a candidate
timing run needs its own reviewed source binding, not just these variables.
The [retimed Chisel candidate](../hw/ip/deadhorse_mcu/docs/plan/tasks/CPU01-asic-retiming.md)
remains separate from canonical MCU generation until its functional and
production-PDK timing gates pass. USB source lists select the
[maintained control endpoint](../hw/ip/USB_FS_CDC/src/usb_fs_cdc_ctrl_endp.v),
not the unchanged vendor original; never compile both definitions.
Its [timing-remediation record](../hw/ip/USB_FS_CDC/docs/timing_remediation_2026-11-18.md)
separates endpoint restructuring from the still-open reset-recovery problem.
The isolated retimed and unchanged faithful CPU views both compile and pass
the reset/pad case, but currently fail the flash/SRAM boot case at its
unchanged 20-ms bound (QSPI receive data pending without a pop). This blocks
integration acceptance; it is not evidence that the extra CPU cycles caused
the failure. Inspect the complete Cocotb XML: this environment's runner can
exit zero even when a testcase fails. Production-PDK timing and all-corner
reset recovery/removal remain unqualified; do not promote the candidate or
describe these functional checks as 10/48-MHz closure.
Fresh Make targets print a `RUN_yyyy-mm-dd_HH-mm-ss` tag (or use `RUN_TAG`
provided in the environment or on the Make command line). Reuse that exact
tag for every compatible retry and continuation with
`make librelane-resume RUN_TAG=<run> FROM=<step> [TO=<step>] [INITIAL_STATE=<state.json>]`.
Do not create `_CONT_*` tags for steps of the same run.
Use the [flow runbook](../docs/waferspace_librelane_flow_runbook.md)
for design-independent flow orchestration and stage recovery.

The current selection is FD `gf180mcu_fd_sc_mcu7t5v0` with explicit 3.3-V
`CELL_LIBS`, FD pads and OCD SRAMs. Keep matching TT/FF/SS 3.3-V corners;
`DEFAULT_CORNER` alone did not override the PDK's 5-V Liberty defaults.
Installed dev3 ignores `VDD_PIN_VOLTAGE`; the Liberty views determine voltage.
The physical `chip_top.sv` stays unchanged. Existing Ibex SV is used directly
from `hw/ip/deadhorse_mcu/build/asic/asic`, without copied snapshots.

The November 17 historical ASIC targets were 10 MHz for the MCU/system
(100 ns) and 48 MHz for USB (20.833333 ns). The current intended main clock
is 8 MHz; saved parent D uses a diagnostic 500-ns main constraint.
Run `RUN_2026-11-17_18-55-02` generated its GDS using
temporary 500-ns constraints for both clocks and passed LibreLane Antenna, DRC
and LVS.
That GDS does not establish 10/48-MHz timing closure, electrical qualification,
or tape-in sign-off. After cancelling a flow, inspect
`docker top deadhorse_mcu -eo pid,ppid,etime,args`: ending a host exec client
can leave EDA children alive. Restarting this container closes its interactive
terminals; reopen the profile afterward. Do not restart unrelated containers.

## Direct terminal execution (no VS Code tasks)

**Use direct command execution; don't create VS Code tasks.** Prefer an
already-open terminal, but a named/existing terminal session is not required.
This applies to physical flows, diagnostics and tests. The flow already has
Makefile/CLI entrypoints; task launchers are not an ASIC tool requirement.

When using the Linux Nix shell inside `/workspace`, run Linux commands directly;
do not run `docker.exe`, `pwsh.exe`, or `wafer_shell.ps1` inside it. If the
available shell is host PowerShell, use `wafer_shell.ps1 -Performance -Run`
for the selected Make target or enter its Nix shell interactively. This is
direct execution, not a VS Code task. Do not change approval/security settings;
only an actual tool-level denial or missing execution capability is a blocker.

Before any synthesis/PnR launch or resume, check the current container for
active EDA processes. This function uses `/proc` without requiring `ps` or
Docker inside the container; an active job makes it return failure:

```sh
eda_idle() {
    active=0
    for p in /proc/[0-9]*; do
        test -r "$p/comm" || continue
        IFS= read -r name < "$p/comm" || continue
        case "$name" in
            *openroad*|*yosys*|*abc*|sta|klayout*|magic*|netgen*) ;;
            python*|*librelane*)
                cmd=$(tr '\000' ' ' < "$p/cmdline") || return 1
                case "$cmd" in *librelane*) ;; *) continue ;; esac ;;
            *) continue ;;
        esac
        printf 'ACTIVE %s: ' "${p##*/}"
        tr '\000' ' ' < "$p/cmdline"
        printf '\n'
        active=1
    done
    test "$active" -eq 0
}
# Launch only when preflight succeeds AND a new synthesis run is intended.
eda_idle && make -C /workspace/asic librelane-synth
```

If active, inspect that exact run's logs/checkpoints instead; do not launch a
second flow or interrupt/restart the current one. Recheck immediately before
an intentional resume and use the explicit compatible run tag, not a guessed
`--last-run`. A Windows host can inspect `docker top deadhorse_mcu`, but host
PIDs and container `/proc` PIDs are different namespaces.

At the 2026-11-17 check, `deadhorse_mcu` **did** contain LibreLane/OpenROAD
performing detailed routing of `RUN_2026-11-17_18-55-02`; no duplicate was
started. This is a timestamped observation, not a promise of current idleness.

Executable lookup found no `Dokdaxi`/`Dokdaxi.exe` on the checked Windows or
container PATHs, and no matching file in either checked project's ASIC tree;
that literal command cannot be invoked by name there. If `docker.exe` was
intended, it exists on Windows at
`C:\Program Files\Docker\Docker\resources\bin\docker.exe`, but neither `docker`
nor `docker.exe` is on the checked container shell's PATH. These are different
findings, not evidence that Docker is missing from the host.

## Resource tuning and Linux-native storage

The inspected i9-14900K host has 32 logical processors and about 95.7 GiB RAM.
WSL already exposes 30 processors and `memory=72GB` (`swap=8GB`); Docker sees
about 70.7 GiB. Keep that headroom rather than assigning all host memory.
Other containers share this VM; these are ceilings, not reserved capacity.

LibreLane dev3's `-j` controls its executor, **not** OpenROAD threads or
parallel STA corners. The Makefile now exposes separate positive-integer
controls:

| Make variable | Default | Scope |
| --- | --- | --- |
| `JOBS` | `4` | LibreLane executor |
| `OPENROAD_THREADS` | `$(JOBS)` | Threads per OpenROAD process |
| `STA_THREADS` | `1` | Concurrent STA corners/extraction jobs |
| `DRC_THREADS` | `1` | GF180 DRC/density/antenna threads per worker |
| `DRC_WORKERS` | `1` | GF180 DRC/density/antenna deck workers |

Previously OpenROAD could use all visible CPUs despite `JOBS=4`. Its
default is now explicitly bounded. The YAML's conservative checker default
is overridden by the selected Make arguments; all deck selections and
verification stages are preserved. GF180 deck definitions explicitly receive
`threads` as well as `workers`: antenna does not consume
`KLAYOUT_DRC_THREADS`, and the installed density wrapper passes `thr` while
the selected deck reads `threads`. Avoid multiplying concurrent corners,
workers and per-process threads beyond the available budget. Neither
`make -j` nor a larger RAM limit makes serial Yosys/ABC or routing repair
parallel.

From the existing Docker/Nix shell, an **unbenchmarked candidate**, not a
proven optimum, is:

```sh
make -C /workspace/asic librelane-synth JOBS=4 OPENROAD_THREADS=16 STA_THREADS=2 DRC_THREADS=4 DRC_WORKERS=2
```

For physical runs use the same arguments with `librelane-condensed`, only
after synthesis/netlist checks pass. No checks are disabled. Revert to the
conservative configuration by omitting the resource arguments.

### Optional performance container

From workspace-root PowerShell:

```powershell
# Once, if needed: copy the pinned PDK into its Linux-native volume.
.\tools\dev\wafer_shell.ps1 -Performance -InitializePdk
# Open the pinned Nix environment; existing native run volumes are retained.
.\tools\dev\wafer_shell.ps1 -Performance
# Or run a command without opening an interactive terminal.
.\tools\dev\wafer_shell.ps1 -Performance -Run 'make -C asic librelane-synth JOBS=4 OPENROAD_THREADS=16 STA_THREADS=2'
# Print a grouped export command after the last requested step.
# Add KEEP_RUN=1 while more stages/retries are planned.
# The 2026-11-23 catalog and ledger remain in the original sibling checkout.
.\tools\dev\wafer_shell.ps1 -Performance -Run 'make -C asic librelane-export-command RUN_TAG=RUN_TAG STAGE_CATALOG=../../deadhorse_asic/asic/docs/native_closure_logical_stages_20261123.csv ATTEMPT_LEDGER=../../deadhorse_asic/asic/docs/native_closure_stage_audit_20261123.csv'
```

The performance lane keeps its 24-CPU limit and disables container swap.
On creation, or when refreshed from host PowerShell while idle, its RAM cap is
the smaller of available Windows RAM and Docker Linux VM RAM, minus a 10 GiB
reserve. This is a point-in-time budget, not a reservation. The refresh
updates the existing container in place; it does not change Windows/WSL VM
settings or mounts. Ordinary launches keep the last applied cap.

```powershell
.\tools\dev\wafer_shell.ps1 -Performance -RefreshMemoryLimit
# Use a smaller reserve only when explicitly approved:
.\tools\dev\wafer_shell.ps1 -Performance -RefreshMemoryLimit -MemoryReserveGiB 3
```

The launcher checks the checkout mount, PDK volume, run mount, and resource
limits before use. Exclude first-launch Nix cache population from benchmarks.

Source is on the checkout bind mount. Depending on the existing container,
runs use either `asic/librelane/runs` on the checkout or the native
`deadhorse_mcu_perf_runs` volume. Full-flow and resume targets export final
views to `asic/final`. The named volume `deadhorse_mcu_perf_pdk` holds the
PDK at `/workspace/asic/gf180mcu`. A read-only `/eda/host-pdk` mount is used
only to seed the empty PDK volume; initialization refuses to overwrite
existing contents. If initialization is interrupted, inspect the partial
volume rather than rerunning a destructive cleanup. Keep the PDK revision
and selected 3.3-V views pinned. Docker volume persistence is not a backup.

`librelane/run-control` is separate from the run archive: it holds input
manifests, ledgers and diagnostic records. In particular, `usb-parent-resume`
requires the selected run's `usb_parent_inputs.sha256`; do not remove it for
a run that may be resumed. The 2026-11-29 cleanup retained the E14 and parent D
checkout runs, their final views and their run-control records, and removed
older checkout snapshots and generated test outputs. Historical reports may
therefore reference removed local evidence.

The host-side exporter publishes a grouped, read-only archive with one folder
per exact configured stage instance and retry folders named
`<logical-stage-directory>__tryNN`. Original raw names stay in the mapping.
It records the attempt-to-stage mapping,
status and hashes in `archive-index.json`, `logical-stages.csv`,
`attempts.csv`, and each stage's `stage-status.json`. Skipped or unrun stages
remain visible as status metadata; no output directory is fabricated. A
grouped archive is evidence, not a native resume directory. `librelane-resume`
rejects it; resume only from the actual native run path.

At the requested endpoint, print and execute the grouped export command from
host PowerShell. The default omits `-KeepRun`, so the exporter removes only a
verified native-volume source when no saved checkpoint depends on it. Use
`KEEP_RUN=1` if more stages/retries are planned, and use
`EXPORT_DIRECTORY=<path>` for a separate interim snapshot:

```sh
make -C asic librelane-export-command RUN_TAG=<RUN_TAG> \
  STAGE_CATALOG=<configured-stage-catalog.csv> \
  ATTEMPT_LEDGER=<attempt-audit.csv> [KEEP_RUN=1] [EXPORT_DIRECTORY=<path>]
```

For the 2026-11-23 closure archive, the supplied run-specific catalog and
audit remain in the original sibling checkout at
`../../deadhorse_asic/asic/docs/native_closure_logical_stages_20261123.csv`
and `../../deadhorse_asic/asic/docs/native_closure_stage_audit_20261123.csv`
(relative to `asic/`). They describe this flow only; the sibling checkout
must be accessible to the execution environment. Create the catalog from the
actual instantiated installed flow for any different configuration/version,
preserving exact suffixed IDs such as
`OpenROAD.STAMidPNR-1`. Do not infer stage identity from an audit's collapsed
base `Step` field when the raw attempt directory identifies a configured
suffix. An existing raw Windows archive may be grouped in place only after
its readers release those paths; `-GroupExistingArchive` verifies the copy
before moving raw attempt folders. It does not rewrite native checkpoints.
Never group a live checkout bind-mounted run in place; export it to a separate
directory.

After each finished retry, publish that exact raw attempt before starting its
successor. Wait for the process to exit and use the exact configured stage ID,
observed status, runtime and raw numbered directory:

```sh
make -C asic librelane-export-attempt-command RUN_TAG=<RUN_TAG> \
  STAGE_CATALOG=<configured-stage-catalog.csv> \
  ATTEMPT_LEDGER=<attempt-audit.csv> STEP_ID=<exact-stage-id> \
  ATTEMPT_DIR=<raw-numbered-attempt-directory> \
  ATTEMPT_STATUS=<observed-status> ATTEMPT_RUNTIME=<observed-runtime>
```

The helper verifies byte hashes, rejects unknown IDs, mismatched inventories,
conflicts and interrupted-operation markers, and makes same-attempt re-export
idempotent. New retries append as `__tryNN`; they never overwrite prior bytes.
Do not group or publish while a flow process is writing. Bind-mounted runs
remain native and are not deleted; a checkpoint referenced by another native
state is retained.

Historically, the grouped `RUN_2026-11-19_20-40-02` archive had 81 numbered outputs, with an
`archive-index.json` mapping to the original attempts and the terminal GDS in
`final/`. The count includes reruns and excludes gated-off EQY; it does not
imply timing sign-off. A grouped archive is not resumable.

Disk cleanup on 2026-11-22 retained only `RUN_2026-11-17_18-55-02` and
`RUN_2026-11-19_20-40-02` in the checkout runs directory and emptied the
project's native Docker run volume, including obsolete diagnostic checkpoints.
Byte-identical files in retained archives, stage snapshots and performance
exports share NTFS hard links to reduce storage without losing evidence paths.
Treat those generated archives as immutable: do not edit their files in place.
New flow runs must use a new tag, not overwrite archived evidence.
Deleting Docker files frees space inside its virtual disk; it does not
necessarily shrink the host VHDX. Do not stop shared WSL/Docker services or
compact their live virtual disk as an automatic cleanup step.

Check actual Windows backing-disk free space before large copies: the
Docker filesystem's virtual free space can exceed available host storage.
Do not prune volumes or restart Docker/WSL while other workloads use them.
Return to the original lane by omitting `-Performance`; no data migration or
container replacement is needed.

### Benchmark status and method

Current-input synthesis/netlist checks passed on Linux-native storage
(`RUN_2026-11-17_18-51-55`) and subsequently on Windows storage
(`RUN_2026-11-17_18-55-02`), with zero unmapped cells/check errors and 138
lint warnings. Yosys stage times were 64.6 and 67.7 seconds respectively;
these observations are not a repeated, controlled storage-speedup result.
An initial run (`RUN_2026-11-17_18-42-46`) failed one unmapped-instance
check; its cause is not established, and the check was not bypassed.
Tool/module hashes and 39 selected source/config/PDK input hashes matched
between lanes.

The bounded current-source `PERF_RESOURCE_4` run reached global placement.
Six standalone replays used the exact same saved placement input:

| OpenROAD threads | Placement elapsed seconds |
| --- | --- |
| 4 | 23.3, 21.2, 22.6 |
| 8 | 23.8 |
| 16 | 24.4 |
| 24 | 27.5 |

More threads did not improve this sampled stage; retain the four-thread
default rather than promote a high-resource profile. These are shared-host
observations: a separately launched 30-thread physical flow was active in
the original development container. It was left untouched. A controlled
full-flow comparison and DRC-worker benchmarks remain blocked by concurrent
workload interference; no end-to-end speedup or sign-off is claimed.
The bounded run also retains lint, macro-antenna, PDN and high-fanout warnings.
Saved placement-state timing metrics are not a final timing-closure result.

The performance volume retains `PERF_RESOURCE_4`,
`PERF_PLACEMENT_REPLAYS/summary.json`, and each replay's inputs, commands,
outputs and process statistics. Export these run directories with
`-ExportRun` if needed. The successful synthesis run was exported to
`asic/perf-exports/RUN_2026-11-17_18-51-55`.

For future comparisons, freeze input/configuration/tool/PDK identities and
compare explicit OpenROAD thread budgets 4/8/16/24, keeping other settings
constant. Test storage separately, repeat baseline/best candidate, and use
only compatible current-input checkpoints. Record each step's `runtime.txt`
and `*.process_stats.json`, host-available RAM and swap activity, plus timing,
area, congestion, antenna and DRC/LVS outcomes. Pause if host-available RAM
falls below a conservative 16 GiB guardrail, sustained paging begins, or
Windows/another workload becomes unresponsive. Stop only the specific run's
process tree and inspect descendants. A failed or lower-quality run is not
a speedup; no resource profile is promoted to the default without evidence.

## Dependencies

Too manage all dependencies, the project template includes a Nix shell with all the required tools.
Install Nix and LibreLane by following the Nix-based installation instructions: https://librelane.readthedocs.io/en/latest/installation/nix_installation/index.html
To activate the shell, simply run `nix-shell` in the root directory of this repository. The subsequent steps assume that you are in the Nix shell of the project template.

## Prerequisites

The project template uses the open-pdks gf180mcuD variant of the PDK.
The project-selected [open-pdks revision](https://github.com/fossi-foundation/open-pdks/commit/792ef67037d74c8c51811eab3ce23cf793491296)
is `792ef67037d74c8c51811eab3ce23cf793491296` (open-pdks 1.0.616).
It is already pinned by `PDK_COMMIT` in the Makefile. Install its prebuilt
`gf180mcuD` assets using [Ciel](https://github.com/fossi-foundation/ciel)
in the WSL/Docker Nix environment:

```sh
cd /workspace/asic
nix-shell --option warn-dirty false
make clone-pdk
```

By default, the PDK root is `/workspace/asic/gf180mcu`, with the pinned
version under `ciel/gf180mcu/versions/<PDK_COMMIT>/gf180mcuD`. Verify that
For this checkout, reuse the existing **Docker GF180 (deadhorse_mcu)**
terminal provided by `tools/dev/wafer_shell.ps1`; do not launch another
container. Verify its read-write `/workspace` mount before installing or
running the flow. PDK data lives on the workspace mount, so installation on a
Windows-mounted filesystem can take substantial time.

An alternative `PDK_ROOT` must contain and enable this exact revision; do not
override `PDK_COMMIT` for project implementation. Verify the installed
`.config/nodeinfo.json`, selected library views, and active `gf180mcuD` link
before installation-dependent implementation or simulation. If the versioned
directory exists but the active link points elsewhere, `make clone-pdk` may
skip Ciel; run `ciel enable 792ef67037d74c8c51811eab3ce23cf793491296 --pdk-root "$PDK_ROOT" --pdk gf180mcuD --include-libraries all`
with `PDK_ROOT` set to the intended root, then verify the link and metadata.

The PDK revision includes both 3.3 V and 5 V library options. The unchanged
template Makefile defaults to `gf180mcu_fd_sc_mcu7t5v0`, `gf180mcu_fd_io`,
and `gf180mcu_fd_ip_sram`; the revision alone does not select 3.3 V libraries.
For a candidate 3.3 V library combination see
[Selecting Different IP Libraries](#selecting-different-ip-libraries).
Review the RTL, pad supplies, SRAM views, timing corners and physical
configuration for compatibility before use. An Ibex SoC integration is
present in `chip_core.sv`; its native simulation, synthesis, timing, and
electrical sign-off status is tracked separately below and in the test report.

The authoritative existing ASIC Ibex output is
[`../hw/ip/deadhorse_mcu/build/asic/asic`](../hw/ip/deadhorse_mcu/build/asic/asic);
it is consumed directly and is not copied under `asic/src` or another RTL
directory. Its 17 `.sv` files form one Ibex module hierarchy plus the ASIC
clock-gate wrapper, not 17 separate cores. `EmitTop` writes ASIC/model outputs
under `build/<output>/asic`; the LibreLane manifest and RTL Cocotb runner use
the existing `build/asic/asic` files and `filelist.f`. This integration does
not regenerate or overwrite those existing outputs.

## Ibex SoC integration

The ASIC wrapper directly instantiates the generated `ibex_top` hierarchy; it
does not reuse the Riscay-oriented `hw/soc/src/soc_top.sv`. The fixed pad
count and physical edge assignment remain 12 input, 40 bidirectional, and 2
analog pads. The active assignments and GF180 `OE`/`IE` polarity are detailed
in the [pad map](docs/pad_map.md).

### Boot and memory

Ibex resets at address `0x00000080`, where the executable ROM configures the
SPI-NOR master, reads exactly 1024 raw bytes from flash offset zero, copies
them into the executable SRAM, executes `FENCE.I`, and jumps to `0x00010000`.
The image has no header, length field, or CRC. A shorter program must be
padded to 1024 bytes; its entry instructions must be valid RV32IMC code.
Instruction/data fetches share the executable 1-KiB macro through a
round-robin single-port arbiter. The separate 1-KiB data SRAM is at
`0x00020000`. These are the only two mapped SRAM macros; the boot ROM is RTL,
not another SRAM macro.

External flash uses only standard SPI-NOR command `0x03`, mode 0, on IO0/MOSI
and IO1/MISO, with 24-bit address/length and a default 5-MHz SCLK from the
10-MHz system clock. IO2/WP# and IO3/HOLD# are held high. Quad data transfers,
flash program/erase, image authentication, CRC, and recovery/update protocol
are not implemented. The controller starts with CS# high and SCLK low.

### MMIO

All MMIO is in the `0x40000000` 16-KiB decoded window. Misaligned,
unimplemented, invalid-strobe, and out-of-window accesses are acknowledged
with an Ibex bus error; the sticky core-fault bit is readable at GPIO status.

| Base / offset | Register contract |
| --- | --- |
| `0x40000000 + 0x00` | GPIO output bits `[29:0]`, read/write. |
| `0x40000000 + 0x04` | GPIO output-enable bits `[29:0]`, read/write; reset is all input. |
| `0x40000000 + 0x08` | Synchronized input samples from `bidir_PAD[39:10]`, read-only; bit 0 is pad 10. |
| `0x40000000 + 0x0c` | Synchronized input samples from `input_PAD[11:3]`, read-only; bit 0 is pad 3. |
| `0x40000000 + 0x10` | Status bits 4:0 = core bus/alert fault, VBUS, USB configured, QSPI error, QSPI done. |
| `0x40001000 + 0x00/04/08/0c` | UART status, RX data, TX word, RX-overflow status/clear. TX words are sent MSB-first as four 8N1 bytes. |
| `0x40002000 + 0x00/04/08/0c/10` | SPI status, 24-bit address, 24-bit length, RX byte, and start command (`1`). |
| `0x40003000 + 0x00/04/08` | USB status, RX byte, TX byte. One selected byte lane per TX store. |

UART runs at 2 Mbaud, 8N1. USB uses the external 48-MHz clock on
`input_PAD[0]`; byte streams cross through the USB IP's asynchronous
application-clock FIFOs, while status indications use two-flop
synchronizers. VBUS is `input_PAD[2]`. `bidir_PAD[9]` is a pull-up switch
control, not a direct USB resistor; a suitable external circuit is required.
USB D+/D- electrical behavior, board-level signal integrity, host
enumeration, and USB compliance remain open qualification items. Timer and
interrupt-driven operation are not implemented; these peripherals are
polled. The current USB instance uses provisional VID/PID constants
`0xffff:0x0001`; product identifiers must be assigned before host-facing use.

### Validation status

The raw-flash and USB CDC Cocotb tests were not run in the GDS session.
Current-source LibreLane run `RUN_2026-11-17_18-55-02` generated the primary
GDS at `final/gds/chip_top.gds`. Routing DRC, Magic/KLayout DRC, antenna,
density, XOR, setup and hold checks reported zero violations at the run's
500-ns clock periods. Netgen LVS uniquely matched the top-level circuits, but
macro-internal LVS was excluded. Slew, capacitance and fanout violations remain
open; those checks were non-gating in this run. Under the strict flow-agent
policy this is `GDS_GENERATED / ELECTRICAL_CLOSURE_OPEN`, not a physical
`PASS`. Source constraints are restored to 25-ns system and 20.833333-ns USB periods, so the GDS does not establish
functional-frequency timing closure, RTL behavior, electrical/CDC
qualification, or tape-in sign-off. See the [run report](docs/soc_synth_report_RUN_2026-11-17_18-55-02.md)
and the [generic flow runbook](../docs/waferspace_librelane_flow_runbook.md).

## Implement the Design

With the Nix shell enabled, run the implementation:

```
make librelane
```

You can find all output artifacts in the `librelane/runs/<timestamp>/` directory.

## View the Design

After completion, you can view the design using the OpenROAD GUI:

```
make librelane-openroad
```

Or using KLayout:

```
make librelane-klayout
```

## Verification and Simulation

For the verification of the chip we use [cocotb](https://www.cocotb.org/). Cocotb is a Python-based testbench environment. The simulator that is used by the project template is [Icarus Verilog](https://github.com/steveicarus/iverilog).

The testbench is located in `cocotb/chip_top_tb.py`. To run the RTL simulation, run the following command:

```
make sim
```

To run the GL (gate-level) simulation, run the following command:

```
make sim-gl
```

> [!NOTE]
> You need to have the latest implementation of your design in the `final/` folder. After a run has completed without errors, the final views will be copied to `final/`.

In both cases, a waveform file will be generated under `cocotb/sim_build/chip_top.fst`.
You can view it using a waveform viewer, for example, [GTKWave](https://gtkwave.github.io/gtkwave/).

```
make sim-view
```

You can now update the testbench according to your design.

## Implementing Your Own Design

The source files for this template can be found in the `src/` directory. `chip_top.sv` defines the top-level ports and instantiates `chip_core`, the chip ID (QR code), the marker, and the wafer.space logo. To comply with the default bonding setup, do not change the number of pads in order to keep the original bondpad positions. To ensure compatibility with the default breakout PCB, do not change any of the power or ground pads. However, you can change the type of the signal pads, e.g. to bidirectional, input-only, or analog pads. The template provides the `NUM_INPUT_PADS`, `NUM_BIDIR_PADS`, and `NUM_ANALOG_PADS` parameters for this purpose.

The actual pad positions are defined in the LibreLane configuration file under `librelane/slots/<slot>.yaml`. The variables `PAD_SOUTH`/`PAD_EAST`/`PAD_NORTH`/`PAD_WEST` determine the respective pad placement. The LibreLane configuration also allows you to customize the flow (enable or disable steps), specify the source files, set various variables for the steps, and instantiate macros. For more information about the configuration, please refer to the LibreLane documentation: https://librelane.readthedocs.io/en/latest/

To implement your own design, simply edit `chip_core.sv`. The `chip_core` module receives the clock and reset, as well as the signals from the pads defined in `chip_top`. As an example, a 42-bit wide counter is implemented.

> [!NOTE]
> For more comprehensive SystemVerilog support, enable the `USE_SLANG` variable in the LibreLane configuration.

## Choosing a Different Slot Size

The template supports the following slot sizes: `1x1`, `0p5x1`, `1x0p5`, `0p5x0p5`.
By default, the design is implemented using the `1x1` slot definition.

To select a different slot size, simply set the `SLOT` environment variable.
This can be done when invoking a make target:

```
SLOT=0p5x0p5 make librelane
```

Alternatively, you can export the slot size:

```
export SLOT=0p5x0p5
```

You can change the slot that is selected by default in the Makefile by editing the value of `DEFAULT_SLOT`.

## Selecting Different IP Libraries

The project template has support for selecting libraries with the `SCL`, `PAD`, and `SRAM` environment variables. For possible values, see the sections below.

For example, to build the 0p5x0p5 chip with 3v3 libraries:

```
SLOT=0p5x0p5 SCL=gf180mcu_as_sc_mcu7t3v3 PAD=gf180mcu_ocd_io SRAM=gf180mcu_ocd_ip_sram make librelane
```

This is an upstream template example, not the approved project pad selection.
The project USB/Ethernet specification requires `gf180mcu_fd_io`; do not use
`gf180mcu_ocd_io` for that design without user approval. Select compatible
3.3 V core, pad, SRAM and timing views only after reviewing their integration.

The default values can be changed in the Makefile.

> [!NOTE]
> Not all of the community-created IPs have been tested yet, so support for them is experimental!
> wafer.space is not responsible for any IP that you use on your chip.

### SCL - Standard Cell Libraries

| IP                       | Provider  | Voltage    | Status           | Notes                    |
|--------------------------|-----------|------------|------------------|--------------------------|
| gf180mcu_fd_sc_mcu7t5v0  | foundry   | 5V or 3.3V | silicon-verified | slow option, dense layout |
| gf180mcu_fd_sc_mcu9t5v0  | foundry   | 5V or 3.3V | silicon-verified | faster than 7t variant, uses more area |
| gf180mcu_as_sc_mcu7t3v3  | community | 3.3V       | simulation-only  | fastest available option |
| gf180mcu_ocd_sc_rt12t3v3 | community | 3.3V       | simulation-only  | radiation-tolerant       |

### PAD - I/O Pad Libraries

| IP                       | Provider  | Voltage    | Status           | Notes                    |
|--------------------------|-----------|------------|------------------|--------------------------|
| gf180mcu_fd_io           | foundry   | 5V or 3.3V | silicon-verified | connects IO and core power domains together |
| gf180mcu_ocd_io          | community | 5V or 3.3V | silicon-verified | keeps IO and core power domains separate, e.g. IO at 5V and core at 3.3V (DVDD >= VDD) |

### SRAM - SRAM Libraries

| IP                       | Provider  | Voltage    | Status           | Notes                    |
|--------------------------|-----------|------------|------------------|--------------------------|
| gf180mcu_fd_ip_sram      | foundry   | 5V or 3.3V | silicon-verified | 128, 256 and 512 bytes   |
| gf180mcu_ocd_ip_sram     | community | 3.3V       | partially silicon-verified | smaller area, 64, 128, 256, 512 and 1024 bytes |

## Building a Standalone Padring for Analog Design

To build just the padring without any standard cell rows, digital routing or filler cells, run the following command:

```
make librelane-padring
```

It is also possible to build the padring for other slot sizes:

```
SLOT=0p5x0p5 make librelane-padring
```

## Precheck

To check whether your design is suitable for manufacturing, run the [gf180mcu-precheck](https://github.com/wafer-space/gf180mcu-precheck) with your layout.

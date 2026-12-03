# Native Deadhorse MCU: physical-closure plan

Date: 2026-11-23. Scope: the current integer Ibex plus native lower/peripheral/lite subsystem, wafer.space 1x1, GF180MCU D at nominal 3.3 V.

## 1. Verified baseline and immediate decisions

The stopped run is [RUN_2026-11-23_10-23-40_NATIVE](../librelane/runs/RUN_2026-11-23_10-23-40_NATIVE/). All 161 numbered attempt directories are grouped under this original tag; their numbers include repeated stages, not 161 different logical steps. The installed LibreLane 3.1.0.dev3 Chip registry currently lists **83** steps, not the historical 81. Optional/skipped and unfinished steps must remain visible.

The flow owner exported the complete native run using:

```powershell
.\tools\dev\wafer_shell.ps1 -Performance -ExportRun RUN_2026-11-23_10-23-40_NATIVE -KeepRun
```

The owner compared 2,559 files / 42,192,818,710 bytes: no missing/extra paths, size differences or SHA-256 differences. The native checkpoint is retained. The coordinator independently verified the two Windows GDS hashes and that both project containers had no active flow/EDA descendants. No run was restarted after cancellation.

| Artifact | Bytes | SHA-256 |
|---|---:|---|
| [Primary KLayout GDS](../librelane/runs/RUN_2026-11-23_10-23-40_NATIVE/60-klayout-streamout/60-klayout-streamout__try04/chip_top.klayout.gds) | 147,604,828 | `abebd771ebf91e7f62b10354ae9075f9b1f0309fc37a1e7ecceb02d17990293a` |
| [Alternate Magic GDS](../librelane/runs/RUN_2026-11-23_10-23-40_NATIVE/59-magic-streamout/59-magic-streamout__try04/chip_top.magic.gds) | 303,109,076 | `d0e0f10e3131c9f1e196815cc4a1a46ea786beff86564011ca7d328f4620e1fa` |

**GDS_GENERATED, not FLOW_COMPLETE or physical PASS.** These streams precede the final seal-ring/filler/check sequence. Canonical final-view equality was not established by the export handoff; do not describe either stream as a qualified submission GDS.

Preserve the reverted antenna settings. Do not solve a violation by changing rule limits, excluding offending geometry/nets, disabling checks, inventing false paths, shrinking features/memory, or replacing the selected CPU. Retain the fixed physical top/pad/slot contract.

## 2. What actually consumed the time

The [attempt audit CSV](../../../deadhorse_asic/asic/docs/native_closure_stage_audit_20261123.csv) records every numbered directory, saved step ID, runtime, output-state existence and error-file contents. The [logical-stage ledger](../../../deadhorse_asic/asic/docs/native_closure_logical_stages_20261123.csv) lists all 83 installed stages, with render reordered after seal insertion to match the current configuration. Both files remain in the original sibling checkout and are not copied into this repository. `COMPLETED_STATE_CHECK_METRICS` means only that an output state exists, not that timing or a checker passed. Incomplete attempts and cumulative root errors require the linked reports/logs.

| Attempt | Stage | Observed runtime/result |
|---:|---|---|
| 05, 10, 15, 20, 25, 30 | Yosys.JsonHeader | Failed frontend/reset compatibility attempts; preserved in [root error log](../librelane/runs/RUN_2026-11-23_10-23-40_NATIVE/error.log) |
| 35-39 | JSON header, synthesis, netlist checkers | Successful synthesis chain; stage 36 **2:17.616**, 96,027 mapped instances, 4,585,869.8368 square micrometres reported area |
| 61 | OpenROAD.RepairDesignPostGPL | **1:32:15.659**; 21,639 inserted buffers on 13,278 nets, 21,283 resized instances |
| 73, 93, 102, 120, 138 | OpenROAD.DetailedRouting | Repeated routes: **38:49, 38:33, 31:14, 22:34, 32:21**, approximately 163.5 minutes combined |
| 138-143 | Latest route and connectivity checks | Route DRC 0, OpenROAD antenna 0, disconnected pins 0; 259 antenna diodes reported |
| 148 | Routed STA | **10:08.496**; setup, hold, slew, capacitance and fanout remain open |
| 149 | IR-drop | Approximately 5:13; modeled drop 0.000151 V, provisional because source locations are absent |
| 150-153 | Stream-out and XOR | GDS streams exist, XOR differences 0 |
| 154-155 | KLayout antenna and checker | **9 failing markers**, Metal3 thin-gate perimeter rule |
| 156-160 | Seal ring, render, filler, density/checker | Outputs exist; density errors 0 |
| 161 | KLayout DRC | Cancelled; no output state/runtime/complete result. Partial log reached `CO.6_metal1_overlap` |
| Later required steps | Magic DRC, extraction, LVS and final checkers/report | Not completed; no passing conclusion |

Saved runtime files sum to approximately **423.6 minutes across all completed attempts**. This excludes cancelled/incomplete work, process startup and other wall-clock overhead. It is not a single-stage runtime or a complete account of the reported 544-minute elapsed duration. Synthesis itself did not run for nine hours.

Mapped area is not total occupied layout area. The 194,473-instance post-repair and 508,996-instance post-fill metrics include taps, endcaps, pads/spacers, fillers and decaps. For example, the final cell-function table contains 123,749 fill and 187,118 fillcap cells. Do not use those totals to conclude the MCU RTL doubled in size or no longer fits.

## 3. Demonstrated failures, not speculation

### A. KLayout antenna differs from OpenROAD's antenna result

[The KLayout marker report](../librelane/runs/RUN_2026-11-23_10-23-40_NATIVE/63-klayout-antenna/63-klayout-antenna__try04/reports/antenna.klayout.lyrdb) contains nine `ANT.16_i_ANT.4` markers: Metal3 perimeter area / thin-gate oxide area, limit **400**. They share two numerical groups:

| Group | Ratio | Gate area | Diode area |
|---|---:|---:|---:|
| A | 458.558672847 | 0.2492 | 0.49025 |
| B | 408.796291778 | 0.2492 | 0.49025 |

OpenDB/DEF tracing now establishes that the nine polygons are **two nets**, not nine independent defects:

| Group | Markers | Net and routed terminals | KLayout M3 perimeter area |
|---|---:|---|---:|
| A | 5 | `net15154`: driver `wire15154/Z` (`buf_8`, 1183.28/1226.96 µm); sinks DMEM lane0 `D[0]` (macro origin 600/1250 µm) and `load_slew15153/I` (605.92/1234.8 µm). `load_slew15153/Z` separately drives IMEM lane0 `D[0]`. | 563.8896 |
| B | 4 | `net15138`: driver `wire15138/Z` (`buf_4`, 1458.24/1234.8 µm); sinks DMEM lane1 `D[0]` (macro origin 950/1250 µm) and `load_slew15137/I` (957.6/1234.8 µm). `load_slew15137/Z` separately drives IMEM lane1 `D[0]`. | 502.6968 |

The five Group-A polygons and four Group-B polygons include long routed M3 shapes plus small shapes at the corresponding SRAM D[0] pin/via stack. OpenDB and DEF connectivity agree; neither failing net has an antenna-diode instance terminal, although the route checkpoint contains 289 antenna cells on other nets.

The pinned SRAM LEF is 301.300 × 515.810 µm. D[0] is a Metal2 pin at local rectangle 6.520–7.305 × 0–3.000 µm, with `ANTENNAGATEAREA=0.249200` and `ANTENNADIFFAREA=0.490250`. The marker report carries exactly those gate/diffusion-area values. GF180's KLayout rule computes diode area from connected GDS `n_diode`, `p_diode`, and `nwell` geometry and uses the Metal3 perimeter multiplier 2; the selected macro GDS contains the corresponding D[0] Metal2/Metal3 pin-stack shapes. The available evidence supports a real low-area SRAM input on two long top-level M3 routes, not a demonstrated LEF/GDS model mismatch.

**Implemented physical candidate:** `macros_3v3.yaml` translates all twelve SRAM lanes +100 µm in X, preserving lane pitch (350 µm), orientation, bank alignment, die/core, capacity and instance/PDN names. The move keeps the IMEM/DMEM/retained rows aligned so the DMEM-side local buffers need not become horizontally displaced from their corresponding IMEM sinks. Under the idealized case that the mapped long M3 route shortens by exactly 100 µm, the M3 perimeter-area estimate falls by about 108 µm²: ratios would be approximately 370.7 (A) and 321.0 (B), below 400. **This is a geometric estimate, not a measured post-route result.** Isolated macro placement, PDN generation and global-placement validation are recorded under `librelane/floorplan-snapshots/antenna-bank-shift100_20261124/`; details and explicit skips/retry are in the phase-1 handoff. No detailed route/KLayout antenna run has yet validated those predicted ratios.

Next, run a fresh route with this placement and the frozen exporter inputs, then recheck KLayout and OpenROAD antenna, connectivity, DRC, LVS, XOR and routed timing. If either marker persists, use only a net-specific, foundry-valid diode or legal layer-jump fix supported by the actual reroute geometry; do not touch antenna iteration/margin values, waive shapes, or add arbitrary diodes to the whole memory bus. The historical global margin 0/20/30 trials did not clear these markers; the margin-50 attempt used an incompatible filled checkpoint.

### B. Timing includes excessive delay chains, not just a deep RTL mux

[Worst SS setup report](../librelane/runs/RUN_2026-11-23_10-23-40_NATIVE/57-openroad-stapostpnr/57-openroad-stapostpnr__try04/max_ss_125C_3v00/max.rpt):

- Start `_162673_`: Ibex register-file read-address A bit 4.
- End `_161849_`: register-file storage `_GEN_0[733]`.
- Slack **-7.032284 ns**, arrival 142.697739 ns, required 135.665451 ns.
- The path includes ten `dlyb_1` cells and many small clock-buffer masters on the **data** path. These are not all clock-tree branches.

ODB checkpoint comparison establishes when the delay cells appeared: stage 58 (pre-repair) has no `dly*` master; stage 61 (`OpenROAD.RepairDesignPostGPL`) first has 1,756 `dlyb_1` and 49 `dlya_4`; stage 66 (`OpenROAD.ResizerTimingPostCTS`) has 1,726 `dlyb_1`, 257 `dlyc_1`, and 49 `dlya_4`, which remain through routed STA. Stage 61's final log records 21,639 inserted buffers in 13,278 nets, 21,283 resized instances, and 21,327 slew, 2,604 capacitance and 35 fanout violations at repair entry. The config labels hold margins 0.35/0.30 as “Overfix hold violations.” These facts locate the insertion in physical repair and make hold-margin over-repair a plausible contributor, but do not prove every delay cell was inserted solely for hold. Do not remove cells or alter hold/electrical checks; inspect the critical chain and same-edge hold paths in the fresh run.

Prioritize skew/hold/physical repair and local fanout first. A source-owned banked or predecoded register-file implementation is a candidate only after separating real combinational logic from inserted delay. It must preserve both read ports, x0, reset, RV32IMC behavior and cycle-level interfaces. Adding a pipeline stage is a microarchitectural change requiring explicit latency/handshake approval, not an automatic timing fix.

### C. SRAM hold is a concrete integration/clock-tree target

[Worst FF hold report](../librelane/runs/RUN_2026-11-23_10-23-40_NATIVE/57-openroad-stapostpnr/57-openroad-stapostpnr__try04/min_ff_n40C_3v60/min.rpt) shows `held_wdata[20]` to IMEM lane2 `D[4]`: arrival 3.892862 ns, required 4.008332 ns, slack **-0.115469 ns**. Source-register clock arrives at 2.911984 ns; macro clock arrives at 3.172750 ns with a slow macro-input transition.

Review SRAM launch/capture phases and sampling semantics against the pinned Liberty and functional model. The split/retained wrappers stage controls on a falling edge, while this data path is reported rising-edge to rising-edge. Verify actual path ownership before changing staging. Place the bank's holding registers/buffers close to its macro pins and balance the macro clock branch. Use local data-delay repair where actually needed; qualify both FF hold and SS setup after every change. Lowering main frequency alone does not repair a same-edge hold violation.

### D. Remaining quantitative gates

[Routed STA summary](../librelane/runs/RUN_2026-11-23_10-23-40_NATIVE/57-openroad-stapostpnr/57-openroad-stapostpnr__try04/summary.rpt): setup WNS -7.032 ns / aggregate 986 reported violations, hold WNS -0.115 ns / 10 reported violations, worst-corner slew 904, capacitance 326 and fanout 615. These counts aggregate/report corners and must not be presented as unique endpoint counts.

Group failing paths by main, USB, AON and asynchronous recovery/removal. The main-domain worst path does not establish that USB is clean. Retain recovery/removal checks and investigate reset-release trees per domain; a clock-group declaration is not CDC/RDC proof.

DRC was interrupted, so neither a DRC defect list nor a clean DRC claim exists. LVS was not completed. Obtain their reports before deciding which RTL/layout fix they need; do not infer failure or success from runtime.

## 4. Ordered implementation plan

### P0: Freeze the evidence and restore review visibility

1. Keep this exported/native run immutable and retain all failed attempts. Archive resolved configuration, stage-specific configuration/SDCs and generator/netlist/PDK hashes; current reverted configuration is not the configuration of every saved attempt.
2. Audit frontend fixes: assertion-source separation, generated Ibex reset/initialization compatibility and SoC reset predicates. Ensure changes live in generator/maintained source rather than only generated SV; regenerate once into an isolated candidate and compare interfaces and behavior. Synthesis success is not equivalence.
3. The maintained exporter now supports grouped existing archives and attempt-level export, with an explicit logical-stage catalog and per-run attempt ledger. The frozen command documented by the tooling owner is:
   `.\tools\dev\wafer_shell.ps1 -Performance -ExportRun <tag> -StageCatalogPath ..\deadhorse_asic\asic\docs\native_closure_logical_stages_20261123.csv -AttemptLedgerPath <this-run-ledger> -GroupExistingArchive -KeepRun`.
   The per-attempt command is printed by `make -C asic librelane-export-attempt-command ...`; it records exact stage ID, raw attempt directory, status and runtime. Do not invent a tag or label a stage pass from completion alone.
4. Parent/tooling verification reports the exporter freeze hashes match, grouped archive checks pass 9/9, and Pester passes 18/18. A separate resource expectation remains 4/5 by design; its pre-existing CUP expectation was not changed. After the physical-review reader released the raw paths, the Windows archive was grouped using its matching catalog and attempt ledger; the native original-tag tree remains unchanged.
5. Before a fresh run, freeze the **actual configured logical-stage catalog** and initialize a run-specific attempt ledger; export each completed attempt at a stage boundary with `KeepRun`. Never copy an actively written checkpoint, use the Windows export as a native resume source, or delete a native checkpoint to refresh Windows.

Acceptance: every completed stage becomes reviewable from Windows before the successor starts; retained run paths and hashes remain traceable. Keep exporter tests and their explicit resource exception visible. No unsupported flags, container recreation or VS Code tasks.

### P1: Make 2 MHz explicit without falsifying functional support

The user-authorized main physical diagnostic is now **500 ns**, changed only in the live [configuration](../librelane/config.yaml); [SDC](../librelane/chip_top.sdc) still derives the main clock from that setting. USB stays **20.833333 ns / 48 MHz**, AON stays **30517.578125 ns / 32.768 kHz**. The saved stopped run remains an 8-MHz run and is not relabelled.

This is a **diagnostic constraint profile**, not a functionally supported 2-MHz MCU. Current `SocProduction.scala` and `MainTimers.scala` only accept 8/9 MHz, and `EmitI1Peripherals.scala` selects 8 MHz. Feeding 2 MHz to the existing 8-MHz timer divider yields a 250-kHz tick instead of 1 MHz.

For a real 2-MHz operating profile, parameterize [SocProduction](../../hw/ip/deadhorse_mcu/hw/top/reference/src/main/scala/deadhorse/top/SocProduction.scala), [MainTimers](../../hw/ip/deadhorse_mcu/hw/ip/timers/src/main/scala/deadhorse/timers/MainTimers.scala) and [EmitI1Peripherals](../../hw/ip/deadhorse_mcu/hw/top/reference/src/main/scala/deadhorse/top/EmitI1Peripherals.scala) to accept an explicit 2-MHz profile. Derive timebase divisors from that parameter and test a two-cycle prescaler for the 1-MHz tick. Review programmable UART/SPI/QSPI rates, firmware timeouts, boot/reset/update and USB app-clock crossings. Preserve the 8/9-MHz profiles; do not silently change their defaults. Emit the candidate in an isolated, explicitly bound directory for validation, without making a second production snapshot or overwriting accepted outputs. Reconcile CPU/native/ROM inputs and fingerprints, then run affected native and integration matrices at 2 MHz. Unsupported throughput/rates must fail explicitly rather than use a silent fallback.

The 500-ns period may relieve main setup pressure. It does not change antenna geometry, DRC/LVS correctness, USB frequency, same-edge hold, reset recovery or electrical load limits. Do not promise shorter DRC execution from this change.

### P2: Physically localize the twelve SRAM lanes

Use actual twelve-instance names from [macro placement/views](../librelane/macros/macros_3v3.yaml) and [SRAM PDN](../librelane/pdn/pdn_3v3_sram.tcl). Keep 4-KiB IMEM, 4-KiB DMEM and 3-KiB retained capacity, and the pinned OCD macro family. The updated +100 µm X offset is a measured, isolated **candidate** for the two DMEM D[0] antenna nets, not a completed route/signoff result.

The stage-only test placed all 17 macros within the core, with no pairwise macro overlap; the SRAM extent is X=700–2051.3 µm inside core X=442.4–3489.92 µm. `OpenROAD.GeneratePDN` reported all VDD/VSS shapes connected and zero power-grid violations. It retained 36 `PDN-0110` and 17 `PDN-0195` warnings (the baseline had 36 and 18, respectively); those warnings remain visible and require review in the full route. `GlobalPlacementSkipIO` completed with zero flow errors; HPWL was 7.374147e6 µm versus 7.406402e6 µm for the saved baseline, and overflow 0.0987 versus 0.0986. This is a feasibility check, not proof of antenna closure or signoff QoR.

The isolated run used the saved 125-ns main-clock stage config and did not rerun synthesis, CTS, detailed routing, antenna, DRC, LVS or routed STA. The user-authorized current 500-ns main clock remains diagnostic; USB/AON are unchanged. Keep macro placement/PDN and all original checks intact, then validate the candidate in a fresh tagged flow after the exporter/catalog/ledger freeze is approved.

### P3: Reduce source-side fanout and logic only where attributed

Use synthesis hierarchy/source attribution and routed violating nets to rank native peripheral FIFOs, register files, timer comparators, address decode, reset distribution and boot/update control.

- Localize or duplicate combinational decode under equivalence; use banked/select trees for material mux fanout.
- Preserve arbitration/backpressure and executable-update ownership when partitioning bus decode.
- Consider memory inference only for storage that matches a supported macro port/latency/mask contract. Existing main memories already use macros; do not replace them with flops or shrink them.
- Partition reset synchronization/distribution by genuine clock domain, preserving asynchronous assertion, specified release behavior and boot/update reset contracts. Do not remove architectural resets just for area.
- Do not edit the emitted monolithic top as the only fix. Update maintained Chisel or handwritten integration SV and regenerate reproducibly.

Acceptance: lint/elaboration, equivalence where appropriate, complete affected package matrices and real-top boot/update/reset/drain consumers pass on matching input hashes; no feature loss or unsupported interface latency change.

Source-owned RF candidate: [IbexRegisterFile.scala](../../hw/ip/deadhorse_mcu/hw/ip/perf_core/src/main/scala/deadhorse/perf_core/IbexRegisterFile.scala), regenerated through [EmitTop.scala](../../hw/ip/deadhorse_mcu/hw/ip/perf_core/src/main/scala/deadhorse/perf_core/EmitTop.scala). Require the current `DatapathSpec` register-array model, `CoreSpec` and maintained core formal/equivalence gate; discover exact supported invocations from the package before executing. For the 2-MHz profile require a new `TimersSpec` case plus affected `UartSerialSpec`, `SpiSerialSpec`, `QspiSpec`/`QspiXipSpec` and native top boot/update/pad consumers. For macro changes require split/retained SRAM and consuming reset/update tests. These are planned obligations, not newly executed passes.

### P4: Recover a clean physical route, then finish actual sign-off

For placement, clock-tree, source or clock changes, start from the earliest affected compatible state; synthesis/clock-dependent optimization may require a fresh tagged run. Never replay an early checkpoint with a later CTS SDC, a filled GDS as a placement input, or the new 500-ns SDC while calling it the old 8-MHz baseline.

Keep one writer and one original tag per logical candidate. Run serially: source/frontend and netlist checks; floorplan/macros/PDN; placement/electrical repair; CTS/hold/setup; global/detailed routing; parasitics/STA; stream-out/XOR; antenna; seal/fill/density; DRC/extraction/LVS; final configured checkers/manufacturability. Use installed IDs/order rather than historical ordinal assumptions.

Antenna/layout fixes require re-running all downstream GDS/checks. Source changes require fresh affected functional evidence as well as physical evidence. Inspect each official output state and report; deferred antenna errors or a historical "Flow complete" message do not mean closure.

## 5. Runtime and environment strategy

The run used OpenROAD 4 threads, STA 1 thread and KLayout one worker/one thread. The live YAML's STA6/DRC4 direct-CLI defaults differ from Make's STA1/DRC1 overrides; use each stage's resolved configuration rather than prose defaults. The interrupted deck selected 163 subdecks, including CUP. Re-enabling CUP/Magic increased scope; compare only identical deck/input profiles when evaluating runtime.

Preserve current resource limits and PDK/tool pins. Re-measure cgroup CPU/memory ceilings and shared load before a proposed resource change. Recorded DRC peak was about 3.89 GB and its log showed continuing deck progress; that alone is not evidence of memory exhaustion or nonconvergence.

The first optimization target is avoiding repeated whole-route margin trials and explaining the 92-minute electrical-repair stage, not raising all thread counts or excluding decks. After demonstrated layout fixes, benchmark a single frozen checkpoint with equivalent result/QoR and explicit input hashes before promoting any resource change.

## 6. Release gates and handoff

Required physical handoff:

- Final primary GDS including final seal/fill, alternate streams, netlist/DEF/ODB/SDC and reports under [asic/final](../final/), with run-to-final SHA-256 comparison.
- DRC (enabled engines), LVS, antenna, density, XOR, setup/hold/recovery/removal, max slew/capacitance/fanout: explicit results, zero required violations.
- Macro-internal checks/exclusions documented; no undocumented waivers or suppressed missing metrics.
- PDK `792ef67037d74c8c51811eab3ce23cf793491296`, GF180MCU D, FD cells/pads and explicit TT/FF/SS 3.3-V views recorded, with all configured interconnect corners.
- Stage/attempt ledger, runtime/resource identity and source/generator/configuration hashes visible in Windows after every stage.

Functional release is separate: [current verification](../../hw/soc/docs/verification.md) has directed evidence but six native USB sampling cases still lack an authenticated witness. Source compatibility/reset changes and a new functional 2-MHz profile need fresh affected-package/consumer verification. CDC/RDC, macro internals, IO/electrical assumptions and wafer.space precheck remain separate obligations.

No RTL, SDC, PDN-script, antenna-margin, or full-flow change was made in phase 1. The +100-µm SRAM placement candidate is in the maintained macro configuration and was checked only through isolated placement/PDN/global-placement steps. The next implementation gate is a fresh, exportable route; do not infer antenna, timing, DRC, LVS or tape-in closure from the stage-only result.

# wafer.space LibreLane Flow Runbook

A design-agnostic guide for sequential GF180/wafer.space LibreLane synthesis, physical implementation, stage-local recovery, and GDS delivery. Project-specific values must come from the active checkout's Makefile/configuration, not this case study.

## Operating contract

- Use direct command execution in the current workspace, preferring an already-open project terminal when available. Do not require a terminal name/session handle in chat. Never create or run VS Code tasks, detached shells, or duplicate containers, and do not change IDE approval/security settings.
- Verify the selected shell/container maps to the intended workspace. In the Linux Nix shell, use Linux commands directly; host Docker commands belong only to an identified host PowerShell terminal. If the active shell is not initialized, use the project's direct shell helper from host PowerShell, not a VS Code task.
- For this Deadhorse checkout, reuse the existing performance container whether runs use its `deadhorse_mcu_perf_runs` native volume or the checkout bind mount. Resolve resumes in the actual lane, never in an exported copy; export native-volume runs to the checkout after completion. Final views, including GDSII, must be exported to `asic/final`. Do not recreate an available container simply to change its run mount.
- Use one `RUN_TAG` for a logical flow, including recovery; never split it into `_CONT_*` tags. At the requested endpoint, print and execute `make -C asic librelane-export-command RUN_TAG=<RUN_TAG> STAGE_CATALOG=<configured-stage-catalog.csv> ATTEMPT_LEDGER=<attempt-audit.csv> [KEEP_RUN=1]` from the Nix shell, then run its printed `wafer_shell.ps1 -Performance -ExportRun ...` command from host PowerShell. By default the verified grouped export removes only an unreferenced native-volume source; set `KEEP_RUN=1` if more work remains. Checkout bind-mounted runs are retained. The grouped archive is evidence, not a native resume directory. Existing raw Windows archives require `-GroupExistingArchive` after their readers release those paths. If host PowerShell is unavailable, report publication as pending.
- Use one writer per run. Do not clean or delete old runs/final artifacts without explicit authorization. Do not modify source/config while a flow is active.
- Discover stage IDs from the installed LibreLane version and run log. Do not assume a fixed stage count or stable IDs across versions/designs.
- The Deadhorse exporter groups each exact configured stage instance into a logical folder, with attempts named `<logical-stage-directory>__tryNN`; original raw names remain in the mapping. It records status and byte hashes in `archive-index.json`, `logical-stages.csv`, `attempts.csv`, and per-stage `stage-status.json`. Skipped/unrun stages stay visible as metadata and receive no fabricated attempt output. Supply a catalog from the actual instantiated installed flow and an audit of the actual run; the 83-stage 2026-11-23 catalog/audit are run-specific, not global stage definitions. Preserve suffixed IDs such as `OpenROAD.STAMidPNR-1`; a collapsed audit `Step` value is not a substitute for the exact configured ID. Never regroup while a writer or reader still depends on the raw paths.
- Each stage is its own gate. Wait until it exits; then inspect its completion state, `runtime.txt`, `state_out.json`, `error.log`, relevant checker reports, and only the last 100 lines of that stage's log. Skips are not passes.

## Before launch or resume

1. Resolve the project root, design directory, top, source manifest, slot, PDK root/variant/revision, standard-cell/pad/macro libraries, corners, SDC and local Makefile targets.
2. Confirm the container mount maps to the intended checkout and that the PDK active link/node metadata match the requested pin. Inspect the actual compatible LEF/Liberty/GDS views and voltages.
3. Check `/proc` for active LibreLane/OpenROAD/Yosys/ABC/STA/KLayout/Magic/Netgen processes and their command lines. If an EDA process exists, identify its run and monitor it; never start a second flow.
4. Check CPU/memory limits and shared-host load. Keep the project's thread/worker values; `-j` may control a step executor but not per-process OpenROAD or STA concurrency. For authorized Deadhorse memory adjustments, use host `wafer_shell.ps1 -Performance -RefreshMemoryLimit` while idle. It uses the smaller of available Windows and Docker Linux VM RAM minus a 10 GiB reserve (override only with approval), updates the existing container, and leaves CPU and swap policy unchanged.
5. Freeze source/config/PDK identity and the checkpoint. Set `RUN_TAG=<tag>` to the original run on resume; verify the selected checkpoint's inputs and use `INITIAL_STATE=<path>` if needed. Start a new tag only for an independent run or when no compatible checkpoint remains.
6. Verify functional clocks from the RTL/specification and SDC. A user-approved temporary clock is a diagnostic configuration only: keep it distinct from functional periods, preserve the run's resolved config, and restore source constraints at the requested time. Do not call temporary-frequency timing closure functional sign-off.

## Run and stage recovery

Run the project's synthesis-only entrypoint first when requested; verify its last checker and output state before beginning PnR. Use the normal full-flow target for end-to-end work. Avoid ad-hoc nested shell quoting for dictionary-style `-c` overrides; prefer the project's Makefile target, whose quoting and resource controls are already tested.

For each stage:

1. Record its ID and run directory from the live flow log.
2. Wait for the process to exit before reading the log tail.
3. Pass only with complete output/state markers and explicit checker results. An empty `error.log` alone is not evidence of success.
4. On failure, identify the first actionable cause from the last 100 stage-log lines, `state_in.json`, neighboring stage states, reports and process status.
5. Apply the smallest supported fix and retry the exact failed step with an explicit run tag and compatible saved input state. Preserve each attempt. If it fails again, diagnose the new evidence before trying another correction; after it passes, resume at its successor and continue to the requested endpoint.
6. If an upstream input changed, resume at the earliest affected stage with a compatible checkpoint. If no compatible checkpoint or supported resume path exists, start a fresh tagged run from synthesis. Never change inputs under an active process.
7. For already passing synthesis, use physical fixes first. Only authorize an RTL fix after proving the source defect and obtaining approval for that exact change; PnR failure is not permission to redesign the MCU. Assign single-writer ownership per file and keep the flow owner responsible for the run/checkpoint record.

After each stage/retry has exited, record its exact raw attempt directory,
configured stage ID, observed status and runtime. In the Deadhorse lane, use
`make -C asic librelane-export-attempt-command ...` to print the corresponding
host PowerShell command and execute it before starting the successor. This
publishes completed collateral/status incrementally; it does not alter native
checkpoint state or delete the native run. Re-exporting the same attempt is
idempotent; a new retry appends a new `__tryNN` folder and never replaces
earlier evidence. Unknown IDs, byte conflicts and interrupted-operation
markers are errors that require explicit recovery, not reasons to skip hash
verification.

For flow-only work, use the flow's own stage outputs and configured checks; do not launch separate verification suites or weaken a gate to advance.

## Floorplan-first recovery and cancellation

Freeze accepted RTL/generated outputs once synthesis passes. Map SRAM pin
faces, bank connectivity, CPU/controllers, clock branches and pad locations
before choosing macro positions. Compare legal bank spacing/orientations,
logic locality, routing channels and PDN access; keep each word's byte lanes
coherent. User-approved signal-pad remaps must update the adapter, pin map,
SDC and tests together, respecting pad capabilities and power/ground positions.

Each candidate needs a hypothesis, a frozen baseline, a bounded stage endpoint
and quantitative acceptance criteria. Compare congestion, bank wirelength,
clock skew, setup/hold and electrical violations across all required corners.
Do not promote GRT estimates or nominal-TT improvements without a compatible
fresh route and extraction. Do not reuse stale SPEF or repeat an unchanged
long DRC failure. Macro-internal pad-rule violations must be distinguished
from top-level routing defects; moving core SRAMs cannot repair pad geometry.

On cancellation, stop only the identified run's parent and descendants and
verify both project lanes, without restarting containers. Preserve incomplete
attempts as cancelled, not passed. After all writers stop, use the existing
host export command with `KEEP_RUN=1` / `-KeepRun`. Export every attempt and
root/run-control/isolated diagnostic branch, including files outside the
grouped index, with source-to-Windows path/size/SHA-256 verification. Record
the manifests under the original run tag; do not clean native checkpoints.

Keep the last coherent published views in `asic/final`; a stop/export request
is not permission to promote a floorplan experiment. Fingerprint native and
canonical final bundles before diagnostics and export. A full-flow resume can
autosave into native `<RUN_TAG>/final` even when `--save-views-to` points
elsewhere. Prefer isolated-step execution for experiments. Preserve and
explicitly account for any changed metrics or added diagnostic SPICE rather
than silently mixing them into the published bundle.

### November 24 session: why closure did not improve decisively

Synthesis had passed; repeated physical diagnostics were not new synthesis
failures. Recovery expanded into a Scala/Chisel clock-profile experiment
instead of prioritizing bank/logic locality early enough. The user reverted
that experiment; its historical tests are not current-source qualification.
The early uniform SRAM shift was not a systematic bank-placement comparison.
Multiple isolated repair branches produced estimates, not a promoted,
all-corner post-route improvement. The complete candidate's antenna, density
and Magic DRC passed, but 957 CUP.3 markers were traced to the pinned pad GDS;
core floorplanning cannot remove that separate library blocker. Diagnostic
LVS matched with SRAM internals excluded, not a complete sign-off pass.

These are execution/scope failures to avoid, not evidence that the MCU must
be redesigned or that more runtime/resources will produce convergence.
Future work must stay physical-first, publish measured comparisons promptly,
honor deferred USB scope, and stop at cancellation.

The eventual placement comparison did not close the design: centered SRAM
rows (A) reached routed nine-corner STA but still had aggregate setup
-4.647 ns and hold -0.1689 ns; inward-facing 2x2 SRAM placement (B) failed
early screening and was not routed. Moving four QSPI receiver flops toward
the clock side (C) improved their pre-repair hold paths by about 59-66 ps,
but slightly increased routed wirelength and did not improve post-repair TT
hold versus A. Its combined post-route STA was cancelled, with no output
state. These results remain isolated, not production placement or sign-off.

The final stopped native copy was exported separately to
[`native-stop-export-20261124`](../asic/perf-exports/native-stop-export-20261124/)
because the earlier grouped archive retained five stale root mappings
(three logs and two native-final metrics). The new copy contains all 1,617
native files under 83 logical stages / 88 attempts; additional isolated
experiments remain in the checkout-bound
[`run-control` tree](../asic/librelane/run-control/RUN_2026-11-24_04-49-30_NATIVE500NS_X100/).
Do not silently treat an earlier grouped root snapshot as the latest complete
native export. Canonical `asic/final` was not replaced by these experiments.

## Completion and evidence

Keep these outcomes separate:

- `GDS_GENERATED`: primary GDS exists, is nonempty, and has a recorded path, size and SHA-256.
- `FLOW_COMPLETE`: LibreLane reached its final configured step and all enabled checks have explicit outcomes.
- `PASS`: all user-required gates are clear. For the flow expert's default physical-closure status, available DRC/LVS/antenna/density/XOR, setup/hold, max-slew, max-cap and fanout checks must be clear. Missing/unavailable metrics remain unverified, never zero.
- `PARTIAL`: artifacts exist but a required check is open, a non-gating violation remains, or a macro/check scope is excluded.
- `FAIL` / `BLOCKED`: required stage/check failed / prerequisite or tool is unavailable.

Final handoff includes exact run tag and source/config/PDK identity, stage table and retry history, all final GDS streams with hashes, checker outcomes (including disabled/non-gating checks and LVS macro exclusions), runtimes/resource limits, and open functional/timing/electrical/CDC/tape-in items. Do not treat flow completion as tape-in approval.

## Speed and debugging lessons

- Measure the active stage and inspect its completed log tail before changing resource knobs. Synthesis/Yosys-ABC is not necessarily the long pole; detailed routing, antenna repair, STA corners, KLayout DRC, and LVS can dominate.
- Keep executor jobs, OpenROAD threads, STA concurrency, DRC threads, and DRC workers as distinct settings. Confirm what the installed tool version actually honors. Never infer speedup from one run or transfer another project's resource profile blindly.
- When the project uses multiword CLI overrides, PowerShell `-Run` quoting can split values into apparent config paths. Prefer `make` targets. If an invocation is rejected before the flow starts, correct the argument transport; do not call it a failed physical stage.
- On a process crash after a tool has produced intermediate outputs, require the stage's official output state before passing it. Verify no child remains, then retry that stage from its saved input. Do not assume a crash is harmless because routing itself printed zero violations.
- Web research is for unresolved local tool/PDK issues. Prefer upstream LibreLane/OpenROAD/GF180 references, cite them in the handoff, and do not transplant another project's PDK or design constraints.

## Case study: Deadhorse GF180, 2026-11-17

This case study is evidence about one design, not a generic default. The current run is `asic/librelane/runs/RUN_2026-11-17_18-55-02`; its detailed area/timing/source analysis is in [the run-specific report](../asic/docs/soc_synth_report_RUN_2026-11-17_18-55-02.md).

- Target: `chip_top`, wafer.space 1x1, GF180MCU D, nominal 3.3 V; explicit GF180 FD 3.3 V Liberty corners, FD pads, OCD SRAM macros.
- Synthesis first failed JSONHeader on a USB reset `always_ff` with multiple asynchronous edge events. A single combined active-low reset preserved asynchronous package-reset/VBUS assertion and the two-flop USB-clock release.
- The first mapped netlist had one unmapped hierarchical `uart_telemetry` module because its `keep_hierarchy` attribute blocked the configured flatten pass. Removing the attribute allowed all synthesis checkers to pass; do not weaken the unmapped-cell checker.
- A first full-PnR launch through PowerShell rejected multiword `-c` values before starting a stage. The project Makefile handles those values; use it instead of hand-built nested quoting.
- `RepairDesignPostGPL` had an incomplete attempt while loading STA libraries; rerunning only that stage produced output state. Detailed routing then completed with zero final router violations but segfaulted in post-route `check_antennas`; stage 43 was retried, then the saved flow resumed through later DRT attempt(s) and completed stream-out/checks. The retry fixed the stage without repeating synthesis/placement.
- Final DRC, antenna, density, XOR and LVS checkers reported zero errors; setup/hold reported zero violations under the run's constraints. Netgen used `LVS_INCLUDE_MACRO_NETLISTS=false`, so SRAM/ID macro internals were not independently LVS-verified.
- Electrical limits were not clear: worst reported slew 320, capacitance 317, fanout 233. Those checks were non-gating in this run. Per the user's chosen electrical acceptance policy, such a run is `PARTIAL`, not `PASS`, until all available electrical violations are zero.
- Both system and USB SDC periods in the retained run were temporarily 500 ns (2 MHz). The current ASIC targets are 100 ns MCU/system (10 MHz) and 20.833333 ns external USB (48 MHz). The retained GDS is not evidence of 10/48 MHz closure.
- Primary GDS: `asic/final/gds/chip_top.gds`, 204,441,834 bytes. Alternate KLayout stream: 83,957,140 bytes; Magic stream: 217,406,818 bytes. SHA-256 and all final deliverables are in the run-specific report.
- Long steps observed: KLayout DRC 1:41:11, Magic DRC 22:33, Netgen LVS 2:18, post-route STA 8:26, IR-drop report 5:48. These are measurements from this shared-host run, not promised duration estimates or a controlled optimization comparison.

# Template 1.6.1 / primary Ibex 32-KiB SRAM TODO

Requested 2026-11-27. Preserve the USB E14 hard macro, smaller CPU memory,
physical pad ring, existing runs and canonical final views.

- [x] Review historical configuration notes separately from current source evidence.
- [x] Verify all 37 published E14 views by byte count and SHA-256.
- [x] Review E14: final macro timing and physical checks pass under PDK `792ef670`.
- [x] Review completed parent `RUN_USB_PARENT_FULL_2026-11-27_F`.
  LVS and antenna pass; Magic DRC is zero. KLayout has 957 raw CUP.3
  markers waived by the existing unchanged-PDK-pad classifier, but final
  manufacturability reports DRC failed. This is not raw-zero closure.
  F was separately copied and SHA-256 verified to the checkout; its grouped
  export remains pending because the existing USB ledger cannot catalog Chip.
- [x] Implement **32 KiB total** for the primary Ibex: 16-KiB IMEM at
  `0x20000000..0x20003fff`, 16-KiB DMEM at `0x20004000..0x20007fff`,
  stack top `0x20008000`. Lite's 3-KiB retained SRAM is unchanged.
  The 64-KiB flash slot accommodates both memories plus the image header.
- [x] Update both Nix flakes/locks to template 1.6.1 LibreLane `2221a87e`
  (3.1.0.dev7), and enable PDK
  `2fdf40d5736413bb321c31418462aefc17b919b8` in `deadhorse_mcu_perf`.
  Keep local tools, physical pads and accepted USB views.
- [ ] Verify the actual macro SPEF annotation fix before relying on parent STA.
  Template 1.6.1 pins LibreLane `2221a87e`, whose `read_spefs` still uses
  `read_spef -corner`. Issue [1075](https://github.com/librelane/librelane/issues/1075)
  reports that the initial fix is incomplete; current dev `5ad21c81` does too.
- [ ] Prepare official precheck 1.8.1 (commit `493be696`) and retain all checks.
- [x] Implement memory decode, boot/image/linker/update and DMA emitted-RTL
  bounds. Regenerate ROM/fixtures. RTL review reports lint/lint-chip,
  focused (6), structural (1), flash (7), production boot (5 scenarios),
  update (6), partial pads and native-platform benches passing; image Python
  tests 8/8 and C reader pass. Larger-memory boot timeouts were raised.
- [x] Update the canonical config, both generated USB parent overlays,
  36 SRAM placement entries and matching PDN bindings/grids.
  Exact instance sets, core containment and nonoverlap checks pass.
  Placement remains provisional; these rectangle checks are not PnR.
- [x] Add `usb-parent-synth`; source-check/compile pass in the updated
  performance environment (PDK-model warnings retained). Flow/manifest
  tests pass 22/22. Published USB view/input hash checks pass.
- [x] Verify both lanes idle and launch attached synthesis-only
  `RUN_USB_PARENT_FULL_2026-11-27_SYNTH32K`, through
  `Checker.NetlistAssignStatements`, using the preserved E14 macro directory.
- [x] Synthesis completed: nine executed stages pass through
  `Checker.NetlistAssignStatements`; zero unmapped cells, inferred latches,
  synthesis-check errors and lint errors. There are 852 retained lint warnings.
  The mapped netlist has exactly one `Usb` and the expected 36 SRAM leaf paths.
  Yosys reports 91,914 instances / 4.435622 mm2 instance area; this does not
  establish routed core utilization. Synthesis runtime: 2 min 21.450 sec.
- [x] Execute the printed host `wafer_shell.ps1 -Performance -ExportRun ...`
  command with `-KeepRun`. The checkout archive verifies nine attempts /
  83 configured stages (74 unrun); native resume checkpoints are retained.
  [Run archive](../librelane/runs/RUN_USB_PARENT_FULL_2026-11-27_SYNTH32K/) and
  [identity/metrics](../librelane/run-control/RUN_USB_PARENT_FULL_2026-11-27_SYNTH32K/synthesis-evidence.json).
  Netlist SHA-256:
  `ecb2928e85db767173f4e2d77d5bae923e8b05af1a159d894626eea93bb5637c`.
  No GDS is generated at this endpoint. The inherited main constraint is
  diagnostic 500 ns; independent USB is 48 MHz. No timing closure is claimed.
- [ ] Repair the pre-existing native source/emitter mismatch and regenerate DMA
  rather than retaining hand-patched generated bounds. The updated Scala range
  spec is blocked by unavailable offline `scala-library` 2.12.21 dependencies.
- [ ] Run a fresh full physical flow and precheck 1.8.1 under the new PDK.
  Requalify the pad baseline and macro integration; retain raw DRC reports.
  No DRC/LVS/antenna or extracted timing closure follows from synthesis.
  - [x] SYNTH32K resumed through `Misc.ReportManufacturability` (native
    `final/` has GDS): LVS pass, XOR 0, Magic DRC 0, KLayout DRC 0 unwaived
    (957 pad CUP.3 waived after regenerating the CUP.3 baseline for
    `2fdf40d5`; DRC deck/marker sets unchanged, only pad GDS hash differs).
    Gating failure: 48 KLayout antenna markers (ANT.16 thin-gate on SRAM
    D/A pins, thick-gate on 4 Usb pins; partial nets OpenROAD cannot see).
    Hold -1.47 ns (SS) from CTS macro clustering four SRAM CLK pins onto one
    clkbuf_8 (6.97 ns slew). Setup -0.39 ns SS is only the D+/D- receive-pad
    D77 class (no SDC change made). `asic/src/chip_core.sv` had its
    port-list `;` deleted during the run (12:11 local); restored to the
    frozen hash, edited copy kept in the session folder.
  - [x] `RUN_USB_PARENT_FULL_2026-11-28_A`: CTS aborted (ORD-2008) with
    `CTS_MACRO_CLUSTERING_SIZE: 1`; knob reverted.
  - [x] `RUN_USB_PARENT_FULL_2026-11-28_B`: `Odb.MacroPinDiodeInsertion`
    inserted 1084 diodes. Reached step 80: KLayout antenna 0, LVS 0, Magic
    DRC 0, KLayout DRC 0 unwaived (957 pad CUP.3 waived), route DRC 0, XOR
    clear. Deferred gating error: hold (-1.46 ns SS, 4 endpoints, one flop to
    SRAM D[4]; 6.97 ns SRAM CLK slew). Setup -0.39 ns SS is only the D77
    receive-pad class. No saved views.
  - [x] Windows copies (2026-11-28, `docker cp`, native runs retained):
    final views `asic/final/usb_parent/<tag>/` (36 files, SHA-256 equal to
    the container manifest, `VIEWS.sha256`) and run trees
    `asic/librelane/runs/RUN_USB_PARENT_FULL_2026-11-28_B/` and
    `.../RUN_USB_PARENT_FULL_2026-11-27_SYNTH32K_FULLFLOW/` (DRT `drc.xml`
    symlinks become files). GDS SHA-256: `_B` `784b327e...ebdc299`,
    SYNTH32K `b2033d61...b415182b`.
  - [x] `RUN_USB_PARENT_FULL_2026-11-28_C`: adds
    `CTS_MACRO_CLUSTERING_MAX_DIAMETER: 150`, `CTS_CLK_MAX_WIRE_LENGTH: 500`.
    KLayout DRC stalled after host sleep (attempt `69-`); resumed FROM
    KLayout.DRC (`70-`). Reached step 81 with GDS: LVS 0, Magic DRC 0, KLayout
    DRC 957 = waived pad CUP.3, antenna 0, setup 0 violations (USB receive
    pads now pass), max slew 47 / max cap 130 warnings. FAILED hold in all
    corners: 188 flop->SRAM D/A endpoints at FF (WS -0.40 ns), 46 at TT
    (-0.31), 6 at SS (-0.11). Placement/GRT estimate overstated these data
    paths by ~1.1 ns (est. +0.81 vs RCX -0.31 on the same path). Copied to
    `asic/final/usb_parent/<tag>` and `asic/librelane/runs/<tag>` (36 views
    SHA-256 verified; GDS `bf9eaf7f...b61cc74`).
    Rejected fix: global `GRT_RESIZER_HOLD_SLACK_MARGIN` 1.5 (isolated trial:
    15625 endpoints, 21824 buffers, 86% utilization, unrepaired).
  - [x] `RUN_USB_PARENT_FULL_2026-11-29_D`: `PNR_SDC_FILE` =
    `chip_top_pnr.sdc` (1.6 ns hold uncertainty on the 36 SRAM CLK pins only;
    sign-off SDC unchanged). Isolated post-CTS trial: 1080 vs 986 hold
    buffers, utilization unchanged, hold +0.78 / setup +7.9 ns, 0 violations
    (estimate; RCX sign-off pending).

Synthesis cannot establish DRC, LVS, antenna or extracted timing closure.
The previous parent has a reported -0.43-ns receive-pad setup failure and other
SoC electrical violations. No receive false path or weaker check is authorized
by this TODO. E14's old-PDK closure is not new-PDK qualification.

_D result (2026-11-29): flow complete through step 80 (ReportManufacturability), exit 0. LVS 0, Magic DRC 0, route DRC 0, antenna 0, KLayout DRC 957 = waived pad CUP.3. Sign-off hold WS +0.140 ns (FF), setup WS +1.224 ns, 0 violations in 9 corners (500-ns diagnostic main clock). Max slew 47 / max cap 130 warnings remain. GDS SHA-256 d5ed68a2...fbd83caa4 (203,348,366 B); views in asic/final/usb_parent/<tag> (36, VIEWS.sha256), run tree in asic/librelane/runs/<tag>.

_D electrical warnings (STAPostPNR checks.rpt, SS): max slew 36 pad PAD pins (1.62 ns vs 1.0, external load) + 11 pad OE pins (-0.147 ns, core-driven); max cap 54 top-level PAD ports (bond-pad/board load vs 0.2 pF default limit), 34 clk_PAD2CORE CTS leaf buffers + 4 wire buffers (0.31-0.35 pF vs 0.2); max fanout 16 wire / 3 load_slew buffers, 1 Ibex clock leaf, 4 pad Y. None inside the USB macro. Not yet fixed; boundary-limit SDC changes need user sign-off.


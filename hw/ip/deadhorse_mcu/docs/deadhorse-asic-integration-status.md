# Integer MCU ASIC integration status

Status: PARTIAL / BLOCKED; no integration or physical sign-off.

## Performance SRAM resize to 16 + 16 KiB (current; supersedes 4 + 4 KiB below)

The primary Ibex SRAM is now 32 KiB: IMEM `0x20000000..0x20003fff` and DMEM
`0x20004000..0x20007fff` (stack top `0x20008000`). Each array is a new
`soc_sram_array` of four unchanged `soc_sram_bank` 1024x32 banks; address
bits `[13:12]` select the bank and only that bank's four macros are enabled.
The 32 performance macro paths under `u_platform.u_memory` are
`u_imem.bank0..3.lane0..3` and `u_dmem.bank0..3.lane0..3`; the lite memory
and 3-KiB retained `u_retained.u_retained.lane0..3` are unchanged (36 SRAM
macros total). The 64-KiB flash slot, image format and header are unchanged;
only the per-bank limit is now 16384 bytes.

* Executable update: destination window is IMEM `0x20000000..0x20004000`;
  the staged validator reads 8192 words (32768 bytes) for its CRC.
* Generated `lower-update/Dma.sv` (update bound `33'h20004001`) and
  `DmaEngine.sv` (aperture `33'h20008001`) were **hand-patched**:
  regeneration is BLOCKED because the Scala sources lag the emitted RTL
  (`splitAsicMemory`/`externalRetainedMemory`/`trustedColdImage` and the
  DMA update ports) and the offline env cannot resolve sbt dependencies.
  `SocSplitDmaRangeSpec` was updated but not executed.
* Boot ROM and update/pad fixtures were rebuilt from source; integer-link
  image is byte-identical. The ROM zero-fills both full 16-KiB banks, so
  boot/update simulation time is longer.
* Twelve-lane statements, hashes and fingerprints later in this ledger are
  **historical and STALE** for the resized design. ASIC placement/PDN/macro
  configuration under `asic/**` must be updated by its owner.

## 2026-11-23 rationale, comments and visual documentation

This follow-up explains the existing integration; it does not change its
logic, pad assignment, clocks or acceptance gates. The
[visual pad map](../../../../asic/docs/pad_map.md) now pairs the exact tables
with a die-side pinout, RX/TX/OE/IE paths, byte-lane organization, boot/update
flows and clock/reset intent. The
[current architecture](../../../soc/docs/architecture.md) explains the
composition, ordering, privilege and fail-closed decisions; historical
Riscay/mesh diagrams remain clearly separated.

- Added purpose/invariant comments and compact sketches in 36 handwritten
  RTL, Scala, firmware, fixture and helper files. Comment-stripped language
  token comparison reports **36/36 unchanged**; both Python helpers also
  parse as valid ASTs. Generated outputs and vendor USB sources were not edited.
- Seven root/ASIC/SoC Make, YAML, SDC and PDN files have identical non-comment,
  nonblank lines before/after their explanatory additions.
- Current SoC and chip-top Verilator lint/elaboration exit 0 with no errors;
  42 SRAM-model warnings remain (8 LATCH, 30 MINTYPMAXDLY, 2 SPECIFYIGN,
  2 WIDTHEXPAND). Five existing ASIC resource/Make tooling tests pass.
- Eighteen current Mermaid diagrams parse with a local Mermaid parser;
  80 relative links (including referenced heading anchors) resolve, and
  affected Markdown fences are balanced. ASCII pinout/sampling/lane sketches
  supplement the diagrams; these are explanatory views, not layout extraction.
- The current 896-file conservative byte fingerprint is
  `6ce96c645c6115d49bb95f0c7f43e7ebacc3468900a39ae06074a3864178c55a`.
  It differs from the frozen simulation receipt below because comments and
  configuration prose changed. That older receipt is preserved, not relabeled.
  No new simulation/package run, synthesis, Yosys witness reconstruction or
  physical flow was performed for this comment-only follow-up.

The six native USB sampling cases still lack their authenticated witness;
full acceptance remains blocked. Documentation and executable-token
equivalence do not close that obligation or CDC/RDC/electrical/physical gaps.

## 2026-11-23 runnable-gap continuation — PARTIAL / BLOCKED

* The earlier SoC results below are historical for modified fixtures and ROM.
  Real-top `+ABORT_STALL` exercises a native UART DMA offer against
  **testbench-injected SRAM admission backpressure**; payload remains stable
  for 20 cycles while core reset aborts the update. After release it observes
  exactly one grant and error response, DMA drain, and reset-held failure
  without validation or staged entry. This is not a proof of every drain
  ordering; the previously covered synthetic private-controller tests remain
  distinct from this real-origin/native-DMA witness.
* The real `chip_core` pad firmware first waits for all four compare events,
  then switches all four timer pads to input capture. An external peer changes
  two rising and two falling inputs; all four software-read timestamps must
  fall between independently sampled software time bounds. The pad regression
  also retains its prior peripheral traffic and reset assertions.
* Core reset originally reproduced a ROM failure: native QSPI showed
  `enabled=1`, `raw_select=0`, `can_start=0` when the restarted ROM issued a
  raw status command. ROM now disables XIP with the native apply key before
  issuing that command. Tests cover core restart after application entry and
  during accepted XIP, main-service restart, and AON-service reset with
  continuing main execution. `BootRelease` intentionally retains the open
  epoch across AON-service-only reset; warm reset remains a separate
  fail-closed/cold-recovery policy. USB service reset/VBUS are exercised by
  the independent pad peer. None is exhaustive RDC/electrical qualification.
* Static source expansion matches both in-place manifests exactly:
  Ibex 17/17 and lower-update 126/126, 158 total configured RTL files, no
  duplicates. The actual pad simulation reports twelve PDK SRAM lanes; their
  paths match the twelve `macros_3v3.yaml` placements and twelve PDN
  connections, with a matching three-bank/four-lane PDN Tcl loop. These are
  elaboration/static checks, not LibreLane flattening, placement or power
  closure. SDC now identifies SPI MISO as `input_PAD[3]`, constrains QSPI
  input lanes `bidir_PAD[10:13]`, and uses 30517.578125 ns for 32.768 kHz
  AON. SDC semantics, macro half-cycle paths and physical timing remain
  unverified until an authorized physical flow.
* Independent pinned-native builds with `OUT=build/asic/firmware-repro`:
  `make -f sw/boot/asic/Makefile all integer-fixture update-fixture
  pad-fixture`. The rebuilt lite binary/VMEM, ROM SV and all three packed
  fixture images byte-match the selected outputs. No CPU hierarchy was
  copied. The selected ROM SV SHA is
  `7dd566ebf2e3f2f0ba239d5481af65b8071632b5bbc9c34abf13543f4c7b2fcd`;
  ROM C is `13c922e9ab518810a9399ceabaa08467eca2d80d85f48c441ce37a307d8be39a`.
  This does not independently regenerate the native lower or Ibex RTL.
* The six `UsbSamplingSpec` executions remain failures in the preserved XML;
  their current prerequisite status is **BLOCKED** pending an authenticated
  generated sampling witness. No Yosys reconstruction was run. The native
  matrix and full acceptance are not passing, so `sim-all` deliberately
  retains its nonzero gate. Formal, CDC/RDC, full pad/protocol coverage,
  timing and physical qualification remain open.

Final frozen-input verification, from the workspace root:

```
tools/dev/wafer_shell.ps1 -Performance -Run 'make -C hw/soc fingerprint'
tools/dev/wafer_shell.ps1 -Performance -Run 'make -C hw/soc source-check lint lint-chip sim-all'
tools/dev/wafer_shell.ps1 -Performance -Run 'make -C hw/soc fingerprint'
```

The middle invocation ran both lint elaborations and 26 simulation processes:
six focused, one structural, seven intermediate flash/trap, five production
reset/boot, six update, and one chip pad process. All 26 reached their PASS
assertions and `$finish`/normal completion, with no simulator failure or
skip; these SystemVerilog processes do **not** emit XML. The invocation then
exited 2 from `make` solely at its deliberate `sim-all` BLOCKED gate.
The preserved full output is `hw/soc/test/sim_build_split/continuation-soc-final.log`,
SHA-256 `4d5ff6ac45511b11276fc46a79d4c514e7ea036395c1b190a32e7d002a2258d0`.
An earlier pad fixture failed because it switched to capture before compare
fired; firmware now waits for all compare events. The initial core-restart
failure above preceded the ROM fix. Neither failure is counted as a pass.

The `fingerprint` target reported the same 896-file conservative input-set
SHA-256 before and after the final run:
`c53e2b7a6b08fbeef3661507ba3b1bde71aa0dbdef860b8af4e0e371e478d56f`.
It includes generated RTL/manifests, test SV, firmware sources and images,
PDK models, compiler configuration and native generator source. A check
against the actual Verilator `__verFiles.dat` records for structural, flash,
production and chip-pad simulations found zero workspace dependencies missing
from the set. Nix tool/system inputs are identified separately; this is not
proof that the emitted native RTL was regenerated from current Chisel inputs.
Wafer container image is
`sha256:d741d067a8761ee6dd468fd250ddc3c7a486d7942a62cc5a21c5f7905c7c78b2`;
Verilator 5.046 `verilator_bin` SHA-256
`be7ba7075393710a6d29c6b74b2d69c84381f6303f793bb8f91e213875a7267c`;
Icarus 13.0; Python 3.13.13; simulator C++ compiler GCC 15.2.0. Firmware
GCC is 13.2.0 in native image
`sha256:f209baac12820b20fb036bb77e0078060b6ecc31e142f47d596aaa020502f4df`.
No SoC/native test process remained after the run.

Physical source SHA-256 remains: `chip_top.sv`
`fe6019f5e105d83fbe2979796fa55e2620c11ef159c12982f5fdb01a863f43e5`;
`slot_defines.svh`
`ca0395c63097c57543942c01793ec423b73fe558745507677e2e65e6d83b79dc`;
`generated_defines.svh`
`8722fffcd687c4f6fb77b28fde72d9a10773e3f5112b8547a408211e7e89b767`.
Selected final SDC SHA-256 is
`e5c30a0a0c470c0f1d0207139d7f19dc1884ed9297f1c40e647d5aab7640732d`.

## 2026-11-23 acceptance continuation — PARTIAL / BLOCKED

Current checkpoint (functional simulation only):

* `make -C hw/soc source-check lint lint-chip sim-focused`, inside
  `tools/dev/wafer_shell.ps1 -Performance -Run`, exited 0. Six focused
  tests include private descriptor bounds/rearm/drain/abort and CRC SRAM
  readback; the private controller bench uses a synthetic CPU requester.
  A static set comparison of configured sources with emitted manifests found
  lower-update 126/126 and Ibex 17/17, no missing or extra entries. This
  does not qualify LibreLane glob resolution or physical instance names.
* `make -C hw/soc sim-update`, same shell, exited 0 for successful real
  UART DMA update, corruption, core reset, main-service reset and warm reset.
  Success checks actual staged application retirement without a subsequent
  flash read. Warm reset deliberately remains fail-closed under the frozen
  locked-loader policy; the fixture checks this before cold recovery. An
  earlier test expecting autonomous warm reboot failed and was corrected to
  the documented policy, not counted as evidence of autonomous warm reboot.
* `make -C hw/soc sim-pads-partial`, same shell, exited 0 on the current
  fixture: three UART loopbacks, two SPI selects with external bytes, GPIO,
  nine PWM, four compare outputs, host I2C byte/ACK/read, recovery I2C ABI
  read, four-lane QSPI TX/RX on both selects, and USB SETUP/ACK, pull-up,
  VBUS loss and USB service reset. The fixture also asserts cold, warm,
  core, main-service and AON-service reset pins and checks domain assertion
  or isolation. It is not a full reset-restart, exhaustive protocol, CDC or
  electrical qualification; UART is loopback, not an independent serial
  oracle. The fixture accelerates AON to 500 kHz rather than the provisional
  32.768 kHz board profile. Its Verilator initialization explicitly
  initializes PDK CEN and core reset, which is not physical-reset timing
  evidence. SoC checks use Verilator 5.046, Icarus 13.0 and Python 3.13.13.
* The first USB pad fixture timed out because it sent traffic when pull-up
  asserted but before the PHY's receive-enable guard. The corrected peer
  waits 4000 USB edges and checks a real packet/ACK; the final run passes.
  Building its firmware in the wafer shell failed because the RISC-V GCC is
  absent there; `python tools/env/run.py run -- make -f
  sw/boot/asic/Makefile pad-fixture` from the native root passed using the
  pinned toolchain.
* `make -C hw/soc sim-all` completed every currently wired test above plus
  structural bootstrap, seven intermediate flash/trap cases and two
  production-boot cases, then exited 1 at its explicit BLOCKED gate for
  remaining integrated update/drain/error and pad qualification. The isolated
  native package matrix in `build/acceptance-20261123a` exited 1: sbt and
  56 XML files report 203 tests, 175 successes, 28 failures, zero errors or
  skips. The failures are the eight USB suites and two real-USB SoC suites;
  the isolated build lacks prepared `build/vendor/usb/rtl/sie.v` and
  `build/t19/regmap/usb_regs.json`. The original XML files are preserved in
  `build/acceptance-20261123a/first-test-reports`. After this runner exited,
  the maintained USB preparer and register-map generator were run in that
  isolated build and the USB suites plus `SocI1Spec` and `SocI1UsbSpec` were
  rerun with `python3 tools/sbt.py "hw/testOnly deadhorse.usb.*
  deadhorse.top.SocI1Spec deadhorse.top.SocI1UsbSpec"` in the pinned
  isolated container. It exited 1 after 22m24s: 11 completed suites,
  38 tests, 32 successes, six failures, zero errors or skips; the eleven
  XML reports are preserved in `build/acceptance-20261123a/usb-rerun-test-reports`.
  The rerun exposed a further prerequisite: all six
  `UsbSamplingSpec` cases fail because `build/plan03/usb-sampling-active.txt`
  and its authenticated generated observer are absent. The maintained
  `sampling_witness.py` reconstructs a Yosys graph; synthesis is not
  authorized in this task. Supplying the previously authenticated witness
  and binding or explicitly authorizing its reconstruction is required.
  The failures are the positive case and five fault-injection cases
  (lookahead, outputs, spacing, outputs-phase, spacing-phase). All other
  rerun cases, including real-USB `SocI1UsbSpec`, passed. The native
  matrix remains FAILED, not a pass; no native test runner remained after
  this rerun.

Selected current/tested SHA-256 values (not a complete transitive pre-run
freshness receipt):

| Input | SHA-256 |
|---|---|
| `hw/soc/test/tb_chip_native_pads.sv` | `4c3fc0d5196f4cfbb90d678ef06a6d066ca96d4fa26e9496368ebec00042082b` |
| `hw/soc/test/usb_pad_peer.sv` | `0ea1b6af2d4ca1320be7ad28129a7d163c799d0d3a588e86de88ac5147262a51` |
| `hw/soc/test/tb_soc_production_boot.sv` | `b2265549430f49997157fddb2a08ac74e7eb2f23b4d5f9b42d94234cb3ce57b7` |
| `hw/soc/test/tb_soc_update_control.sv` | `f2b1e5e36e723d52fd8fe5a09325a0e2ff85d2a9229b036127bc6a9a7f8ec9a2` |
| `dv/soc/pad_fixture.S` | `f43c6a124d2dfe11c68d640bcdcad58c98dd6496a5e107b8533715e2d289ba59` |
| `build/asic/pad-fixture/image.bin` | `a02cb410986024a90c3fb991a99bf3ab054f3a2cb613bd8a8a7383c7b5bd55a0` |
| `hw/soc/src/soc_update_control.sv` | `005daca4d78d741579391e9c73429344ab7c19ea569afbaa6ab5ac0afdabd8e6` |
| `hw/ip/dma/src/main/scala/deadhorse/dma/Dma.scala` | `f62146f57dc9d95b0631af310f677eb3c0644f8b0504094032218a9bd1cf422a` |
| `hw/ip/dma/src/main/scala/deadhorse/dma/DmaEngine.scala` | `b7168cf865aff357006c25aa4c178c08bf4604127dd18311e5952d269196d317` |
| `hw/top/reference/src/main/scala/deadhorse/top/SocI1Peripherals.scala` | `f19469b99e911f6ce750587447b2b4f57bc1a3667d992b91ad3b6dec4e73497d` |
| `hw/top/reference/src/main/scala/deadhorse/top/SocI1Support.scala` | `c26fa884bd3881d30e0d61b3bb752f23513f1fa898ac9aeaf40cc2fdf6007d2c` |
| `build/asic/lower-update/filelist.f` | `f6970cc513b50ff1d020325a3449daabcb0b2ba07e5d4cf6a931acc423c0e1dd` |
| `asic/src/chip_top.sv` (unchanged) | `fe6019f5e105d83fbe2979796fa55e2620c11ef159c12982f5fdb01a863f43e5` |

Before any acceptance RTL/test changes, prior update, pad, generated closure
and consuming-regression receipts below are STALE for this continuation.
TODO: performance-origin arm, lite denial, overlap/rearm, bounds, offered
transaction drain, corruption, abort and warm/main-service resets; then
software-driven chip-core pad RX/TX for all requested native endpoints and
reset controls. Preserve physical `chip_top.sv` and vendor USB changes.
Isolate native generated test outputs; rerun the affected native packages
and consumers. `sim-all` must stay nonzero until every required runnable
case is genuinely covered and passing. Record pre/post input fingerprints,
process/XML counts and remaining unsupported claims.

## CPU-armed update integration checkpoint

The private Ibex ordered-bus target now connects the update sequencer,
native DMA sideband and independent full-bank validator in `soc_top`. The
lower emitted source closure is `build/asic/lower-update/filelist.f`.
Lite and ordinary DMA have no path to this private target. This is a
functional integration checkpoint, not a production or physical sign-off.
All earlier statements below about an unconnected updater are historical.

Software contract (32-bit full-word accesses only):

1. A running, already sealed performance application configures its selected
   native UART RX (endpoints 1, 3 or 5) or general SPI RX (endpoint 7), and
   establishes the intended contents of both SRAM banks. If a prior RX DMA
   write failed, its source byte can remain queued; discard it before arming.
2. At `0x40000504/08/0c/10/14`, write IMEM destination, byte count,
   endpoint, expected CRC and aligned entry, respectively. Destination and
   destination+count must lie inside `0x20000000..0x20004000` (16-KiB IMEM);
   count is 2..16384 and entry plus two bytes must lie in the destination range.
   The CRC is CRC-32/ISO-HDLC over all 16384 IMEM bytes followed by all 16384
   DMEM bytes (`0x20000000..0x20007fff`), increasing address and low byte first. It is not authentication.
3. Write `0x55504454` to `0x40000518`. The ordinary MMIO response is the
   arm acknowledgement; bad key, invalid descriptor, partial accesses and
   writes before boot seal or during an update return bus error. After an
   accepted arm, the CPU is drained and reset-held; no polling by that CPU
   is possible while the update runs. External senders must supply exactly
   the configured number of bytes; an absent or stalled endpoint can wait
   indefinitely, not time out successfully.
4. The controller starts one captured native DMA descriptor only with CPU
   reset asserted, drains it, validates both banks and retains a one-shot
   entry for the ROM. ROM installs `mtvec`, checks this entry before stack
   use, executes `fence.i`, consumes SEAL and jumps without loading flash.
   Corruption, DMA failure or a core-reset interruption leaves the core
   held; a main-service reset is required to recover via flash. A service
   reset during update and reset-edge/CDC safety remain separate obligations.

Status at `0x4000051c`: bits 0 active, 1 update window, 2 failed and
3 staged-valid. This is CPU-private diagnostic state, **not an external
failure notification**; a failed reset-held CPU cannot poll it. Entry read at
`0x40000520` is nonzero only during the staged ROM handoff. No new lite
permission, origin forgery, QSPI DMA mode or authenticated-update claim is
introduced.

Current directed evidence:

* Native pinned environment:
  `python tools/env/run.py run -- make -f sw/boot/asic/Makefile all update-fixture`
  rebuilt the RV32IMC ROM and flash fixture.
* `python tools/env/run.py run -- python tools/sbt.py 'hw/testOnly deadhorse.top.SocIoSpec'`
  passed 5/5; the XML has 5 tests, 0 failures, errors or skips. This
  includes injected lite-bus denial of the arm address and native DMA
  register, plus unauthorized/out-of-range/zero-count/non-RX sideband cases.
* `tools/dev/wafer_shell.ps1 -Performance -Run 'make -C hw/soc sim-update'`
  passed three real-`soc_top` cases using the native UART RX pad, real DMA,
  selected Ibex and pinned PDK functional SRAM: success, corrupted input and
  external core reset during the copy. Success observed 4096 DMA writes,
  2048 readback words, no mismatches, validation before CPU release, token
  consumption, no subsequent flash transaction and staged-entry retirement.
  Each case first verified rejection of an ordinary early IMEM DMA write.
  Failed cases held reset and had no staged token for 1000 further clocks.
* `make -C hw/soc source-check lint lint-chip sim-focused sim-structural
  sim-ibex-flash sim-production-boot` passed before the final testbench-only
  strengthening; the final bench also passed `sim-production-boot`.
  The intermediate trap injection moved to linked `boot_main` at `0x2a4`
  after `mtvec` setup. A direct `tb_soc_native_platform` Verilator run
  passed its bus/DMEM and three UART pad-loopback checks. Verilator 5.046,
  Icarus 13.0; lint uses `-Wno-fatal`, including PDK-model warnings.
* `sim-all` deliberately remains BLOCKED pending the complete update-safety
  and concurrent pad matrix. The full affected native matrix was not rerun
  in this bounded phase; its previous 107/108 failure remains a failure.
  No synthesis, PnR, electrical, CDC/RDC or physical-signoff claim is made.

Selected tested/current SHA-256 values (not a complete transitive receipt):
`soc_update_control.sv` `005daca4d78d741579391e9c73429344ab7c19ea569afbaa6ab5ac0afdabd8e6`;
`soc_ibex_platform.sv` `9ab252f3640c1c03ef3eb93b91d20a982c606b55f303c0da2d86f54f098cc510`;
`soc_native_platform.sv` `d9c296ca717ed55b40b89064c03506952add0e9e27aa95a07e8a2cce4bbde2f5`;
`tb_soc_production_boot.sv` `81ec087bb063b6f54381b3418f78c4b3dc43666f839fe4ee23df25a193c9c831`;
native `Dma.scala` `f62146f57dc9d95b0631af310f677eb3c0644f8b0504094032218a9bd1cf422a`;
`SocIoSpec.scala` `c15d1bd65742a1dfb8f134bbb6d598125a025552202c40fc4dff18f2556bc49a`;
generated `boot_rom.sv` `eaf7144fc890f2dc1f8517733001f6687bf7e0539b87fc489afadc00a1f01abb`;
update fixture image `f0d4309cf4a2c4faa19aa3bba6dd6d34b571da4d0039c2adf1c86f4ad1c6ffea`;
`lower-update/filelist.f` (126 entries) `f6970cc513b50ff1d020325a3449daabcb0b2ba07e5d4cf6a931acc423c0e1dd`.
The original failed native test due to nested Scala test registration was
corrected; it is not the final result. The first update fixture exposed
an unpopped byte after the intentionally failed early DMA; the fixture now
flushes that real native FIFO before beginning the separately validated copy.

## Historical checkpoints (superseded where inconsistent with above)

2026-11-23 authority resolution: the user selected performance software
arming before reset, via a bounded private MMIO descriptor. Native DMA
ordinary owner/origin checks must remain unchanged; only an explicit
controller-authorized update start may use the captured descriptor.
All DMA, emission, SoC, boot and integrated-update evidence is STALE before
edits; rerun affected tests and record tested/current inputs.

2026-11-23 update-integration continuation: existing update-sequencer,
validator, production-top boot and downstream regression evidence is STALE
before any integration edits. The required consumer witness is a real
reset-held native-DMA staged update, independent readback and ROM handoff,
including invalid, early-write and reset cases. CRC remains corruption
detection rather than authentication; ordinary protected-lite-memory access
and native ownership checks must not be broadened.

No RTL, firmware, or test source was changed in this continuation. The
proposed integration still needs an explicit authority/transport contract:
the only native DMA register owner is performance origin, its start and
descriptor inputs come from those registers, and quiescence rejects starts.
The performance CPU is reset-held during the window; lite uses a different
origin and its current bootstrap supplies no update command. Passing lite
origin directly to DMA would be denied; presenting it as performance origin
without a narrowly authorized controller would bypass the owner check.
Additionally the ROM sets a DMEM stack and enters the flash loader immediately,
so a validated staged handoff must be consumed before either can write DMEM.
Do not treat the standalone validator's CRC as authorization or authentication.

2026-11-23 resumed implementation: the requested reset-held update and pad
matrix remain incomplete. Before modifying update RTL, all existing
update/sequencer and consuming integration evidence is STALE. Requirement:
independently read back both complete 4-KiB banks after DMA drains, reject a
misaligned or out-of-IMEM entry, reject read errors or CRC mismatch, and
never discard an already offered or accepted validation read on abort.
The readback CRC is corruption detection, not authentication.

Current partial addition: `soc_staged_validator.sv` is a **standalone**
readback primitive and is not in `soc_top` or its production source manifest.
It reads all 2048 words of the two SRAM banks, computes CRC-32/ISO-HDLC over
their 8192 bytes and checks the supplied entry is aligned and in IMEM. It
does not validate the versioned image header, authorize a DMA producer, or
perform a retained ROM handoff. Its request stays asserted through a stalled
abort until the read response is consumed.

`wafer_shell.ps1 -Performance -Run 'make -C hw/soc sim-focused'` passed with
Icarus 13.0. The independent bus fixture exercised valid/invalid CRC, entry,
read error and abort under backpressure; the separate PDK SRAM fixture
checked both complete banks and separately corrupted each bank. Verilator
5.046 standalone lint passed with an unused-entry-bits warning. These are
component tests, not integrated reset-held DMA updates or pad traffic.
Post-run SHA-256: validator
`c107672912d0718c85e3742d2f2753caa28986365c48260db197aa51973a5951`;
bus fixture `ad88e5112a306b8f29c0c3d8a42524f2f9911410fa985c9194b0088952466be3`;
PDK fixture `7985327360184b26ad86c4998b4f5bbfd2cad80e4471df95c6cdeb853d6db025`;
Makefile `1fca3cf396d5ecb49af4d5ab76eaf2b362c154aec38e84c7879ec39fa19353c4`.
These selected post-run hashes are not a complete pre/post input receipt.
The current `make -C hw/soc source-check lint lint-chip sim-all` rerun
completed the available focused, structural, intermediate boot and real-top
entry-retirement cases, then exited nonzero at the deliberate `sim-all`
blocker. It does not exercise a production updater or the full pad matrix.

The production boot fixture now requires Ibex RVFI to retire the linked
application's first instruction (`c.nop`, PC `0x20000000`) without a trap.
`tools/dev/wafer_shell.ps1 -Performance -Run 'make -C hw/soc
sim-production-boot'` passed both cold boot and reboot after main-service
reset, including reset during accepted XIP, using the current bench SHA-256
`40ae173beaf86a9a00920f9aaf5c44687c6bbaa3ff868f1a818c178be759e546`.
This is a one-instruction retirement witness, not a functional application,
full pad traffic, update, or physical sign-off. The earlier `sim-all` run
below used the previous bench. A subsequent `make -C hw/soc sim-all` rerun
passed all the same available directed tests with the strengthened bench,
then exited nonzero at the deliberate qualification blocker.

2026-11-23 current integration rerun: under
`tools/dev/wafer_shell.ps1 -Performance -Run`, the command
`make -C hw/soc source-check lint lint-chip sim-all` completed source
presence, Verilator lint/elaboration and all currently wired directed
simulations, then exited nonzero at the deliberate `sim-all` qualification
blocker. The focused SRAM, boot-control and isolated update-sequencer tests,
the real-top lite bootstrap, the intermediate Ibex A/B/golden, bounds,
all-bad, trap and reset/re-handoff tests, and the real-top cold boot and
main-service re-handoff tests passed. A separate real-top run also injected a
service reset during an accepted XIP transaction and reached the next validated
IMEM fetch. Those earlier checks did not demonstrate application retirement, integrated
executable updates, full pad RX/TX, CDC/RDC, physical reset or timing.
Verilator was 5.046; Icarus was 13.0; the PDK functional SRAM model was used.
`-Wno-fatal` allows lint warnings, including PDK model warnings.

The production testbench SHA-256 for that earlier integration run was
`033a71bb2eb956ab7f99e3d326bd58e12dfe38a205e4f139bbb0151b8b708792`;
the packed flash fixture is
`e3be792a54ac88c78d48a6ca17cf74e7a818d1f66c93484b2d6590efcf0699f0`;
the untouched physical `chip_top.sv` is
`fe6019f5e105d83fbe2979796fa55e2620c11ef159c12982f5fdb01a863f43e5`.
These selected post-run hashes are not a complete pre/post transitive receipt.
The affected native DMA/QSPI/recovery/top package run remains in progress;
do not treat earlier package results as current until its outcome is recorded.
The in-progress run has already reported a failure in
`SocXipMemorySpec` test `restart waits for both native fetch and MMIO; neither
orphan is returned`: `java.nio.file.AccessDeniedException` while deleting
`build/t30/memory-simulation/workdir-verilator/verilated-sources/VsvsimTestbench__Syms__Slow.cpp`.
This is a workspace/simulator preparation failure, not an RTL counterexample;
the test is nevertheless FAIL, not PASS. Both a separate native `id` command
and wafer shell reported uid/gid 0; the file and containing directory also
appeared owned by uid/gid 0. The cause of the denial is not established.
After the active suite finishes, investigate safely and rerun in an isolated
generated workspace; do not delete or change sources belonging to another
workflow.

The completed native run (`hw/testOnly deadhorse.dma.* deadhorse.qspi.*
deadhorse.i2c_recovery_loader.* deadhorse.top.*`) exited 1: sbt reports
32 suites, 108 tests, 107 passed, one failed, no aborted/cancelled/ignored/
pending. The 32 fresh XMLs report 108 tests, one failure, zero errors/skips.
The sole failure is the `SocXipMemorySpec` generated-file deletion denial
described above. A focused isolated-workspace rerun is required; changing the
test-output directory selection marks this suite's old evidence stale.

The focused rerun has now passed in a new generated directory, without
deleting the shared workspace. From the native root:
`python tools/env/run.py run -- env DEADHORSE_XIP_TEST_OUTPUT=build/t30/memory-simulation-isolated-20261123a python tools/sbt.py 'hw/testOnly deadhorse.top.SocXipMemorySpec'`
exited 0; sbt and its XML report one suite, nine tests, no failures/errors or
skips. The test-source SHA-256 after adding this output-directory override is
`0ac1685991d4f1e1a76265b1ca73046ed8e31bb050d0a59d0f29f495c34512ff`.
The original denial's cause is still unknown, and this targeted pass does not
convert the earlier full-matrix failure into a full-matrix pass. The affected
full package matrix must be rerun on frozen current inputs.

2026-11-23 continuation: production DMA quiesce/update and main-service QSPI
re-handoff are under implementation. Evidence before this continuation is
STALE for changed native DMA/QSPI, emitted lower subsystem and consumers.
Requirement: stop new DMA starts, complete already-offered whole items without
withdrawing transactions, drain both DMA ports and CPU service, hold reset for
executable writes, independently validate the staged image, and never release
or execute invalid content. On a main-service reset, keep Ibex reset asserted
until native lite safely transfers QSPI ownership again. CDC and reset-edge
behavior require dedicated tests. No production release is authorized by the
intermediate-platform boot tests.

Current partial checkpoint: DMA has an optional ASIC quiesce input. It rejects
new starts and requests the native whole-item abort, without withdrawing an
offered transaction. `dmaDrained` additionally requires main-fabric and nested
serial isolation to clear. If an endpoint never accepts an already-started
item, drain intentionally waits; it is not timeout-success. A targeted native
DMA/ASIC I/O run passed 10 tests, including a stalled memory offer.

Native lite firmware now monitors lite-only AON status at `0x40000310` (bit 0
main ready, bit 1 performance owns QSPI), wakes after loss of ownership, and
performs the existing owner-protected keyed handoff again. The QSPI endpoint's
access policy is unchanged. Ibex reset release now requires native PERF release,
QSPI performance ownership, and an observed DMA drain. DMA is quiesced until
the ROM's SEAL; DMA IMEM writes remain denied permanently because no staged
update implementation is connected. `make -C hw/soc sim-production-boot`
passed real `soc_top` cold flash boot and main-service-reset re-handoff,
ending at the first validated IMEM fetch. `make -C hw/soc source-check lint
lint-chip sim-structural sim-ibex-flash` also passed. All use the actual pinned
GF180 functional models, Verilator 5.046 and an accelerated AON clock.
The testbench initializes two-state model reset/CEN transitions before the first
clock; this is not physical reset, SRAM timing, CDC or pad-cell evidence.

`soc_exec_update`'s initial/finish/abort drain previously stopped SRAM admission
before offered work could complete, which could deadlock. SRAM remains open
during drains now; a focused sequencer test passes. The sequencer is still
unconnected: no trusted updater can configure native performance-owned DMA
while Ibex is reset-held, no independent staged-image validator/handoff is
connected, and reset/abort and update pad witnesses are absent. `sim-all`
remains intentionally BLOCKED and production readiness is not claimed.

Current generated lower manifest:
`build/asic/lower-bootstrap-flat/filelist.f`, 126 entries, SHA-256
`f6970cc513b50ff1d020325a3449daabcb0b2ba07e5d4cf6a931acc423c0e1dd`.
Current selected hashes: `soc_top.sv`
`a473a1b332ec061885eb2da9f776c484ebc7c48b07db2e6baabeb931bc6e42f7`;
`soc_ibex_platform.sv`
`103933ac432bb747722ff1067282a7cc7b298a89b03208a63370581056fe8f14`;
`lite_boot.bin`
`e560d418fe383dd5894ae53e29e1ccd49ff42036541b7da6f1624c3414153023`.
These are not a complete transitive input receipt. A full native DMA/QSPI/
recovery/top regression is in progress; its results must not be presumed.

## Historical pre-continuation checkpoint (STALE)

2026-11-23 ROM trap-vector correction: `_start` remains at 0x80, while
`boot_trap` is now at the Ibex-required 256-byte-aligned base 0x100, enforced
by the linker. The native pinned environment rebuilt the ROM with
`python tools/env/run.py run -- make -f sw/boot/asic/Makefile all`
from the native MCU root. The wafer-shell environment lacks
`riscv64-unknown-elf-gcc` and cannot build it.

`make -C hw/soc sim-ibex-flash` in `wafer_shell.ps1 -Performance -Run` passed
six selected-Ibex intermediate-platform fixtures: slot A, corrupt A to B,
corrupt A and erased B to golden, all erased slots failing closed, and an
injected illegal ROM instruction reaching 0x100 and writing FAIL. The sixth
case uses a correctly re-CRC'd 4097-byte IMEM-size header in A and checks
fallback to B without sampling A payload bytes; zlib independently gives
header CRC 0xfc7b1f5a. The normal
cases check actual GF180 model IMEM/DMEM bytes and 16 bytes of DMEM zero-fill;
they stop on the first application fetch. They do not prove application
execution, real-board flash, every possible oversized header, recovery, update, or all pad
traffic. At this historical checkpoint the production top was held in reset. In Verilator's two-state
model the bench explicitly asserts the Ibex reset net before any clock edge
and pulses PDK CEN before the first AON edge; neither establishes physical
power-up or reset-release behavior. Without that modeled reset assertion the
CSR privilege state initialized to zero and `csrw mtvec` trapped at 0x8c;
with assertion it initializes to machine mode and retires without trapping.
The injected-fault case substitutes one ROM fetch word solely in the bench.

The test command requires the previously built 72-byte integer linker image;
`source-check` checks presence, not freshness. Tested/current hashes at this
checkpoint: `rom_start.S` aa2b3cef3c693bf7ad3d05097c8359f786ccd74bde288beefd52bf4b34508259;
`rom.ld` d1edbd58bc7d6553a60269551db443c3997f6b0519f295007f454bf9e6c86b7c;
generated `boot_rom.sv` f4434756c3f7711141cc3df49a43897b7b127b42a0237c7576841443c7df631c;
fixture image e3be792a54ac88c78d48a6ca17cf74e7a818d1f66c93484b2d6590efcf0699f0;
bench 289ca0f202b0335f695ca18feeB027cb5595ef3b18a2620ab81ac0202f37f2f4.
These hashes are not a complete transitive freshness receipt.

## Historical structural integration checkpoint (STALE)

The legacy `hw/soc/src/soc_top.sv` and `asic/src/chip_core.sv` have now been
replaced. The new hierarchy is `chip_top.i_chip_core.u_soc.u_ibex_platform`,
containing the selected existing Ibex and `u_platform.u_native` emitted
native subsystem. `u_platform.u_memory.{u_imem,u_dmem}.lane[0-3]` and
`u_platform.u_retained.u_retained.lane[0-3]` are the twelve SRAM instances.
These are source/elaboration paths, **not** verified post-synthesis names.

The top **permanently holds Ibex reset** and blocks DMA IMEM writes while
production boot/reset/update is unfinished. The native lite and peripherals
are present; it is not a functional MCU release. In particular a main-service
reset returns QSPI ownership to lite while the one-shot lite bootstrap may
already be asleep, and the DMA lacks admission-stop/drained integration.
Do not run synthesis or rely on placement/PDN, clock or GDS sign-off.
Constant reset may let a synthesizer optimize away required hardware.

Compile evidence from workspace root in `wafer_shell.ps1 -Performance -Run`:

* `make -C hw/soc source-check lint`: **PASS**, Verilator 5.046,
  `-Wno-fatal`, pinned actual PDK SRAM simulation model. Model timing/latch
  warnings present; this is elaboration only.
* The command now exposed verbatim by `make -C hw/soc lint-chip`:
  **PASS**, Verilator 5.046, 182 elaborated modules, with the same model
  warnings. Pad declarations are blackboxes; not pad traffic or sign-off.
* `make -C hw/soc sim-all`: **BLOCKED** deliberately after available focused
  tests; production-top Ibex release, update and full pad regressions remain
  unqualified. After the ROM change, split SRAM, boot control, structural
  lite bootstrap and all six intermediate Ibex fixtures passed before the
  intentional nonzero `BLOCKED` exit.
* The command now exposed by `make -C hw/soc sim-structural` passed using the
  real top, retained PDK model and native loader/lite: verified the 14 firmware
  words, one lite start, QSPI owner 1, native release and held Ibex. AON is
  accelerated to 500 kHz. In the two-state simulator the bench pulses model
  CEN inputs before the first AON edge to establish the PDK model's required
  inactive transition; no preparatory read is performed. This is not evidence
  of physical CEN initialization, Ibex execution or flash boot.
* Verilator `--json-only` on the chip-top compiler closure produced exactly
  the twelve source hierarchy lane paths listed above. Post-synthesis names,
  placement, power connectivity, and preservation of reset-held logic remain
  unverified.
* Top package prior session 431: 26 suites, 83 tests, 0 failures, errors or
  skips. Historical baseline, stale after the native loader edit.
  Session 498 subsequently completed:
  `python tools/env/run.py run -- python tools/sbt.py 'hw/testOnly deadhorse.i2c_recovery_loader.* deadhorse.top.*'`
  from the native root, exit 0. Both the sbt summary and 28 matching XML
  files report 28 suites, 91 tests, zero failures, errors or skipped tests.
  The changed native sources were not edited during this run. Current hashes:
  `RecoveryLoader.scala` c742a535645e41f919ef62e3030216709bbd3722179fb954b07092d6dfc578cf;
  `SocI1Peripherals.scala` f365ee0fcceeADCff2e70186b44c1ea6835bdb5c44c1332187f974901ec78c62;
  `SocI1Support.scala` b7d6f8a9ad78bed410d26435e7caf834852e4194b8bc61ff9ceb017df05c7332.
  Complete transitive pre-run source hashes and other affected package
  matrices are still required.

The production-oriented binding in `asic/librelane/config.yaml` now matches
the current generated manifest by set: lower 125/125 and Ibex 17/17 with zero
missing or extra files. Future emission may invalidate the globs or ordering;
no tool has qualified LibreLane glob resolution or physical instance names.
`hw/deadhorse_mcu_soc.core` deliberately has no legacy target rather than silently
building the wrong RTL. `soc_top.f` is the Verilator compiler manifest; it
includes simulation-only ICG and PDK functional SRAM models, not ASIC sources.

Historical key SHA-256 values:

| File | SHA-256 |
|---|---|
| `hw/soc/src/soc_top.sv` | `5f9d731ffa8379657d29cf564813432b3b98628dbb8e5d5de14b4ab2e8172fa3` |
| `asic/src/chip_core.sv` | `e075d91cf93162567660dfdb22df4c0ffa5af42bebad36f6e262cf7d45f8f38e` |
| `hw/soc/src/soc_top.f` | `d623152eea57e3342ee17af96f94ce53a0a71119da4963325bd5a645145ab389` |
| `hw/soc/src/soc_ibex_platform.sv` | `514cbb2fb9be45f19243bbdcbdf306bd7d08781f4e2f33ce1ec5c17429488afb` |
| `build/asic/boot_rom.sv` | `f4434756c3f7711141cc3df49a43897b7b127b42a0237c7576841443c7df631c` |
| `asic/src/chip_top.sv` (unchanged) | `fe6019f5e105d83fbe2979796fa55e2620c11ef159c12982f5fdb01a863f43e5` |
| Native emitted ordered content closure | `a602f91fc23a371e95756a1936798eb6be04b54651553fe5146c7d56b72de33d` |

These are output/current file hashes, not a complete pre-run captured
transitive-input freshness receipt. Earlier descriptions below are historical
where they say the former top still exists.

2026-11-23 SRAM timing repair: the original split-memory loss and a separate
retained-loader revocation bug have been reproduced and corrected in focused
tests below. Full SoC integration, physical timing, complete affected package
regressions and real peripheral-pad witnesses remain **OPEN**.

2026-11-23 continuation: the earlier subsystem emissions, lint and native
`SocI1Spec`/`SocI1UsbSpec` results below are **STALE** after the retained
socket, split-DMA-range and GPIO changes. Re-emit and rerun affected tests
and consumers with recorded input hashes before treating them as current.

The approved integration uses the existing integer-only generated Ibex and a
separately emitted native lower subsystem. Previous whole-SoC, package, boot,
and ASIC test results are historical, not evidence for this new composition.
They must be rerun against the final ordered compiler inputs and tool versions.

## Requirements and outstanding work

- Emit the real 8 MHz `SocI1Peripherals` with real USB, without a second CPU.
- Replace native retained storage with a reproducible physical SRAM boundary;
  preserve recovery loader protection and retention across ordinary resets.
- Supply split 4 KiB instruction and 4 KiB data banks, ordered bus responses,
  DMA access, and a quiesced, reset-held executable-update protocol.
- Implement trusted lite-first boot, RV32IMC ROM and bounded CRC32 A/B/golden
  images; keep the existing I2C recovery path. CRC is not authentication.
- Integrate dedicated native peripheral pads and independently exercise RX/TX,
  resets, concurrent traffic, boot, memory masks, errors and update aborts.
- Run all affected native package and consuming integration matrices on frozen
  inputs; record commands, tools, complete counts and tested/current hashes.

2026-11-23 structural replacement in progress: `soc_top` and `chip_core`
are being replaced. The new top **holds Ibex in reset**, disallows DMA IMEM
writes and does not implement the update/restart protocol. All legacy top,
chip-core, SoC, pad, firmware, physical and configuration results are STALE.
Requirement: compile the real selected Ibex, native peripherals and twelve
macro hierarchy; then validate autonomous boot and safe update before release.

These are TODOs, not claims of implementation. No prior result is current
evidence for the proposed composition until its exact inputs have been tested.
USB electrical qualification, CDC/RDC, physical timing and sign-off remain
separate obligations.

## Partial implementation and current evidence

The standalone 8 MHz/real-USB emitter, optional native retained-memory socket,
split DMA range, dedicated GPIO selection, host-side image packer, proposed
image ABI and application linker exist. The emitter selects the external
socket; the native reference configuration continues to use its original
internal memory. Separate split SRAM and update sequencer blocks have focused
tests but are not integrated. The packer and linker are not wired to a ROM or
CPU. The current SoC and chip-core files are still the old implementation;
none of the new memory, update or pad integration is present. The image format
has not been validated by a ROM consumer.

The update sequencer's write window holds the CPU in reset. This does **not**
provide the trusted Ibex ROM with permission to copy a boot image into IMEM;
a separately controlled boot authority and the later reset-held update protocol
must be composed and verified without allowing unsafe application writes.

### Focused SRAM model check

The four-lane bank was tested with both the local functional model and the
pinned GF180 `gf180mcu_ocd_ip_sram__sram1024x8m8wm1.v` simulation model using
Icarus. The current bench checks a **nonzero first write**, every byte mask,
both edge addresses and a disabled write: both models passed. A first version
of this strengthened bench failed with the PDK model: initial `CEN` settled at
time zero without an observable inactive-to-active transition, the model warned
that it was not operational, and the first write was lost. The bench now
drives an explicit inactive transition after model initialization before
admitting the first write. This is a simulation-model startup prerequisite,
not proof that the eventual SoC reset/clock sequencing is safe. Integration
must explicitly verify that all SRAMs are disabled before first access.
The original bench's initial zero write was insufficient to detect this loss.

Separately, Verilator 5.046 lint/elaboration of `soc_split_sram` against the
pinned GF180 `__blackbox_pp.v`, with `USE_POWER_PINS`, passed. This checks only
the two unintegrated 4-lane bank interfaces, not the twelve-instance SoC,
placement, power delivery, timing or physical sign-off. The three standalone
SV blocks and focused benches remain independent of the current old SoC.

**Historical failure and repair:** the original split-SRAM bench failed against
the pinned GF180 functional model (`bad i response 00000000 0` at 96 ns):
combinational `accepted` disabled the macro immediately after grant, before the
vendor model's delayed clock sample. The current controller captures the
request at grant, launches macro enable on the falling edge, samples the macro
on the next rising edge and holds control through the next falling edge. The
response is now one cycle later than the old implementation.

The expanded 8 MHz test passes with the unmodified GF180 functional model and
local model: all 16 masks in each bank, CPU/DMA writes, changing input payload
after grant, ownership scoreboard, simultaneous requests, illegal accesses,
admission stop/drain, reset cancellation and retention. Powered-blackbox lint
passes. Icarus `-gspecify` could not elaborate the PDK model's 1-to-8 parallel
specify paths; the successful Icarus functional run had specify disabled.
Consequently this is not a timing-check or STA pass. The falling-to-rising
and rising-to-falling paths must be constrained and verified in the final SoC.

The old external retained controller plus a falling-edge physical adapter was
also tested against the PDK model. Revoking the loader grant after that falling
edge corrupted protected storage (`aaaa5555` instead of `13579bdf`). The
current native controller first accepts and registers a permitted request,
then drives the adapter in a separate issue cycle. The same test now passes
against the emitted native controller and PDK functional model, including
revocation and retention. Its Verilator fixture makes one initial read-only
access to establish the PDK model's CEN transition in two-state simulation;
that initial uninitialized read is not checked as data. This is not integrated
boot or physical reset/timing qualification.

Exact commands from the workspace root, executed inside
`tools/dev/wafer_shell.ps1 -Performance -Run`:

```
iverilog -g2012 -s tb_soc_sram_bank -o hw/soc/test/sim_build_bank/pdk_bank.vvp hw/soc/src/soc_sram_bank.sv hw/soc/test/tb_soc_sram_bank.sv asic/gf180mcu/ciel/gf180mcu/versions/792ef67037d74c8c51811eab3ce23cf793491296/gf180mcuD/libs.ref/gf180mcu_ocd_ip_sram/verilog/gf180mcu_ocd_ip_sram__sram1024x8m8wm1.v && vvp hw/soc/test/sim_build_bank/pdk_bank.vvp
iverilog -g2012 -s tb_soc_split_sram -o hw/soc/test/sim_build_split/pdk_split.vvp hw/soc/src/soc_sram_bank.sv hw/soc/src/soc_split_sram.sv hw/soc/test/tb_soc_split_sram.sv asic/gf180mcu/ciel/gf180mcu/versions/792ef67037d74c8c51811eab3ce23cf793491296/gf180mcuD/libs.ref/gf180mcu_ocd_ip_sram/verilog/gf180mcu_ocd_ip_sram__sram1024x8m8wm1.v && vvp hw/soc/test/sim_build_split/pdk_split.vvp
verilator --lint-only --timing -DUSE_POWER_PINS --top-module soc_split_sram hw/soc/src/soc_sram_bank.sv hw/soc/src/soc_split_sram.sv asic/gf180mcu/ciel/gf180mcu/versions/792ef67037d74c8c51811eab3ce23cf793491296/gf180mcuD/libs.ref/gf180mcu_ocd_ip_sram/verilog/gf180mcu_ocd_ip_sram__sram1024x8m8wm1__blackbox_pp.v
```

For the original inputs these commands returned PASS, FAIL, PASS; the second
command now passes on the retimed inputs. Icarus reports PDK typ-expression
warnings; the split run additionally reports constant-select sensitivity
warnings.

Historical SHA-256 snapshots for the initial focused checks:

| File | SHA-256 |
| --- | --- |
| `hw/soc/src/soc_sram_bank.sv` | `83d745b448c5cf9468ddaa07132d4117239bd778c0b9823e892f681203ea6d43` |
| `hw/soc/src/soc_split_sram.sv` | `9c5258505707afadef36910ee4d8b395d7af70129d9008d479d49192f4cf489a` |
| `hw/soc/src/soc_exec_update.sv` | `b5e3eb1871e58d1f82943ea0821486ed07bb30797adf62fadbd342cbcf46c20f` |
| `hw/soc/test/tb_soc_sram_bank.sv` | `9751e9335c9ca60db23d9b9c7eb7d23576af7c13f221608dc18179411a409b5c` |
| `hw/soc/test/soc_sram_1024x8_sim.sv` | `73a0b65696473d0b14814b7d2ab9d3be7bc0e6fc6695d55a8993a13a723e790c` |

### Current native focused regression and emission

From `hw/ip/deadhorse_mcu`, using the pinned image and tools described below:

```
python tools/env/run.py run -- python tools/sbt.py 'hw/testOnly deadhorse.top.SocRetainedSocketSpec deadhorse.top.SocI1SupportSpec deadhorse.top.SocSplitDmaRangeSpec deadhorse.top.SocIoSpec deadhorse.top.SocDmaSpec deadhorse.top.SocI1Spec deadhorse.top.SocI1UsbSpec' 'hw/runMain deadhorse.top.EmitI1Peripherals build/asic/lower-final'
python tools/env/run.py run -- sh -ec 'cd build/asic/lower-final; verilator --lint-only --timing --top-module SocI1Peripherals -f filelist.f'
```

Both exited 0. XML counts in that order were 1, 2, 1, 3, 2, 8, 1: total
18 passed, zero failures, errors or skips. Emission produced seven BusFabric
index-width warnings and an unprocessed USB annotation warning. Lint is for
the lower subsystem alone; these are neither a full native package matrix nor
the new physical integration.

The final emitted manifest has 125 unique, resolved entries. Its SHA-256 is
`80383ebd72182f8477a5c4828001fe8c3c616d674a9c086d53cafddcbcf82198`;
`SocI1Peripherals.sv` is
`ca87b8e0336efa94c42fa5b22d35552d9b63f6b0252d9894346bdcc5420e4331`.
To fingerprint file **contents**, form UTF-8 lines in manifest order as
`<relative-name><space><lowercase SHA-256><LF>`; the hash of those lines is
`dfc55226e0d0abe5c49c9f485a8debd6cb9e95bf693c0638f4881d1416fc1a30`.
Its top is `SocI1Peripherals`; its `retainedSram_*` socket is synchronous to
`pins_aonClock`, `mainClock` is 8 MHz, and `pins_usbClock` is 48 MHz. Port
names and widths are in the generated top; an actual pad mapping is not yet
implemented. Current native sources: `SocI1Peripherals.scala`
`4f7a49e0dd467aee4e8f9ae7c82eef4ec48db81c255696ce11fbcb84c94c643f`,
`SocI1Support.scala`
`853556a3f6ca9a745adb4c234812b2634cec251309634b4a56dbfd0fe2d41ee1`,
and `EmitI1Peripherals.scala`
`d0a7c7c6462b0e080c04f6e53caad987f92598374c8a7498c55fad266d51c280`.
The complete transitive inputs were not snapshotted before this run, so these
post-run values are not a complete tested-versus-current freshness receipt.

Commands below were run from the nested IP root with the immutable pinned
image `sha256:f209baac12820b20fb036bb77e0078060b6ecc31e142f47d596aaa020502f4df`.
The image contains Python 3.12.3, Java 21.0.13, sbt 1.12.4, firtool 1.160.0,
Verilator 5.055 devel rev v5.054-260-gb9f22851c, and GCC 13.2.0.

| Check | Result and limit |
| --- | --- |
| `python tools/env/run.py run -- python tools/sbt.py 'hw/runMain deadhorse.top.EmitI1Peripherals build/asic/lower'` | exit 0; seven BusFabric index-width elaboration warnings and a USB blackbox annotation warning. |
| Same command to `build/asic/lower-repeat` | exit 0; all 139 resulting files byte-identical across output directories. |
| `python tools/env/run.py run -- python tools/sbt.py 'hw/runMain deadhorse.top.EmitI1Peripherals build/asic'` | exit 1 as required by this negative test: output overlaps the selected CPU. |
| `python tools/env/run.py run -- sh -c 'cd build/asic/lower; verilator --lint-only --timing --top-module SocI1Peripherals -f filelist.f'` | exit 0; standalone lower subsystem only. Manifest has 126 entries, no missing or duplicate paths. |
| `python tools/env/run.py run -- python tools/sbt.py 'hw/testOnly deadhorse.top.SocI1Spec deadhorse.top.SocI1UsbSpec'` | exit 0; Scala XML 8+1 tests, 0 failures/errors/skips. Existing native test composition, not the new ASIC. |
| `python tools/env/run.py run -- python -m unittest discover -s sw/boot -p test_image.py -v` | exit 0; 8 tests, no failures or skips; no XML generated. |
| `python tools/env/run.py run -- sh -c 'mkdir -p build/asic/integer-link; riscv64-unknown-elf-gcc -march=rv32imc -mabi=ilp32 -nostdlib -Wl,--no-relax -Wl,-T,sw/boot/application-rv32imc.ld dv/soc/integer_link_fixture.S -o build/asic/integer-link/fixture.elf; riscv64-unknown-elf-readelf -h -S build/asic/integer-link/fixture.elf'` | exit 0; 4-byte `.text` at `0x20000000`, 4-byte `.data` at `0x20001000`, 16-byte `.bss`; soft-float/RVC. Linker fixture only, not CPU execution. |
| `python tools/env/run.py run -- sh -ec 'riscv64-unknown-elf-objcopy -O binary --only-section=.text build/asic/integer-link/fixture.elf build/asic/integer-link/imem.bin; riscv64-unknown-elf-objcopy -O binary --only-section=.data build/asic/integer-link/fixture.elf build/asic/integer-link/dmem.bin; python sw/boot/image.py pack --imem build/asic/integer-link/imem.bin --dmem build/asic/integer-link/dmem.bin --entry 0x20000000 --imem-size 4 --dmem-size 20 --flash-capacity 0x40000 --output build/asic/integer-link/image.bin; python sw/boot/image.py inspect build/asic/integer-link/image.bin'` | exit 0; 72-byte image, entry `0x20000000`. No firmware execution. |

Important SHA-256 values, also current at handoff:

| Input/artifact | SHA-256 |
| --- | --- |
| `build/asic/asic/ibex_top.sv` | `681d620954b027ecbe249094a7df6f483459aa62629843146245246a157da9cb` |
| `hw/top/reference/src/main/scala/deadhorse/top/SocI1Peripherals.scala` (before and after native tests) | `8df62b82fb03d4b7550077c05238e124fe883c33134cad4396bf13432c404e0f` |
| `hw/top/reference/src/main/scala/deadhorse/top/EmitI1Peripherals.scala` | `eb77acbbc6af4a2b55464337953426f8b32578ed655b549f5e53878b83b0dbf7` |
| `build/asic/lower/filelist.f` | `87ec7a3d974d34f6cff1873c4cf432fd774cce0ac74196e3364c4b74e746519d` |
| `build/asic/lower/SocI1Peripherals.sv` | `421defe7cd402e037524b7ebb16101411d4fdb17638a399babbb2da65723bde5` |
| `sw/boot/image.py` | `a37a3dc8bab685392ff2cb486df2668995216b098f52be77b7aeafdc103672f6` |
| `sw/boot/test_image.py` | `ff5addaa4fc61f5e162022002760a37bb5d8a8624bc4737d277afbf8ea6b976e` |
| `sw/boot/application-rv32imc.ld` | `3152de69bf122f3fc21195566bd4c2ebf42fe6eb283546bb9a26a52962c87462` |
| `dv/soc/integer_link_fixture.S` | `7de7cd1e492d7c4384889bcf57b77c1da51202742b77bceaced2885e7cc426da` |
| `build/sbt/hw/test-reports/TEST-deadhorse.top.SocI1Spec.xml` | `9520a9db6d5805a61e2ff3906f67f2c137f058932933d2ed437ebebb828d43c9` |
| `build/sbt/hw/test-reports/TEST-deadhorse.top.SocI1UsbSpec.xml` | `3ad961162872c35e04de1e577d075806047913676bdb2ad0b133983ddd3d3265` |

The complete transitive input snapshot was not captured before these focused
runs; the table is not a full freshness receipt. Full package matrices,
consuming SoC/ASIC tests, formal, physical macro elaboration and pin-level
boot/RX/TX witnesses were not run. No synthesis or PnR was attempted.

The immediate blocker to functional handoff is unfinished implementation:
retained SRAM macro boundary and lite ROM/start ownership, split-bank
arbitration and executable-update reset/drain, the trusted firmware/ROM
consumer, and actual SoC/pad composition. In addition, the native tracker
lists T32/T33, prerequisites of its T35/T36 briefs, as uncompleted; their
debug/clock-reset scope cannot be treated as already qualified for this
different approved ASIC composition.

### Retimed focused evidence (not system qualification)

2026-11-23: native subsystem/SRAM/pad composition is being implemented.
Prior isolated component passes are not evidence of this new integration;
elaboration, reset and real pad-traffic results are STALE until rerun.
The first native-platform UART loopback passed, then its bench was extended
with the new ordered Ibex bus adapter; that pass is historical until rerun.
The native top package subsequently passed 83 tests in 26 suites, with no
failures, errors or skips; this is a baseline that becomes STALE before any
following native Chisel edits.

The current composed platform test passed native pad-loopback on all three
UARTs, external LocalBus-driven DMEM read/write and one core-only reset/drain
case (Verilator 5.046 with the pinned GF180 functional SRAM model). It used
the native lower subsystem and the new ordered CPU-bus adapter, not Ibex
instruction execution. The initial uninitialized DMEM read and model CEN
warning have the same qualification as the retained test below.

The selected Ibex hierarchy plus this platform also passed Verilator
elaboration with the local simulation ICG model and GF180 functional SRAM
model (`-Wno-fatal`; vendor model warnings present). The first attempt omitted
the simulation ICG model and failed to resolve `gf180mcu_fd_sc_mcu7t5v0__icgtp_1`;
adding `asic/cocotb/chip_core_sim_cells.sv` fixed the elaboration dependency.
Neither test is a boot, physical-top or full-SoC acceptance result.

| Composed-platform tested input | SHA-256 |
|---|---|
| `hw/soc/src/soc_native_platform.sv` | `ba0ad0c675919537046d3e13bfee7cbcd5a34a252d331a9c481bb226fbba1ea0` |
| `hw/soc/src/soc_ibex_interconnect.sv` | `16d371ca104ad8aa377c6ada50b8bd2ceb6e9d060afde70beea19c5e407ef7ce` |
| `hw/soc/src/soc_ibex_platform.sv` | `c4a3aca0379f7edf9fb49d2f18f340aa1f907c093811d33a529124e0944c1690` |
| `hw/soc/test/tb_soc_native_platform.sv` | `898bdf6d558e815a492de9a8af1956cbc78024dc670a458887df62f2dc9360e2` |

```
# From /workspace in tools/dev/wafer_shell.ps1 -Performance -Run:
verilator --lint-only --timing -Wno-fatal --top-module soc_ibex_platform -F hw/ip/deadhorse_mcu/build/asic/asic/filelist.f -F hw/ip/deadhorse_mcu/build/asic/lower-retimed/filelist.f asic/cocotb/chip_core_sim_cells.sv asic/src/soc_pad_adapter.sv hw/soc/src/soc_sram_bank.sv hw/soc/src/soc_split_sram.sv hw/soc/src/soc_retained_sram.sv hw/soc/src/soc_native_platform.sv hw/soc/src/soc_ibex_interconnect.sv hw/soc/src/soc_ibex_platform.sv asic/gf180mcu/ciel/gf180mcu/versions/792ef67037d74c8c51811eab3ce23cf793491296/gf180mcuD/libs.ref/gf180mcu_ocd_ip_sram/verilog/gf180mcu_ocd_ip_sram__sram1024x8m8wm1.v
# Test uses the same native manifest and component files, tb_soc_native_platform
# as top, and omits the Ibex manifest because its CPU bus is fixture-driven.
```

Pending firmware change: the trusted lite bootstrap must hand native QSPI
ownership from lite to performance before the Ibex ROM can configure XIP.
The prior lite executable/VMEM/hash and lite-hart execution evidence are
STALE until the rebuilt image and execution tests pass.
The first handoff draft incorrectly read QSPI status *after* ownership changed;
the native endpoint rejects old-owner reads. That draft's permissive bus
fixture pass is invalidated and the pre-handoff check is being corrected.

Pending native loader edit: add an opt-in immutable-image cold-start sequencer
that submits the existing BEGIN/WRITE/VERIFY/START commands through
`LoaderControl`, yields to real host activity, and never bypasses retained
memory ownership or the lock. All recovery-loader and consuming top-package
test/emission evidence is now **STALE** until this design is tested.

The current 56-byte lite image was assembled from `lite_boot.S` and installed
through the new native loader sequencer. On the full `soc_native_platform`,
`tb_soc_autoboot.sv` passed with Icarus and the pinned GF180 functional model:
all 14 programmed words match the compiled VMEM, `programmed` is true, the
real native lite hart starts once, native QSPI ownership changes to performance,
and native boot control releases performance. Test AON is accelerated to
500 kHz; main is 8 MHz and USB 48 MHz. This does not execute Ibex or boot
flash. Icarus required `-gsupported-assertions` (unsupported concurrent
assertions omitted) and firtool lowering options `disallowLocalVariables` and
`disallowPackedArrays`. Earlier attempts without these options failed at SVA
or generated DMA variable-packed-array elaboration, respectively.

| Trusted-bootstrap input/output | SHA-256 |
|---|---|
| `RecoveryLoader.scala` | `c742a535645e41f919ef62e3030216709bbd3722179fb954b07092d6dfc578cf` |
| `SocI1Peripherals.scala` | `f365ee0fcceeadcff2e70186b44c1ea6835bdb5c44c1332187f974901ec78c62` |
| `EmitI1Peripherals.scala` | `c0192fa93d00068a20b9c28c2acd2680100f6d10077ff7fd6937027dbd3c05f0` |
| `lite_boot.S` | `263bec2f28104c724e3c30784e4a2444d14e587afcab54f67d0f78ee0457a2bb` |
| compiled `lite_boot.bin` | `e20922774ef96388b470b5ee5bd6ddd23cca3091cfcda6acfcd1692eb966cd72` |
| compiled `lite_boot.vmem` | `99e2375284526277cfcf973460b73feba048cd367e44e4a36c8694b0a13761e6` |
| `tb_soc_autoboot.sv` | `19d39f6fd96e4209c58412162125e077b8db74546d19e898c1f857b1e2f90158` |
| `tb_lite_boot.sv` | `1b4f713bf3207d6a13a43f278330a02003c5cf1baf4af953674b13f48495a837` |

`lower-bootstrap-flat/filelist.f` has 125 unique resolving entries, file SHA
`80383ebd72182f8477a5c4828001fe8c3c616d674a9c086d53cafddcbcf82198`,
ordered filename/content closure SHA
`a602f91fc23a371e95756a1936798eb6be04b54651553fe5146c7d56b72de33d`.
The affected `deadhorse.i2c_recovery_loader.*` and `deadhorse.top.*` package
regressions have been launched on these native sources; results are pending.
Independent tests for external-host preemption, cold-only restart and lock
preservation are also required before considering the new sequencer qualified.

Open reset hazard: main-service reset returns QSPI ownership to lite while
the current lite firmware may be asleep after handing ownership to Ibex.
The eventual boot integration must explicitly coordinate this reset/handoff;
the successful cold boot above does not cover it.

The split-memory authorization interface is being revised to distinguish
trusted-ROM CPU stores from the reset-held DMA update window. Earlier SRAM
and composed-platform results are STALE until both permissions and their
consumers have been rerun with the PDK model.

The retimed `lower-retimed/filelist.f` contains 125 unique, resolving paths;
its SHA-256 is `80383ebd72182f8477a5c4828001fe8c3c616d674a9c086d53cafddcbcf82198`
and the SHA-256 of ordered `filename + space + content-SHA256 + newline`
records is `4351f4df0db2787203655fae6cea95ea2a31d38c2f562572310b46f77da64267`.
This is the output closure, not proof of a captured complete input closure.
`SocI1Peripherals.sv` is
`ca87b8e0336efa94c42fa5b22d35552d9b63f6b0252d9894346bdcc5420e4331`.
It exposes a 3 KiB external retained socket, the DMA aperture (8 KiB when
emitted; hand-patched to 32 KiB for the 16+16-KiB resize, see the resize entry) and
native peripheral ports; it does not instantiate the integer Ibex.
The profile is main 8 MHz with independent USB 48 MHz and AON clocks.

| Current focused input | SHA-256 |
|---|---|
| `hw/soc/src/soc_split_sram.sv` | `b309ae115f61fc75eed5eba042bda5a28b76fb70d8ffc425f0e7a3c953dc0eca` |
| `hw/soc/src/soc_retained_sram.sv` | `39c81f24845f86b0c6c531e11b725feb22214f42028d0ee39c7f2b0a87421968` |
| `hw/soc/src/soc_sram_bank.sv` | `83d745b448c5cf9468ddaa07132d4117239bd778c0b9823e892f681203ea6d43` |
| `hw/soc/test/tb_soc_split_sram.sv` | `22e17015914f9396fbd3813bbcf3c34188b92a9980325285c31ab172bcb1f4f3` |
| `hw/soc/test/tb_soc_retained_sram.sv` | `6e805dccfa9674bbab23f781462635e0d664e0f67df267a9c2cfcd3854c1b1ff` |
| `SocI1Support.scala` | `b7d6f8a9ad78bed410d26435e7caf834852e4194b8bc61ff9ceb017df05c7332` |
| `SocRetainedSocketSpec.scala` | `8f30d6b63667b1a1ad9f05b04db7181127949c7385198d7c9cf8379ca5dd5f1e` |
| emitted `SocRetainedMemory.sv` | `3dad8c9ec301614af9675d3bd643b616742fc246b6009e3e95d7790dd162b1f3` |
| `asic/src/soc_pad_adapter.sv` | `92ebf1328219f1dd8a5f84f8cd5a45b1940cd843bb18c3ad7947edff0c1da0d0` |
| `asic/cocotb/tb_soc_pad_adapter.sv` | `c60e4fad31a0ef81eb3f1f091676f2f3fedf2b0865cdd33dc092824829fcb6ed` |
| `sw/boot/asic/image_reader.c` | `5cfdf5f4f09112a71db518deda3d57ce971fb71408be085fa3f2940d8cce8aae` |
| `sw/boot/asic/image_reader.h` | `6e09934a8a57e45cbb8ee3c0660fd37f0e282275bb36b9577855ecc639a75c29` |
| `sw/boot/asic/test_image_reader.c` | `dd2c539a5dfe0446d0bc9c4d8eb23b20eff343c4066ca1dce32116cb085fbfd3` |
| `sw/boot/asic/lite_boot.S` | `768eb96503545e66eb073ef44ebe4bdbd93cb3176484f63335654eb4845308c3` |
| `sw/boot/asic/lite_boot.ld` | `e8e33d1ed54e5ca89a9b5811093b8475b05b35f1c7479bd07e057d7fb91055cc` |
| `hw/soc/test/tb_lite_boot.sv` | `c4c1494a09cbeba95974c9e54efbaa82843ea08d44c76ce31cebe821cc408121` |

`python tools/env/run.py run -- python tools/sbt.py 'hw/testOnly
deadhorse.top.SocRetainedSocketSpec deadhorse.top.SocI1SupportSpec'
'hw/runMain deadhorse.top.EmitI1Peripherals build/asic/lower-retimed'`
passed three focused tests and emitted the retimed lower subsystem in the
pinned native container. The full `deadhorse.top.*` package run was started
separately and has not yet been recorded as complete.

The standalone pad adapter's Icarus checks passed for the approved 12-input,
40-bidirectional mapping, input walks, open-drain and output-enable behavior;
Verilator 5.046 lint passed. It is not connected to `chip_core`, so this does
not demonstrate peripheral RX/TX.

The C image reader passed its host ASan/UBSan tests and RV32IMC freestanding
compilation. The actual assembled 28-byte lite bootstrap was converted with
`riscv64-unknown-elf-objcopy -O verilog --verilog-data-width=4
--change-addresses=-0x30000000 build/asic/lite_boot.elf
build/asic/lite_boot.vmem`, then executed on emitted `LiteHart`, `LiteCore`
and `LiteBusAdapter` using Verilator 5.046 and `tb_lite_boot.sv`. It issued
exactly one `0x50455246` write to `0x40000304` and reached WFI in the
test-only bus fixture. The rerun checks the native core's `asleep` state
directly. The input VMEM SHA-256 is
`410605972752541080c2ec7d51d99adbd275f551ee78cb1291b44e61bdbe6c0b`.
This proves neither protected autonomous loading nor real boot-control
release or any Ibex/flash boot path.

Focused rerun commands, from the workspace root under
`tools/dev/wafer_shell.ps1 -Performance -Run`:

```
verilator --binary --timing -Wno-fatal --top-module tb_soc_retained_sram --Mdir hw/soc/test/sim_build_bank/obj_retained -o Vretained asic/gf180mcu/ciel/gf180mcu/versions/792ef67037d74c8c51811eab3ce23cf793491296/gf180mcuD/libs.ref/gf180mcu_ocd_ip_sram/verilog/gf180mcu_ocd_ip_sram__sram1024x8m8wm1.v hw/ip/deadhorse_mcu/build/asic/lower-retimed/SocRetainedMemory.sv hw/soc/src/soc_sram_bank.sv hw/soc/src/soc_retained_sram.sv hw/soc/test/tb_soc_retained_sram.sv && hw/soc/test/sim_build_bank/obj_retained/Vretained
verilator --binary --timing -Wno-fatal --top-module tb_lite_boot --Mdir hw/soc/test/sim_build_bank/obj_lite_boot -o Vlite hw/ip/deadhorse_mcu/build/asic/lower-retimed/LiteHart.sv hw/ip/deadhorse_mcu/build/asic/lower-retimed/LiteCore.sv hw/ip/deadhorse_mcu/build/asic/lower-retimed/LiteBusAdapter.sv hw/soc/test/tb_lite_boot.sv && hw/soc/test/sim_build_bank/obj_lite_boot/Vlite +BOOT=hw/ip/deadhorse_mcu/build/asic/lite_boot.vmem
```

Both passed with Verilator 5.046. A preliminary attempt incorrectly used the
nonexistent `/foss/pdks/.../gf180mcu_fd_ip_sram` model path and failed before
elaboration; the commands above use the existing pinned OCD macro model.

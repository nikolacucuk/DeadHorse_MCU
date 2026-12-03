# SoC Verification Status

## Native Deadhorse replacement: OPEN

The native integer-MCU replacement has no completed current-source acceptance
run yet. Final SoC/chip-top lint and 26 directed simulation processes passed
with matching pre/post conservative input fingerprints. These covered the
earlier twelve SRAM lanes (before the 16+16-KiB resize; see the ledger for
resized-map reruns), ROM/lite/QSPI boot/fallback, executable updates, reset/restart
and software-driven native pad traffic, including timer capture/compare.
Six native USB sampling cases remain blocked by a missing authenticated
witness; preserved native XML failures are not a passing matrix.
See the [current evidence ledger](../../ip/deadhorse_mcu/docs/deadhorse-asic-integration-status.md)
for process counts, hashes, testbench qualifications and remaining limits.
`sim-all` deliberately exits nonzero. CDC/RDC, exhaustive protocol coverage,
physical macro/pad timing and electrical qualification remain open.
See the [integration contract](../README.md) and
[pad map](../../../asic/docs/pad_map.md). No synthesis/PnR was requested.

## Current evidence: what each level answers

The directed suite answers functional integration questions; the native USB
sampling suite answers a different internal sampling obligation. A passing
USB packet at the pads cannot manufacture the absent authenticated sampling
witness. This is why the acceptance target remains explicitly nonzero.

```mermaid
flowchart TD
  INPUT["Frozen sources, generated manifests<br/>firmware, models, test fixtures"] --> L["Lint: soc_top and chip_top elaborate"]
  INPUT --> S["26 directed simulation processes"]
  S --> M["Masks / ordering / retained bootstrap"]
  S --> B["ROM flash fallback / exceptions / restart"]
  S --> U["Native DMA update / CRC / reset / stalled abort"]
  S --> P["Software-driven native pad traffic"]
  L --> D["Directed digital evidence"]
  M --> D
  B --> D
  U --> D
  P --> D
  D --> A["Full acceptance remains BLOCKED"]
  W["Six native USB sampling cases<br/>authenticated witness absent"] --> A
  PH["CDC/RDC, electrical and physical qualification<br/>not established by these simulations"] -.-> A
```

### Directed process inventory and reason for each fixture

| Process group | Count | What it is intended to catch | What it does not establish |
| --- | ---: | --- | --- |
| Focused SRAM/boot/update/validator | 6 | Lost byte masks, premature authorization, drain/abort and readback CRC errors. | Complete real-top execution; some requesters are synthetic. |
| Structural bootstrap | 1 | Incorrect lite program loading, release and QSPI handoff. | A complete performance application. |
| Intermediate Ibex flash/trap | 7 | Slot fallback, bounds/failure handling and exception routing with the selected CPU. | Whole-top pad/reset behavior by itself. |
| Production-top boot/reset | 5 | Application-entry retirement and core/main/AON reset interactions, including accepted XIP. | Exhaustive reset orders or physical recovery/removal. |
| Production-top update | 6 | Real UART/DMA staging, corruption, interruption and stalled-offer abort/drain. | Every endpoint/error/interleaving or authenticated update. |
| Chip-core pad peer | 1 | Native software/driver/receiver connectivity, compare/capture, I2C/QSPI/USB traffic. | Electrical compliance, a UART independent-serial oracle or exhaustive protocol coverage. |
| **Directed total** | **26** | Separate simulation processes with asserted PASS and normal termination. | Not 26 XML testcases and not a complete native package pass. |

The historical
[frozen-input receipt](../../ip/deadhorse_mcu/docs/deadhorse-asic-integration-status.md#2026-11-23-runnable-gap-continuation--partial--blocked)
records exact counts and tool identities. The fixtures accelerate AON and
initialize functional-model reset/CEN transitions; neither is evidence of
physical power-up timing.

```text
previous frozen source bytes ----> 26-process historical PASS receipt
                 |
                 +--> new rationale/comments alter file hashes
                       |
                       +--> executable-equivalence check + current lint
                            (separate evidence, not a rewritten old receipt)
```

Preserving the old digest makes the run reproducible. If source comments
change, claiming the previous byte-level fingerprint still describes the
current checkout would be incorrect even when executable tokens are identical.

### Why failure paths are first-class checks

```mermaid
flowchart LR
  ARM["CPU arms update"] --> D["Drain before reset-held transfer"]
  D --> COPY["Native RX DMA"]
  COPY --> CRC["Independent SRAM readback CRC"]
  CRC -->|valid| RUN["One-shot entry consumed<br/>staged code retires"]
  COPY -->|error / abort / reset| HOLD["No staged authority<br/>CPU remains fail-closed"]
  CRC -->|mismatch| HOLD
  STALL["Offered work stalled"] --> KEEP["Keep payload stable<br/>do not claim drain"]
  KEEP --> D
```

The real stalled-abort fixture injects SRAM admission backpressure rather
than pretending an unaccepted offer disappeared. It checks stable payload,
one grant/error completion after release and no validated staged entry.
That is useful evidence of the specified failure path, not a proof of all
possible DMA reset races.

## Retained historical verification (not the native acceptance suite)

The results below are retained **historical packet-mesh/Riscay results**.
Neither those counts nor an existing XML file qualifies the new native source
set. Publish fresh tools, manifests/input hashes, test identities, process
exits and parsed PASS/FAIL/SKIP counts before changing the new status.

This coverage map summarizes recorded evidence; it does not extend the verified scope. See the architecture document for RTL structure and protocol diagrams.

## Verification flow and coverage map

```mermaid
flowchart LR
  RTL["connected RTL and soc_top.f"] --> LINT["strict SoC lint/elaboration"]
  RTL --> SIM["seven maintained Cocotb runners"]
  RTL --> FORMAL["six bounded leaf formal jobs"]
  FW["compiled RV32E smoke image"] --> FWCASE["one separately selected firmware simulation"]
  TOOLS["image and dispatcher tooling"] --> UNIT["seven tooling unit tests"]
  LINT --> LIMIT["digital structural evidence only"]
  SIM --> LIMIT
  FORMAL --> LIMIT
  FWCASE --> LIMIT
  UNIT --> LIMIT
  LIMIT --> OUT["no backend/PnR, electrical or physical CDC sign-off"]
```

| Block / evidence path | Recorded coverage | Scope boundary |
|---|---|---|
| `soc_mesh` / `soc_sram_word_service` — `Makefile` | Mesh/SRAM contributes 3 of 11 aggregate simulation cases: 0-to-7 XY packet transfer, two-flit/backpressure, serialized SRAM read/write/mask and out-of-range error | Test SRAM model, not physical macro timing |
| Integrated top — `Makefile.top` and maintained top runner | Integrated core/peripheral tests contribute 2 aggregate cases; boot CRC rejection, SPI reset/abort, valid retry and both real cores are covered | Test programs and smoke image only; no production runtime |
| Mailbox / stream endpoints — `Makefile.endpoints` | 1 aggregate case; protocol/errors/reset and stream FIFO order, full/empty, drop/backpressure | Module-level endpoint check |
| Host UART — `Makefile.host` | 1 aggregate case; CRC, packet backpressure and response frame | Digital serial model |
| Four-phase bridge — `Makefile.bridge` | 1 aggregate case; native handshake, held data, reset/abort | Not physical CDC or bundled-data timing sign-off |
| SPI boot — `Makefile.boot` | 2 aggregate cases; malformed headers without writes, stalled first write, injected SRAM error | Listed format/error cases only |
| Pad-level USB — `Makefile.usb` | 1 aggregate case; control enumeration, CDC bulk OUT/IN, CRC/toggle behavior and host-UART/mesh/MMIO data path | Digital bus model only; USB IDs remain lab placeholders; no electrical/compliance claims |
| **Maintained aggregate** | **11 passing simulation cases across seven runners; no failures or skips** | Does not cover every parameter, traffic pattern, or physical condition |
| Compiled firmware — `sim-firmware` | **1 separately selected compiled-image case**; real cores execute smoke image and expected mailbox/DMEM markers | Smoke firmware, not a production application |
| Image/tooling unit tests | **7 tooling tests**: 4 image-tool tests plus 3 dispatcher/source-registration tests | Host tooling behavior |
| Bounded formal | **6 jobs**: FIFO BMC/cover, bridge BMC/cover, packet-link BMC/cover | Leaf-level bounded safety/reachability, not integrated or unbounded proof |
| Strict RTL lint | **48 modules**, zero emitted warnings/errors with only `TIMESCALEMOD` suppressed | `soc_top`, test SRAM model |
| ASIC black-box elaboration | **69 modules**, zero emitted warnings/errors with only `TIMESCALEMOD` suppressed | `chip_top`, FDIO and PDK SRAM black-box views; not synthesis/backend |

The simulation count is **11 aggregate cases plus 1 separate compiled-firmware case** (12 if combined for a simple total); re-running focused bridge/boot targets does not add unique aggregate coverage. Keep the aggregate and the firmware case distinguishable in reports.

```mermaid
flowchart TD
  SRC["RTL and ordered manifest"] --> SIMS["seven Verilator/Cocotb runners"]
  SIMS --> AGG["11 aggregate simulation cases"]
  SRC --> FRTL["FIFO, bridge, packet-link leaf RTL"]
  FRTL --> JOBS["6 bounded BMC and cover jobs"]
  SRC --> LINT["strict SoC lint: 48 modules"]
  SRC --> ASIC["ASIC black-box elaboration: 69 modules"]
  TOOLS["image and flow dispatcher"] --> PY["7 tooling tests"]
  IMAGE["compiled RV32E smoke image"] --> EXTRA["1 additional firmware simulation case"]
  AGG --> BOUND["evidence limits: digital and bounded"]
  JOBS --> BOUND
  LINT --> BOUND
  ASIC --> BOUND
  PY --> BOUND
  EXTRA --> BOUND
```

## Recorded test-to-block matrix

| Test or job | DUT / integration level | Evidence retained or stated |
|---|---|---|
| `test_soc_mesh.py`, `test_soc_sram.py` | Router mesh and 32-to-8 SRAM service | XY 0-to-7 transfer, two-flit routing/backpressure, SRAM read/write/mask, range error |
| `test_soc_top.py` | Booted system, both core nodes, mailbox and peripheral paths | Generated programs, SPI-NOR boot, errors/reset/retry, core requests and mailbox traffic |
| `test_soc_endpoints.py` | Mailbox and stream MMIO adapters | Error/status and reset handling; FIFO ordering/full/empty/drop/backpressure |
| `test_soc_host_uart.py` | Host serial frame parser plus packet path | CRC and framing/response behavior under link backpressure |
| `test_soc_four_phase_bridge.py` | Native asynchronous interface plus synchronous ready/valid side | Request/response handshake, held payload, reset/abort |
| `test_soc_spi_nor_boot.py` | Boot loader and SRAM service | Header checks, write stalls/errors, segment validation |
| `test_soc_usb_host.py` | Integrated USB pads + real host UART/mesh/MMIO route | Control descriptors/address/configuration, unsupported-string STALL, bulk toggles/CRC, RX/TX byte path |
| `soc_sync_fifo_formal` | FIFO leaf | BMC depth 24; cover depth 24 |
| `soc_four_phase_bridge_formal` | Bridge leaf | BMC depth 32; cover depth 40 |
| `soc_packet_link_formal` | Packet/flit endpoint leaf | BMC depth 32; cover depth 40 |

The broader retained commands, XML files, detailed assertions, assumptions, and limitations follow. The USB host model is digital only. Formal jobs use real RTL but bounded leaf harnesses; no integrated boot/core/mesh properties are proven. There is no backend/PnR/physical CDC sign-off.

---

## TODO continuation: tooling and digital coverage

The strict [MCU2 image tool](../../../sw/firmware/image.py) has four passing
Python unit tests for layout/padding/CRCs, limits, malformed images and output
preservation on invalid input. Three dispatcher/source-registration tests also
pass. Commands from the workspace root:

```powershell
python -m unittest discover -s sw\firmware\tests -v
python -m unittest discover -s tools\dev\tests -v
```

The [FuseSoC descriptor](../../deadhorse_mcu_soc.core) preserves the ordered
connected manifest. Its modern lint flow and the maintained compile dispatcher
both passed with Verilator 5.046, 48 modules, only TIMESCALEMOD suppressed:

```sh
fusesoc --cores-root hw run --target lint deadhorse-mcu:soc:soc:0.1.0
python3 tools/dev/flow.py compile deadhorse-mcu
```

The wafer-space image/base ASIC Nix shell plus
[firmware tool shell](../../../sw/firmware/shell.nix) built both RV32E/ILP32E
smoke programs (152/164 instruction bytes and 4 initialized-data bytes each)
and the exact 4128-byte flash image. Image inspection and execution through both
real cores passed, including mailbox and private data-memory markers.
This is smoke firmware, not production/runtime integration.

Expanded behavioral validation passed:

| Target | Result | Additional coverage |
|---|---|---|
| Seven maintained runners through `flow.py sim` | 11 passed, no failures/skips | Mesh/SRAM 3, integrated core/peripheral top 2, endpoints 1, host UART 1, bridge 1, boot 2, USB 1 |
| `make -C hw/soc/test -f Makefile.bridge sim SIM=verilator` | 1 passed | Native four-phase handshake, held data and reset/abort |
| `make -C hw/soc/test -f Makefile.boot sim SIM=verilator` | 2 passed | Bad magic/version/reserved fields without writes; stalled first write and injected SRAM error |
| `make -C hw/soc sim-firmware SIM=verilator` | 1 passed, no failures/skips | Supplied packed RV32E image, both real cores and expected mailbox/DMEM markers |

Separate XMLs include `results_boot.xml`, `results_bridge.xml`,
`results_soc_top_final.xml` and `results_soc_top_firmware.xml`. The maintained
`python3 tools/dev/flow.py sim deadhorse-mcu --sim verilator` aggregate passed
**11/11 across all seven runners**. The separately selected compiled-firmware case also passed: **11 aggregate simulation cases plus 1 compiled-firmware case** (12 total if combined), with no failures or skips.
The QSPI TX FIFO ready gate now synchronizes chip-select rather than
popping a word before the slave accepts it. Strict connected SoC lint passed
after this fix, as did strict ASIC PDK black-box elaboration.

`make -C hw/soc/test -f Makefile.usb sim SIM=verilator` passed one pad-level
integrated USB test. The authored host model verifies packet CRCs, device and
configuration descriptors, VID/PID `ffff:0001`, address changes, configuration
readback and unsupported-string STALL. A second default-parameter SoC remains
unattached under the same VBUS/host activity. Evidence is `results_usb.xml`.
The same test verifies CDC bulk data through the real host-UART/debug→mesh→USB
MMIO path. It parses bulk OUT `0x01` and IN `0x81` from the configuration
descriptor. OUT DATA0, duplicate DATA0 and DATA1 produce bytes `123456789abc`
exactly once at RX MMIO. TX MMIO produces IN DATA0 `a1` and DATA1 `5e6f7081`,
with checked CRCs, empty-endpoint NAK, 17 delayed-data NAK retries and four
SOFs. These digital control/bulk checks are not USB electrical qualification.

`make -C hw/soc sim-firmware SIM=verilator` selects the actual compiled-image
case and validates `FIRMWARE_IMAGE` with the image inspector before simulation;
a missing or invalid image fails rather than silently skipping. The maintained
target passed; a nonexistent `FIRMWARE_IMAGE` returned exit 2 before Cocotb
started and did not modify the real image. Malformed-image validation is also
covered by the image-tool unit tests.

The [scoped formal collateral](../formal/README.md) uses actual FIFO/bridge
RTL: BMC passed at depths 24/32 and 5/4 covers were reached by steps 4/8.
Tools were SBY/Yosys 0.69 and Bitwuzla 0.9.0 in the approved wafer-space lane.
The actual packet-link TX/RX ordering, data/VC, reconstruction, malformed
counter and backpressure checks also pass BMC depth 32 and cover depth 40;
all six packet-link covers were reached. The lock-pinned formal shell resolves
Slang-enabled Yosys and Bitwuzla without a mock DUT. All six leaf BMC/cover
tasks passed. These are not induction or an integrated SoC proof. The maintained
dispatcher passed directly from the base ASIC shell, resolving its formal
frontend/solver environment without a manual PATH search:

```sh
nix-shell --option warn-dirty false asic/shell.nix --run \
  'python3 tools/dev/flow.py formal deadhorse-mcu'
```

The pinned Slang package emits a future-release deprecation warning; the
current frontend and all six tasks completed successfully.

## Initial connected-SoC baseline

The completed validation used the `wafer-space-gf180ns` image in temporary
helper containers, with this checkout mounted at `/workspace`,
and `nix-shell --option warn-dirty false /workspace/asic/shell.nix`.
Verilator 5.046, Cocotb 2.0.1, Python 3.13.13 and GCC 15.2.0 were used.
The pinned GF180 PDK revision `792ef67037d74c8c51811eab3ce23cf793491296`
passed preflight and was confirmed as open-pdks 1.0.616. Helper containers were
automatically removed after validation.

| Check | Result | Scope |
|---|---|---|
| `verilator --lint-only --timing --top-module soc_top -Wno-TIMESCALEMOD -f hw/soc/src/soc_top.f` | Strict PASS, 48 modules; zero emitted warnings/errors | SoC lint/elaboration with test SRAM model |
| ASIC `chip_top`, `SLOT_1X1`, `USE_POWER_PINS` | Strict PASS, 69 modules; zero emitted warnings/errors | FDIO, 3.3 V SRAM `blackbox_pp`, wafer.space views and SoC manifest excluding test SRAM |
| `make -C hw/soc/test sim SIM=verilator` | 2 passed | 0→7 XY two-flit/backpressure; serialized SRAM read/write/mask and out-of-range error |
| `make -C hw/soc/test -f Makefile.top sim SIM=verilator` | 1 passed | Segment/header CRC rejection, active-SPI reset/abort and valid retry; both real cores fetch through mesh, write mailboxes and receive full-slot errors; 9,076,251 ns simulated |
| `make -C hw/soc/test -f Makefile.endpoints sim SIM=verilator` | 1 passed | Standalone mailbox protocol/errors/reset and stream FIFO ordering, full/empty, drop and backpressure |
| `make -C hw/soc/test -f Makefile.host sim SIM=verilator` | 1 passed | Standalone host UART CRC, packet backpressure and response frame |

Baseline total: **5 passed, 0 failed, 0 skipped** across four simulation targets.
Retained XML evidence is in `hw/soc/test/results_soc_top.xml`,
`results_mesh_sram.xml`, `results_endpoints.xml` and `results_host.xml`.
Captured Windows Temp output prefixes are `1794551228670` (integrated test),
`1794551416743` (mesh/SRAM), `1794551532956` (SoC lint) and `1794551682127`
(`chip_top` lint); these are prefixes, not complete filenames.

The exact final ASIC command, from the workspace root, was:

```sh
verilator --lint-only --timing --top-module chip_top -Wno-TIMESCALEMOD -Iasic/src -DSLOT_1X1 -DSRAM_gf180mcu_ocd_ip_sram -DPAD_gf180mcu_fd_io -DUSE_POWER_PINS $SOC_SRC_LIST asic/src/chip_core.sv asic/src/chip_top.sv asic/ip/*/vh/*.v asic/gf180mcu/gf180mcuD/libs.ref/gf180mcu_fd_io/verilog/gf180mcu_fd_io__blackbox_pp.v asic/gf180mcu/gf180mcuD/libs.ref/gf180mcu_ocd_ip_sram/verilog/gf180mcu_ocd_ip_sram__sram1024x8m8wm1__blackbox_pp.v
```

`SOC_SRC_LIST` contains the 47 source entries from `hw/soc/src/soc_top.f`
excluding `hw/soc/test/soc_sram_1024x8_sim.sv`; its filtering shell command is
not reproduced. Both final lint runs omit `-Wno-fatal` and suppress only
`TIMESCALEMOD`, with no other PDK/vendor warning suppression. This supersedes
the initial nonfatal-warning ASIC run. The ASIC check is black-box elaboration,
not PDK behavioral simulation or a backend run. Simulations use the test SRAM
model.

The baseline integrated test uses small test-generated programs, not production
firmware. The continuation additionally boots the compiled smoke image and
exercises UART/QSPI digital MMIO roundtrips. Baseline host UART and generic
stream FIFO checks are module-level; no physical peripheral qualification is
established.
The integrated test covers segment CRC error code 3 and reset/retry after
terminal error. It also rejects header CRC error code 1 with all four segment
CRCs valid, without new SRAM commits or core requests. Reset during active SPI,
after observed SRAM writes, clears status/write-valid/write-done and mailbox
state without new commits or core requests during reset. Valid retry commits
exactly 256 words per bank before both real cores boot. Additional format and
injected memory-write-error coverage is recorded above; every flash fault or
error sequence is not covered.

The final RTL deasserts four-phase response request on acknowledge-high and
waits for acknowledge-low; it captures TX packets before flit transmission
and maps north/south ready to the matching neighbor. The test SPI responder
handles chip-select exit and the transaction monitor samples at the test's
defined phase. These corrections are exercised only to the scope above.

## Remaining verification

- Close remaining parameter/composition/traffic coverage and integrated,
  unbounded, fairness/liveness formal properties. Behavioral reset/bridge tests
  and bounded leaf checks are not physical CDC or bundled-data sign-off.
- Qualify actual board flash provisioning and operation; digital UART/QSPI
  MMIO, USB control/bulk MMIO and real compiled smoke-firmware execution have
  passed. Broader stress, geometry and interoperability coverage remains open.
- Port production firmware, runtime/monitor and FPGA/board workflows. The image
  packer, startup/linker smoke firmware and FuseSoC lint/compile flow are
  implemented and validated, not production software.
- No synthesis/backend, placement and routing, GDS, DRC/LVS, antenna, IR drop,
  timing sign-off, gate-level, silicon or electrical qualification is claimed.
  USB clock/pads/VBUS and Ethernet feasibility remain unqualified. USB
  `ffff:0001` is an unallocated lab placeholder with the enable default off;
  Manchester is digital research loopback only, not an Ethernet MAC, PHY, or 10BASE-T implementation.

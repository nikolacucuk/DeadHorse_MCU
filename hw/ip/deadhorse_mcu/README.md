# deadhorse-mcu

Deadhorse is a clocked two-core RISC-V MCU targeting GF180MCU. Its approved
baseline combines a Chisel Ibex-derived RV32IMFC performance core, a retained
lite core, whole-chip bus, programmable sleep peripherals and general-purpose
timer/PWM capabilities. D69 keeps application-specific actuator policy in
firmware; flight control is the first application, not a restriction on the MCU.
No neuromorphic IP or chip-to-chip link is included in the initial MCU.

Start with the [plan](docs/plan/README.md),
[approved decisions](docs/plan/10-decisions-and-risks.md),
[status](docs/plan/STATUS.md) and [task briefs](docs/plan/tasks/README.md).

This repository contains the plan, initial scaffold and historical measurement tools.
The decision reconciliation does not implement hardware or establish physical
fit, performance, power, test coverage or shuttle qualification.

## Layout

See the [repository structure](docs/plan/11-repository-structure.md) for block,
firmware, verification and physical-design ownership. Generated output belongs
under ignored `build/`; temporary work belongs under ignored `scratch/`.

## Local checks

Build the pinned Linux tools with `python tools/env/run.py build`, then run
`python tools/env/run.py run`. This executes `python3 tools/ci.py` in the recorded
immutable Docker image. There is no GitHub Actions workflow.
See [environment setup](tools/env/README.md) for prerequisites and smoke checks.

## Integer ASIC integration (in progress)

The separately emitted native lower subsystem is an integration input, not a
complete MCU. Build its trusted bootstrap and prepare production inputs in
the pinned environment before emitting:

```text
python tools/env/run.py run -- make -f sw/boot/asic/Makefile all integer-fixture update-fixture pad-fixture
python tools/env/run.py run -- python dv/soc/prepare_production.py
python tools/env/run.py run -- python tools/sbt.py "hw/runMain deadhorse.top.EmitI1Peripherals build/asic/lower-update"
```

The output is `build/asic/lower-update/filelist.f`, relative to that directory, with
top `SocI1Peripherals`; it uses the real USB and 8 MHz main-clock profile.
The output path must not overlap the selected standalone CPU in
`build/asic/asic`. The SoC binds external retained and split SRAM sockets to
36 GF180 functional macro models (32 split + 4 retained) in simulation; physical closure remains
unqualified. From the workspace root, `make -C hw/soc fingerprint` hashes a
conservative input superset and the individual `sim-*` targets run directed
checks. `sim-all` deliberately remains blocked; six native USB sampling cases
also require an unavailable authenticated witness. See
[integration status](docs/deadhorse-asic-integration-status.md) for pending
boot, memory, pad and verification obligations. Existing tests do not establish
functional or physical readiness of the proposed ASIC.

### Why the integer ASIC uses two generated closures

```mermaid
flowchart LR
  I["Selected integer ibex_top<br/>build/asic/asic"] --> S["Parent SV SoC integration"]
  E["EmitI1Peripherals"] --> N["Native lower subsystem<br/>build/asic/lower-update"]
  N --> S
  B["Trusted lite and integer ROM firmware"] --> S
  S <--> M["Parent physical SRAM services"]
  S <--> P["Parent fixed pad adapter"]
```

The baseline MCU described above and the selected integer ASIC composition
are related source sets, not interchangeable generated tops. Emitting only
the lower subsystem avoids duplicating the performance CPU, while retaining
native lite, peripheral, DMA and recovery ownership. External memory sockets
let the parent bind real macros without hand-editing generated SV.

The parent [visual architecture](../../soc/docs/architecture.md) explains the
bus/boot/update boundaries. Its [pad map](../../../asic/docs/pad_map.md)
shows both TX and RX paths, open-drain behavior, independent clocks and reset
intent. In particular, reset-held executable DMA updates are armed by the
running performance CPU; lite is not granted general DMA privileges.

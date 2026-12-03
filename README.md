# DeadHorse_MCU

GF180MCU D, nominal 3.3-V, wafer.space 1x1 MCU project. The selected ASIC
combines integer Ibex with the native Deadhorse lite core, DMA and peripheral
subsystems. This repository includes the locally modified wafer.space project
template, its source inputs and saved physical-flow deliverables.

**Status: implemented with directed digital evidence, not production or
tapeout qualified.** Historical tests and saved layout reports do not establish
current-source acceptance, functional-clock timing or electrical compliance.
See the [integration ledger](hw/ip/deadhorse_mcu/docs/deadhorse-asic-integration-status.md)
and [current parent report](asic/docs/soc_synth_report_RUN_USB_PARENT_FULL_2026-11-29_D.md).

## Selected integration

```mermaid
flowchart LR
  IP["hw/ip/deadhorse_mcu<br/>integer Ibex + native lower subsystem"] --> SOC["hw/soc<br/>soc_top"]
  SOC --> CORE["asic/src/chip_core.sv<br/>thin pad adapter"]
  CORE --> TOP["chip_top<br/>fixed wafer.space pad ring"]
  SOC <--> SRAM["16-KiB IMEM + 16-KiB DMEM<br/>3-KiB retained lite memory"]
```

The standalone CPU export is not the full MCU. The SoC consumes the two
in-place generated manifests in `hw/ip/deadhorse_mcu/build/asic/asic` and
`hw/ip/deadhorse_mcu/build/asic/lower-update`, keeping native peripheral,
interrupt, DMA and recovery ownership without adding another performance CPU
or substituting the F-enabled whole MCU.

- Primary memory: 16-KiB IMEM at `0x20000000`, 16-KiB DMEM at `0x20004000`;
  stack top `0x20008000`. Lite retained memory is 3 KiB at `0x30000000`.
- Physical memory: 36 byte-wide SRAM macros, 32 primary plus four retained.
  Immutable boot ROM is separate.
- Intended main clock: 8 MHz; USB: independent 48 MHz. The saved parent D
  physical run uses a **500-ns diagnostic main constraint**, not functional
  8-MHz qualification.
- Fixed pads: twelve input-only, forty bidirectional, two analog, dedicated
  clock/reset and six external reset controls. Pad order is unchanged.
- Performance software arms executable updates; reset-held DMA transfer,
  independent staged validation and instruction flush precede restart.
  Lite has no general DMA privilege.

The [architecture](hw/soc/docs/architecture.md) and
[visual pad map](asic/docs/pad_map.md) explain memory, RX/TX direction,
boot, reset and update boundaries. USB is Full-Speed only. The separate
[Manchester codec](hw/ip/manch_10mbps_codec/README.md) is digital symbol
coding, not a complete Ethernet MAC/PHY or qualified GPIO line interface.

## Repository contents

- [Native IP](hw/ip/deadhorse_mcu/README.md): Chisel source, vendored references,
  boot firmware, tests and essential emitted ASIC inputs.
- [SoC](hw/soc/README.md): integer/native integration, physical SRAM services,
  boot/update authority and directed tests.
- [ASIC](asic/README.md): modified wafer.space template, fixed pads, GF180
  configuration, preserved E14 USB macro and current final archives.
- The Rust/Python runtime under `sw/runtime/` is excluded from this initial
  publication. The retained monitor is not integrated with the native MCU.
- [Engineering tools](tools/dev/README.md): terminal-based flows and checks.
- [Publication notes](docs/publication.md): provenance, exclusions, archive
  extraction, validation scope and known blockers.

FPGA files, installed PDKs, full flow checkpoints, caches and local development
customizations are excluded from this publication.

## Source checks and simulation

Use the existing Linux/Nix environment, mounted to this checkout at `/workspace`:

```sh
make -C hw/soc source-check
make -C hw/soc fingerprint
make -C hw/soc lint
make -C hw/soc lint-chip
make -C hw/soc sim-production-boot
make -C hw/soc sim-all
```

These are different evidence levels: source presence, byte identity,
elaboration and executed traffic are not interchangeable. `sim-all` deliberately
remains nonzero while the native USB sampling witness and complete acceptance
are unqualified. See [verification](hw/soc/docs/verification.md).
The [SoC FuseSoC descriptor](hw/deadhorse_mcu_soc.core) remains deliberately
disabled; a reproducible native FuseSoC generator is still outstanding.

## ASIC workflow and saved deliverables

The [ASIC README](asic/README.md) records template 1.6.1, current PDK
`2fdf40d5736413bb321c31418462aefc17b919b8`, explicit 3.3-V views and
lane-local recovery. Enter the existing performance lane from host PowerShell:

```powershell
.\tools\dev\wafer_shell.ps1 -Performance
```

Inside its Nix shell, `make -C asic librelane-synth` stops at netlist checks;
`make -C asic librelane` is a full physical flow. Do not confuse synthesis
with GDS generation. Preserve one run tag through retries, check for existing
flow writers, and use the verified host export at the requested endpoint.
See the [flow runbook](docs/waferspace_librelane_flow_runbook.md).

Current parent D [archive manifest](asic/final/usb_parent/RUN_USB_PARENT_FULL_2026-11-29_D/ARCHIVES.json)
records lossless compressed views and both raw/archive hashes. The reusable
[E14 USB macro](asic/ip/deadhorse_usb_macro/README.md) remains directly available,
unchanged; its old-PDK provenance does not establish new-PDK/SPEF qualification.
Read [publication instructions](docs/publication.md) before extracting views.

## License and upstream provenance

The project is licensed under [Apache-2.0](LICENSE). The owner confirms the
right to publish the included IP. Retain the [wafer.space template license](asic/LICENSE)
and all individual vendored-IP licenses, copyright notices and attributions;
the root license does not override their terms. Pinned origins are recorded
in [publication notes](docs/publication.md).

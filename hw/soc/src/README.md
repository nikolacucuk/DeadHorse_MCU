# Connected SoC RTL Sources

`soc_top.sv` composes the checked-in ClockedCore and FourPhaseCore exports,
the FourPhase bundled-data bridge, two-flit packet links, configurable XY mesh,
private SRAM controllers, external SPI-NOR boot, host/debug edge, peripheral
adapters, and polled mailbox.

`soc_config_pkg.sv` is the authoritative protocol, endpoint, clock, memory,
boot-image and address-map package. `soc_top.f` is a workspace-root-relative
simulation/lint manifest; it includes the functional SRAM model from
`hw/soc/test/`. ASIC synthesis uses the GF180 PDK macro black-box and physical
views registered in `asic/librelane/macros/macros_3v3.yaml`, not the test model.

Imported Riscay, USB vendor sources, licenses, and the pad-ring top remain
unchanged. See [`../docs/architecture.md`](../docs/architecture.md) for the
exact design contract and validation limitations.

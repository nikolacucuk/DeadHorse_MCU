# Deadhorse `Usb` hard macro (published from E14)

Reusable hardened `Usb` block for full `chip_top` flows (`make usb-parent`,
`usb-parent-synth`). Every view is a byte-for-byte copy of the native run
`RUN_USB_MACRO_2026-11-27_FUNC_E14` (functional profile, Classic flow,
`gf180mcuD`, open_pdks `792ef67037d74c8c51811eab3ce23cf793491296`,
`gf180mcu_fd_sc_mcu7t5v0`). Do not edit, regenerate or delete these files.

| View | File | E14 source step |
|---|---|---|
| GDS | `gds/Usb.gds` | `60-klayout-streamout` |
| LEF | `lef/Usb.lef` | `62-magic-writelef` |
| Blackbox header | `vh/Usb.vh` | `29-odb-writeverilogheader` |
| Gate netlist | `nl/Usb.nl.v` | `54-openroad-fillinsertion` |
| RCX SPEF (min/nom/max) | `spef/Usb.<p>.spef` | `56-openroad-rcx` |
| ETM Liberty (9 corners) | `lib/Usb__<p>_<corner>.lib` | `57-openroad-stapostpnr` |

Integrity and provenance:

- `Usb.sha256`: view hashes; run `sha256sum -c Usb.sha256` in this directory.
- `e14_inputs.sha256`: E14's frozen input manifest (Usb RTL, macro config,
  profile, pin order, SDC, Liberty), relative to `asic/librelane`.
- Full run archive: `asic/librelane/runs/RUN_USB_MACRO_2026-11-27_FUNC_E14`;
  saved views: `asic/final/usb_macro/RUN_USB_MACRO_2026-11-27_FUNC_E14`.

E14 gates (final metrics): Magic/KLayout DRC 0, LVS 0, XOR 0, antenna 0,
max-slew 0, max-cap 0, setup WS +0.216 ns, hold WS +0.343 ns. Die
610.605 x 628.525 um, placed at (600, 3900) N as
`i_chip_core.u_soc.u_ibex_platform.u_platform.u_native.usb`. The ETM Liberty
is unqualified; parent STA uses the netlist + SPEF (`STA_MACRO_PRIORITIZE_NL`).

## Reuse rules

1. `usb-parent-args` verifies `Usb.sha256` and `e14_inputs.sha256` before
   every parent run. If the second check fails, the Usb RTL/config changed:
   re-harden with `make usb-macro RUN_TAG=RUN_USB_MACRO_<tag>` and publish a
   new directory; never reuse this macro against changed RTL.
2. `librelane/usb_parent/overlay.yaml` is generated, not hand-edited:
   `python3 scripts/usb_parent_diag_overlay.py --design-dir librelane --macro-dir ../ip/deadhorse_usb_macro`.
   Regenerate after any change to `config.yaml` sources or
   `macros/macros_3v3.yaml` (SRAM placement); the run check rejects a stale overlay.
3. Parent runs B-F (2026-11-27) referenced the native E14 run directly
   (`USB_PARENT_MACRO_RUN=runs/RUN_USB_MACRO_2026-11-27_FUNC_E14`). Their
   saved states still point there, so native E14 is kept in the
   `deadhorse_mcu_perf_runs` volume. New parent runs do not need it.

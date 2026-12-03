# USB vendor reference

Pristine MIT `ulixxe/usb_cdc` sources at the commit in `usb.lock.json`.
`patches/sie.patch` records the supplied snapshot's completed-IN ACK
qualification fix. `prepare.py` verifies every hash and applies that patch
only to `build/vendor/usb/`. The original import is never modified.

`patches/sie-zlp-retry.patch` is the D54 scoped bulk retry repair: a distinct
pending bit retains an actually offered terminal ZLP until qualified ACK,
separately from eligibility after a full packet. Directional clear-halt clears
both states. EP0 response selection is unchanged. The lock records the patch
and final applied hashes; protocol, formal and timing qualification is required.

`patches/sie-endpoint-halt.patch` adds per-direction endpoint Halt inputs
(`in_halt_i[15:0]`, `out_halt_i[15:0]`) so bulk/interrupt endpoints answer STALL
independently for IN and OUT as USB 2.0 9.4.5/9.4.9 requires. `stall_i` and EP0 behavior
are unchanged; the Chisel control block drives the new inputs. Protocol, formal and timing
evidence is recorded in `asic/docs/usb_closure_report_20261127.md` of the Deadhorse ASIC
checkout.

Production retains SIE and PHY RX/TX behind a Chisel BlackBox. Other modules
are conversion references, not production endpoint implementations. See
[USB contract](../../ip/usb/README.md) for conversions and accepted PHY
structural exceptions. All protocol/timing verification remains required.

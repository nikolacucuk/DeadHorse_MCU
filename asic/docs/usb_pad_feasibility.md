# Native USB Full-Speed pad feasibility

## Status

**BLOCKED: neither reliable USB operation nor USB electrical compliance has
been established.** The current ASIC uses the native Deadhorse USB digital
engine and two foundry GPIO pads, not an analog USB differential transceiver.
There is no established need for an external PHY IC if a qualified on-chip
solution is developed, but the existing design cannot be assumed to provide it.
This assessment does not change RTL, the PCB pin positions, supplies or the
physical top.

> **Update 2026-11-27 (digital boundary only).** Blockers 2 and 3 of "Electrical and control
> blockers" are resolved in `soc_pad_adapter.sv`: D+/D- now use `IE = ~txEnable`, so IE and OE
> are never asserted together, and while transmitting the SIE receives its own TX levels, so
> the disabled receivers' 0/0 cannot appear as an SE0 bus reset in `phy_rx`. The integrated
> design uses stock library pads and an **external** 1.5 kohm pull-up behind the pull-up
> control pad (bidir 35); the modified pull-up pad is not used. All other electrical blockers
> (3.3 V pad rating, differential receiver, drive impedance and slew, VBUS, ESD, board) are
> unchanged and remain external measurement/design obligations; see
> [usb_closure_report_20261127.md](usb_closure_report_20261127.md) section 9.

## Fixed-position, digital-only feasibility gate

The 2026-11-23 review assumes the 1x1 pad positions stay fixed and the core
and OCD SRAMs remain at 3.3 V. The user now permits an external 1.5-kilohm
pull-up and other board resistors, capacitors and inverters, but does not want
an external PHY or a new dedicated on-die PHY. Device class, power architecture
and laboratory access remain undecided. **Status: GPIO-based USB bring-up is
an authorized experiment, not yet proven functional or USB-compliant.** No RTL
or pad selection was changed by this review.

| Requirement | Evidence and status |
|---|---|
| Pad supply | The published [FD operating range](https://gf180mcu-pdk.readthedocs.io/en/latest/IPs/IO/gf180mcu_fd_io/conditions.html) is 4.5-5.5 V. The OCD library describes itself as [5-V pad / 3.3-V core](https://github.com/RTimothyEdwards/gf180mcu_ocd_io); its [published I/O range](https://raw.githubusercontent.com/RTimothyEdwards/gf180mcu_ocd_io/main/docs/specs/15_Operating_Conditions.csv) is also 4.5-5.5 V. These upstream pages require revision matching before sign-off. Neither establishes a 3.3-V I/O supply. |
| Fixed ring and supplies | FD and OCD `bi_24t`, `in_c` and `in_s` LEFs each list 75 x 350 um. Matching dimensions do not establish ring, pin, ESD or package compatibility. The current FD top ties VDD to DVDD; OCD selection alone does not establish a validated split-rail flow. |
| Differential receive | The current two single-ended pad outputs do not establish the differential sensitivity/common-mode behavior described below. An independently qualified implementation across required USB conditions is missing. |
| Attach pull-up | The [FD electrical table](https://gf180mcu-pdk.readthedocs.io/en/latest/IPs/IO/gf180mcu_fd_io/electrical.html) lists 80-210 kilohms for its input pull-up; the [OCD upstream table](https://raw.githubusercontent.com/RTimothyEdwards/gf180mcu_ocd_io/main/docs/specs/18_Electrical_Characteristics.csv) lists the same. This is far above the nominal 1.5-kilohm Full-Speed attach pull-up. An external resistor is now permitted but its circuit and voltage conditions remain unqualified. |
| Pad control and reset | Published FD and [OCD control tables](https://raw.githubusercontent.com/RTimothyEdwards/gf180mcu_ocd_io/main/docs/specs/09_Control_Pins1.csv) disallow simultaneous IE/OE, which the current USB adapter asserts during TX. Disabling IE without fixing receive/reset behavior is unsafe, as demonstrated below. |
| Transmit, VBUS and protection | USB drive levels, impedance, slew, 5-V VBUS handling, power sequencing, ESD and package/board effects have not been qualified. External passive components and inverters are permitted, subject to circuit review. |
| Protocol and lab | The six authenticated native sampling-witness cases remain blocked; class, power architecture, fabricated hardware and compliance lab are undecided. Directed packet tests are not electrical or USB-IF compliance evidence. |

Both PDK lanes contain FD and OCD pad views. On 2026-11-23 the existing
`usb_fd_rx_dc.spice` was rerun with installed ngspice 42 in
`deadhorse_mcu_perf`; it exited 1 at `m.xdp.x94.m0` with `could not find a
valid modelname`, before any sweep data. The wide-device/model-bin clue below
is not a proven root cause. No PDK model was altered.

The next step is to investigate GPIO-based digital operation and a board
circuit using the now-permitted external components. A new dedicated on-die
PHY and an external PHY are outside the requested scope. Full
[USB-IF specification and ECN](https://www.usb.org/document-library/usb-20-specification)
traceability, electrical verification and laboratory measurements remain open.

## Working GF180 example and what it establishes

The [Tiny Tapeout GF180 USB CDC device](https://tinytapeout.com/chips/ttgf0p2/tt_um_urish_usb_cdc)
has two user reports of successful enumeration and UART loopback. Its published
setup uses a 48-MHz clock and an **external 1.5-kilohm resistor** between
the pull-up control and D+; optional 68-ohm series resistors are recommended.
It is a useful proof that GPIO-based USB can work on GF180 hardware, not
evidence that this fixed pad ring, supply topology and controller meet USB
electrical compliance across all required conditions. The cited project and
its external resistor are now a relevant bring-up comparison.

An isolated digital prototype disables receiver IE while transmitting and
guards reset detection from the resulting artificial SE0. The first version
missed a host ACK at the minimum full-speed interpacket interval with a modeled
two-clock receiver-enable delay. A refined version passed 48 directed
SIE-level DATA/ACK combinations for modeled delays of zero to two clocks,
but missed ACKs at delays of four or more clocks in one stress case. It does
not cover complete chip-pad enumeration or actual pad recovery; reset entirely
hidden during transmission remains unobservable. No production RTL was changed.

The installed FD `bi_24t` Liberty views contain `IE`-to-`Y` rising timing for
`!CS&!OE&PAD`: across the sampled 3.3-V TT/SS/FF views, the largest table
entry is 5.001524 ns at SS 125 C 2.97 V, for 0.08-1 ns input slew and
0-0.5 pF output load. This is not a measured recovery bound: it omits control
path skew and sampling setup, and these Liberty views do not establish that
the FD I/O is specified to operate at 3.3 V.

An alternative to time-multiplexing the receiver is to use the two currently
spare bidirectional pads 38 and 39 as dedicated D+ and D- inputs, wired on
the board to the corresponding output-pad nets. This could keep each pad's
IE and OE mutually exclusive without a receive-enable turnaround interval.
An isolated prototype using the original emitted PHY passed 16 directed
DATA/host-ACK cases and listening-reset checks. A host reset overlapping
device transmission caused modeled contention; detection was demonstrated
only when reset persisted after release. Adapter changes and accessible
package connections are required; the option is not electrically qualified.
The FD `bi_24t` TT 3.30-V Liberty
view lists 3.563020 pF PAD capacitance per pin; this is not a guaranteed
device-plus-package-plus-board loading value. The extra pads and traces may
make USB loading or signal integrity unacceptable, so characterization and
board-level validation are still required.

An extended, isolated logical `chip_core` pad fixture also completed a
directed control-enumeration sequence with these sense pads and the original
emitted PHY: device and configuration descriptors, address and configuration
changes, lost-ACK retransmission, 19 DATA packets and 18 host ACKs. It used
the native SoC and firmware, approximately 110 ms connection debounce,
60 ms reset and 12 ms recovery. The first long-reset attempt exceeded the
fixture's original 250 ms deadline; the enlarged deadline passed. The model
does not instantiate physical IO cells or represent a real OS, package or
board and does not qualify USB electrical behavior.

An extended scratch-only fixture also booted native firmware and passed two
directed CDC bulk echo sessions through the real CPU/MMIO and USB FIFOs.
Each session checked duplicate OUT, lost IN ACK/replay, host ACK and an
empty-IN NAK; the second followed VBUS loss, reattachment and
re-enumeration. Pending-data interruption, real OS traffic and electrical
behavior were not tested in that fixture.

Another directed fixture interrupted an unacknowledged 16-byte CDC IN
replay by dropping VBUS during device transmission. After reattachment,
host bus reset and reconfiguration, an IN received NAK rather than stale
data; a later idle service reset and re-enumeration also passed. The test
does not identify which reset or configuration event flushed the pending
data and does not model physical pad timing.

The same isolated integration also passed service-reset interruption of an
unacknowledged 16-byte replay and, after host reset and re-enumeration, saw
no stale data. A fresh full packet then passed DATA0 ACK, DATA1 zero-length
packet retry/ACK and empty-IN NAK checks. Reset-flush attribution and physical
behavior remain unproven.

Additional scratch-only checks proved two-state combinational IE/OE
exclusivity for the output and separate-sense pads and passed 36 asynchronous
VBUS, service-reset, application-reset and software-disable scenarios against
the emitted native engine. The reset and VBUS gates released the outputs
with the USB clock stopped, but software disable did not take effect until
the clock resumed. Two firmware-driven chip-core scenarios also passed with
pad-control monitors. These tests use ideal digital timing and do not prove
physical glitch, metastability, reset recovery or electrical behavior. The
candidate patch and full provenance remain in the session's
`files/usb-rx-prototype/chip-gates/USB_GATE_REPORT.md`; no production RTL was
changed.

A second scratch candidate inverts pad 35 to control a hypothetical
3.3-V-powered, active-low-OE buffer feeding D+ through 1.5 kilohms. Its
formal control check, four-state high-impedance board model, nine active-TX
reset/VBUS cases, and two firmware-driven scenarios passed. The disabled
buffer's modeled output is genuinely high impedance; the off-power model
is an assumption, not measured hardware. Software disable still requires
the USB clock. The report and combined adapter patch are in the session's
`files/usb-rx-prototype/chip-buffer/BUFFER_REPORT.md`. This changes the
external pad-35 polarity and does not qualify 5-V D+/D- drivers, a buffer,
power sequencing, physical operation, or USB compliance.

A third scratch candidate shares each TX/RX pad, exposes the safety-gated
TX enable on pad 38, and masks receiver samples during TX and turnaround.
It passed focused safety and two firmware-driven scenarios using ideal board
paths. In a directed earliest-ACK sweep, 0-3 modeled recovery clocks passed
all 16 cases, while 4-6 clocks failed all 12 cases. For the tested phase,
only 82.920 ns elapsed from TX release to host ACK SOP; usable data before
SOP alone did not guarantee decoding. The real pad and board recovery time,
host/clock phase space and reset behavior remain unqualified; a reset entirely
hidden by TX cannot be observed. The board also needs direction-controlled
receive return paths, not a direct connection of the 5-V ASIC output to the
USB line. Patches, exact timing and limits are in the session's
`files/usb-rx-prototype/chip-turnaround/TURNAROUND_REPORT.md`. This candidate
requires a maintained vendor patch and regenerated sources; none were
applied to the checkout.

For comparison, the [base USB 2.0 specification mirror](https://www.alsa-project.org/files/pub/datasheets/usb/usb_20.pdf),
section 7.1.6.1, gives a 100 pF connector-level maximum for each line of a
full-speed upstream port with a detachable cable, including up to 75 pF
lumped at the transceiver and connector, and requires a D+/D- capacitance
difference of less than 10%. Two nominal 3.563020 pF pin values sum to 7.126040 pF per
line, before package, routing, ESD and connector effects; this is not a
measured total or proof of compliance. Applicability of the current official
specification and ECNs remains to be verified.

The [GF0p2 breakout guide](https://tinytapeout.com/guides/get-started-had-gf0p2/)
also describes 3.3-V operation and a variant with separate core and I/O
rails. Its power guidance is internally inconsistent about the upper voltage
limit. Its chip ROM identifiers lead to two pinned mux wrappers:
the [TTP2 FD GPIO implementation](https://github.com/TinyTapeout/tt-multiplexer/blob/30c3f44bcb23ffdad2c2f97edd4c4fe3fc6a87bf/rtl/tt_gf_gpio.v)
and the [TTPG OCD GPIO implementation](https://github.com/TinyTapeout/tt-multiplexer/blob/b6bed695c781cd293e38a0ac13641924ebdb24c2/rtl/tt_gf_gpio.v).
Their [pad configuration](https://github.com/TinyTapeout/tt-multiplexer/blob/30c3f44bcb23ffdad2c2f97edd4c4fe3fc6a87bf/ol2/tt_top/tt_gf_wrapper.v)
selects bidirectional 24-mA GPIO for `uio[0:2]`, so the USB pins use
`bi_24t` from the respective library. Both wrappers hold IE enabled in
bidirectional mode while passing through OE. The USB user reports do not
identify their precise chip variant, voltages, or measured electrical margins.
This is valuable silicon bring-up evidence, not a replacement for the selected
pad's specified limits, USB compliance, or Deadhorse ring review.

The existing Deadhorse adapter exposes D+, D- and a separate pull-up control
on bidirectional pads 33, 34 and 35 respectively, making that board topology
relevant to an authorized experiment: the Tiny Tapeout comparison connects
1.5 kilohms between pull-up control and D+. Deadhorse's pad 35 is actively
driven in both states: when low, that resistor loads D+ toward ground rather
than disconnecting it. Attach, detach, power-off and VBUS behavior require
review before treating that connection as a finished board circuit. Do not
claim compliance without pad voltage, power-off, ESD and measured
drive/termination analysis.

The current [pad adapter](../src/soc_pad_adapter.sv) maps D+/D- to bidir
33/34, pull-up control to bidir 35, qualified VBUS sense to input 6, and the
USB 48-MHz clock to input 8. [The fixed north pad order](pad_map.md#unchanged-physical-edge-order)
puts a DVSS pad between D+ and D-; bond wires, package and board parasitics
therefore need explicit characterization. The pad map is not a bond diagram.

## Electrical and control blockers

1. **FD-pad supply qualification.** The instantiated
   `gf180mcu_fd_io__bi_24t` is described by the
   [foundry documentation](https://foss-eda-tools.googlesource.com/gf180mcu-pdk/+/ab2b5bc5b6d108960544613fffad23c85bdbdef9/docs/IPs/IO/gf180mcu_fd_io/gf180mcu_fd_io__4_3.rst)
   as a 5-V IO. The published
   [operating-conditions table](https://foss-eda-tools.googlesource.com/gf180mcu-pdk/+/ab2b5bc5b6d108960544613fffad23c85bdbdef9/docs/IPs/IO/gf180mcu_fd_io/tables_clear/15_Operating_Conditions.csv)
   gives an I/O supply range of 4.5-5.5 V. Resolve whether authoritative
   documentation for the exact installed PDK supports these pads at 3.3 V.
   The existence of a 3.3-V Liberty view does not by itself establish
   supported electrical operation or USB compliance.
2. **IE and OE.** During USB transmission the adapter asserts OE while
   holding IE high. The foundry's published
   [control table](https://foss-eda-tools.googlesource.com/gf180mcu-pdk/+/ab2b5bc5b6d108960544613fffad23c85bdbdef9/docs/IPs/IO/gf180mcu_fd_io/tables_clear/09_Control_Pins1.csv)
   marks IE=1/OE=1 as disallowed. Its separate
   [driver](https://foss-eda-tools.googlesource.com/gf180mcu-pdk/+/ab2b5bc5b6d108960544613fffad23c85bdbdef9/docs/IPs/IO/gf180mcu_fd_io/tables_clear/12_Driver_Function.csv)
   and [receiver](https://foss-eda-tools.googlesource.com/gf180mcu-pdk/+/ab2b5bc5b6d108960544613fffad23c85bdbdef9/docs/IPs/IO/gf180mcu_fd_io/tables_clear/13_Receiver_Function.csv)
   truth tables do not state a combined-mode exception. Confirm applicability
   to this exact cell/revision with the PDK provider. No damage or specific
   failure mechanism is inferred.
3. **Changing IE is not a one-line fix.** The receiver truth table gives Y=0
   when IE=0. The native [SIE](../../hw/ip/deadhorse_mcu/hw/vendor/usb/rtl/sie.v)
   suppresses packet reception during TX, but
   [phy_rx](../../hw/ip/deadhorse_mcu/hw/vendor/usb/rtl/phy_rx.v) continues
   sampling both lines and checking SE0 for bus reset. Forcing both input
   outputs to zero during a sufficiently long transmission can therefore
   appear as a bus reset. Any safe direction change must account for reset,
   transmit/receive turnaround, real bus monitoring and the actual PHY.
   Other pad groups also hold IE high while their OE can be asserted; they
   require separate review but are outside this USB investigation.
4. **No independent FD rails.** Under `USE_POWER_PINS` the FD path in
   [chip_top.sv](../src/chip_top.sv) connects VDD to DVDD and VSS to DVSS.
   Do not attach separate 3.3-V and 5-V power sources to these tied nets.
   The existing top has an OCD library selector, but that is not proof of
   compatible pad geometry, ring supplies, ESD, power sequencing, PCB bonding
   or USB voltage levels. Keep `chip_top.sv` and template pad positions fixed.
   The user permits a 5-V I/O supply and external circuitry, but a library or
   supply change still needs compatibility review. A 5-V IO supply alone
   does not ensure compliant 3.3-V USB levels.

### 5-V pad alternatives and mixed-rail evidence

The [OCD library](https://github.com/RTimothyEdwards/gf180mcu_ocd_io) is
explicitly intended for a 5-V pad domain and a 3.3-V core domain. Its
selection in the existing top is a candidate for separate supplies, not a
demonstrated implementation of them. The installed FD and OCD views contain
`bi_24t`, programmable-drive `bi_t`, normal and Schmitt inputs (`in_c`,
`in_s`), and the analog signal pad `asig_5p0`. OCD additionally provides
`bi_a`, which exposes an analog node; it does not itself provide a USB
differential receiver. Neither bidirectional nor input-only cells establish
USB differential-receiver compliance. A 5-V output requires a separately
verified interface to the USB 3.3-V signaling domain.

The installed OCD 5.00-V Liberty view declares both VDD and DVDD as 5.00 V;
the 3.30-V view declares both as 3.30 V. More importantly, the
[upstream OCD TODO](https://github.com/RTimothyEdwards/gf180mcu_ocd_io/blob/main/TODO)
states that the digital-cell timing data remain from the original cells and
need recharacterization for the modified 3.3-V core-facing transistors and
level shifters. These views cannot be taken as characterized mixed-rail
timing. Upstream documentation and the installed PDK must be revision-matched
before drawing conclusions about the installed physical cells.

A comparison of the installed FD and OCD LEFs found matching 75 x 350 um
signal-pad outlines but different power-pin rectangle lists. FD `dvdd` lacks
a VDD pin and FD `dvss` lacks a VSS pin, whereas the corresponding OCD LEFs
have both. This does not by itself prove a physical incompatibility: ring
rail continuity, clamps, power pads, ground bonding, extracted connectivity,
LVS and sequence-dependent protection must be checked together. The current
single-domain PDN and FD selection cannot simply be powered with 5 V while
retaining the present 3.3-V core and SRAMs. The 1x1 RTL defines six DVDD,
eight DVSS, two VDD and two VSS pad instances; this is a useful starting
point for a split-rail design, not proof that the ring and package already
provide independent supplies.

The current [PDN configuration](../librelane/pdn/pdn_cfg.tcl) constructs a
single `CORE` domain from the configured primary rails and appends any
additional power or ground nets to the same `-secondary_power` argument.
Therefore merely adding DVDD and DVSS to the current lists is not a validated
split-rail implementation. Global connections, the separate I/O ring and
its grounds, core-grid connection, and extracted rail isolation need a
domain-aware flow and actual connectivity checks.

As an initial abstract-only check, the installed OCD LEF rectangles for
`bi_24t`, `in_c`, `in_s`, `asig_5p0`, `dvdd`, `dvss`, `vdd`, `vss`, and
`cor` show no same-layer contacts, including edge or point contacts, between
differently named power pins within each cell. For the eight non-corner cells
plus `fill1`, `fill5`, and `fill10`, all 121 ordered, unrotated left/right
edge abutments had same-layer contact for each matching supply pin and no
cross-net edge or point contact. This does not check the actual placed ring,
corner abutments, break cells, rotations, GDS-internal connections, ESD
clamps, bond wires, or extracted LVS.

## Why two GPIO receivers are not a differential receiver

The current PHY encodes J as sampled D+/D- = 1/0, K as 0/1, and also needs
SE0 and SE1. Both pad inputs are selected as CMOS; Schmitt mode would provide
hysteresis, not a voltage comparator between D+ and D-.

The [base USB 2.0 specification mirror](https://www.alsa-project.org/files/pub/datasheets/usb/usb_20.pdf),
section 7.1.4.1, requires a differential input receiver with at least 0.2 V
sensitivity when both inputs are in the 0.8-2.5 V common-mode range. The
current official specification and ECNs still need verification. Consider a
0.4-V differential signal, exceeding that sensitivity, first centered at
0.8 V and then at 2.5 V. To classify both polarities as J/K from two
independently thresholded GPIO inputs, each threshold would have to be
between 0.6-1.0 V for the first case and 2.3-2.7 V for the second. Those
ranges do not overlap. This illustrates a structural limitation of ordinary
monotonic single-ended thresholds, not a transistor-level measurement or a
formal USB-IF compliance test. A nominal enumeration test cannot close it.
The adapter also selects fast output slew and disables internal pulls; their
measured suitability for USB is unknown.

## Receiver reset experiment

[usb_rx_disable_tb.sv](../characterization/usb_rx_disable_tb.sv) instantiates
two current native receivers with packet reception disabled. After attachment,
one is driven to SE0 and the control remains on J. SE0 lasted 2,188 48-MHz
clocks, the duration of a nominal unstuffed 64-byte DATA packet including
sync, PID, CRC and EOP. Icarus 13.0 observed reset on the forced-SE0 receiver
after 2.990 us and for 2,045 sampled clocks; the J control had zero reset-high
clocks. Reset cleared 0.240 us after J was restored. Packet receive outputs
remained inactive. This tests the receiver logic only, not a real transmitter,
pad timing, complete integration or electrical operation.

Reproduce in the performance lane:

```powershell
.\tools\dev\wafer_shell.ps1 -Performance -Run 'set -e; out=$(mktemp /tmp/usb_rx_disable.XXXXXXXX); trap "rm -f -- $out" EXIT; iverilog -g2012 -s usb_rx_disable_tb -o "$out" asic/characterization/usb_rx_disable_tb.sv hw/ip/deadhorse_mcu/hw/vendor/usb/rtl/phy_rx.v; vvp "$out"'
```

The testbench SHA-256 is
`d74a96fd525e06d0f2c5c2a4ec4cb91d4ef3dfcbb77326f50c00895886766e46`;
the tested receiver hash is listed below.

## Transistor-level probe

[usb_fd_rx_dc.spice](../characterization/usb_fd_rx_dc.spice) is a deliberately
exploratory, nominal, static two-pad receiver sweep with 3.3-V tied supplies,
no package/PCB, no mismatch and a 0.2-V differential input. It is not a
compliance test and uses a supply outside the public FD IO table above.

The maintained deck now sets ngspice's global `.option wnflag=1` to select
MOS model bins by per-finger width. In ngspice 42, a W=120 um, NF=2 direct
PFET test succeeds with this option and fails with `.option wnflag=0`; placing
`wnflag` on the MOS instance is invalid. With the original, unmodified PDK
models, the maintained FD sweep now exits 0 and produces 18 points. Its
outputs differ at only two sampled common-mode points, and ngspice reports
`IKK too small` warnings. The 3.3-V FD I/O supply is outside the published
range, so this is not a qualified pad or USB result.

For comparison, a separate tied-5-V FD sweep using the same model files and
option produced 18 points with the same warnings; the two outputs differed
only at common modes of 1.4 V and 1.5 V. This is a nominal static model
experiment, not a PVT or electrical pass. Tying the ASIC pad supplies to
5 V would not establish safe compatibility with its 3.3-V logic or SRAMs.

An isolated OCD sweep with the same option and original PDK models also
produced 18 points, but needed gmin convergence recovery and returned
intermediate, identical outputs. A separate ramped-power transient aborted
on timestep errors with both default and Gear integration. These original
OCD experiments had the global-node binding problem described below, so
their outputs are not valid pad characteristics. Ngspice still returned
zero, so its output must be checked for aborted analyses and failed
measurements.
The maintained FD deck SHA-256 for the successful run is
`eebf82c6861d36e787d936471d01c2249f06f4cd4c1bd37ef4674a031cb0d6fc`.
No model files were changed. The running physical flow did not consume this
characterization deck.

The original deck was attempted in the existing `deadhorse_mcu_perf` lane with
ngspice 42, after the lane did not provide an installed `ngspice`:

```powershell
.\tools\dev\wafer_shell.ps1 -Performance -Run 'nix-shell -p ngspice --run "ngspice -b /workspace/asic/characterization/usb_fd_rx_dc.spice"'
```

**Historical result: BLOCKED, exit 1, no sweep results.** ngspice reports `could not
find a valid modelname` for `m.xdp.x94.m0`, a `pfet_06v0` MOS device. The
PDK pad netlist's X94 uses W=120 um, L=0.7 um and NF=2; the model card lists
WMAX=100.01 um. This is a relevant model-selection clue, not an established
root cause: NF/bin interpretation and subcircuit expansion need investigation.
The installed model was not patched and no voltage, current, timing or PVT
result was produced in that attempt. Obtain a validated simulator/model combination or
documented provider-approved model treatment before interpreting results.
The available ff/ss sections also use the `nfet_06v0_t` and `pfet_06v0_t`
models; selecting those names alone does not prove complete IO PVT coverage.

On 2026-11-23, isolated ngspice 42 operating-point diagnostics used the
same nominal model library and `pfet_06v0_dss`, L=0.7 um and NF=2. W=60 um
exited 0; W=120 um exited 1 with the same missing-valid-model error. The
selected `pfet_06v0.0` card specifies WMAX=100.01 um. This strongly supports
a width/bin-selection issue; it does not establish how the foundry intends NF
and W to be interpreted, or justify replacing the installed device with a
different width. No electrical USB qualification follows from this
component-level diagnostic.

An isolated nominal OCD `bi_24t` receiver probe at 3.3-V core / 5-V I/O,
with the unmodified installed OCD netlist, also exited 1 before its DC sweep:
`m.xdp.x28.x4.xm18.m0` has W=120 um, L=0.7 um, NF=2 and the same missing-valid-
model error. The input deck SHA-256 was
`7d64ef37113af118e2eabe177f99347d7ed09c7c0fd2ebe1043ea51d46e5cf04`;
the OCD SPICE SHA-256 was
`b2f09400e286a12bd8741a441320add35636ca78a1c3ac2cb46ece3942894667`.
Thus changing from FD to OCD does not by itself fix this simulator/model
combination. This is not a measured result for either pad.

Further isolated tests of the same installed nominal model showed that a
direct MOS instance at W=120 um, L=0.7 um, NF=2 also fails automatic model
selection; adding `wnflag=1` as an instance parameter reports an unknown
parameter. The global option described above is different.
Naming the existing `pfet_06v0.0` model explicitly produced a DC operating
point without changing W or NF. At one nominal bias, a separate comparison
gave equal printed currents for automatic and explicit bin selection at
W=60 um/NF=2 (10.13140 mA each); the explicitly selected W=120 um/NF=2
device printed 20.27844 mA. The full model dump also includes
`<<NAN, error = 7>>` fields; their significance is unverified. These isolated
results are not a validated workaround or pad characterization. An
[upstream GF180 I/O issue](https://github.com/google/globalfoundries-pdk-libs-gf180mcu_fd_io/issues/11)
also cautions that the foundry CDL is not directly an ngspice simulation
netlist; it does not establish a fix for this installed model.

For further diagnosis only, a **scratch copy** of `sm141064.spice` was changed
to select `pfet_06v0.0` explicitly inside the PFET wrapper. Device geometries
and the installed PDK were not changed. With that unvalidated copy, ngspice
completed 18 nominal DC points with a 200-mV differential input and reported
`IKK too small` warnings. The FD probe tied both supplies to 3.3 V, outside
the published I/O operating range; in this experiment its two output values
differed only at the 1.0- and 1.1-V common-mode points. The separate OCD
3.3-V-core/5-V-I/O probe needed gmin convergence recovery and produced
intermediate, identical outputs, so it is inconclusive. Neither result is a
qualified pad characteristic or proof of USB pass/failure. The modified
model copy SHA-256 is
`7799538df4763067c5ff1d7999f2674d218f62eb1ba6e5e9068d1504f49aeb0`;
the FD and OCD deck SHA-256 values are respectively
`82d7d2bad6e6240a088be67afd633b17a0262bb8c4340e94230046c7e1f25dce`
and `cd021544297de0ce8b8f1159c20475ae0e9166b7b9d88fe83ec76fba5e5e067a`.
An exploratory 0-to-5-V OCD input sweep using the same forced bin also
produced intermediate outputs and required gmin stepping, while a separately
simulated internal core-voltage inverter appeared to switch. Subsequent
expanded-netlist inspection showed its global ground had floated, so neither
observation qualifies the OCD pad model.

### OCD mixed-rail ngspice binding diagnosis

The installed OCD SPICE netlist declares `VDD`, `VSS`, `DVDD` and `DVSS`
as `.GLOBAL` nodes. Ngspice 42 applies those names globally even inside
helper subcircuits whose `VDD`/`VSS` formal pins are meant to be connected
to the I/O rails. In the original scratch decks, global VSS and DVSS were
also left floating. Connecting those grounds fixed an isolated inverter and
allowed a power-ramp receiver transient to finish, but did not fix the
incorrect nested supply binding. Expanded netlist output showed a 5-V
`io_inv_2` instance bound to 3.3-V global VDD rather than its passed DVDD.

For diagnosis only, an isolated copy removed the 20 supply `.GLOBAL`
directives, leaving the installed PDK untouched. The expanded instance then
used DVDD as intended. At nominal 3.3-V core / 5-V I/O, a 15-kilohm,
10-pF test load on `bi_24t` reached 4.996 V high and approximately zero
low; the original globally bound model gave 3.296 V high and approximately
0.5 mA back into the core source. The corrected-copy receiver ramp
completed, producing low at 0/1 V and high at 2/3/5 V input. In an
18-point 200-mV differential static sweep, its separate outputs differed
only at common modes 1.4 and 1.5 V. Both analyses still reported
`IKK too small` warnings; the DC run used dynamic gmin stepping. These
isolated, nominal modified-netlist experiments are not foundry-qualified
models, PVT qualification, USB compliance, or proof that the physical pad is
safe.
The experimental copy SHA-256 is
`449ab32a44b8109e9e39b09cb62e5bdea732c26f448081caeb501fa6e7a0c5f9`;
decks and logs are in the session's `files/usb-ocd-local-rail-*`.

Two further diagnostic DC points use the same modified copy: SS at 125 C,
2.97-V core / 4.5-V I/O distinguished the two polarities only at common
modes 1.3 and 1.4 V; FF at -40 C, 3.63-V core / 5.5-V I/O did so only at
1.5 and 1.6 V. Nominal Schmitt mode distinguished only 1.7 and 1.8 V on
the upward sweep; hysteresis and downward sweeps are not characterized.
These are illustrative model experiments, not a complete PVT/mismatch
qualification. The installed OCD netlist uses the same `io_in` receiver
subcircuit in `bi_24t`, `bi_t`, `bi_a`, `in_c`, and `in_s`; the input-only
cells select normal or Schmitt mode. Selecting a differently named pad
therefore does not itself supply a differential receiver.

With OE held low, a 1-ns IE rise and a stable 3.3-V pad input, the
experimental modified-netlist IE-to-Y 50% delays were 1.68 ns nominal,
2.80 ns SS/hot/low-supply and 1.13 ns FF/cold/high-supply, with a 0.5-pF
Y load. Separately applied 1-ns input edges gave 1.18/1.12 ns nominal,
1.92/1.71 ns SS and 0.82/0.81 ns FF for falling/rising PAD-to-Y delay.
The simulations retained `IKK` warnings. They exclude OE release, the
board return buffer and enable skew, output loading beyond the fixed model,
and the full voltage/temperature/process/mismatch space. They do not prove
the shared-pad recovery bound.

Another exploratory transient compares the data pad's OE with a second
pad exporting the same control. Both use the modified OCD netlist above,
a 1-ns core control edge, a 4-pF status load, and a 500-ohm load to half
the I/O supply plus 10 pF on the data pad. At nominal 3.3/5 V and 27 C,
the data-pad voltage crossed 3.75 V 1.900 ns after control rise and
6.187 ns after control fall; the status voltage crossed 2.0 V on rise
after 2.083 ns and 0.8 V on fall after 2.268 ns. At 3.63/5.5 V and
-40 C, the corresponding delays were 1.256, 5.737, 1.380 and 1.532 ns.
These crossings are not measurements of the exact high-impedance instant;
they highlight a potential overlap, not a guaranteed non-overlap interval.
The SS/125 C run failed to converge even with increased gmin, and all
successful runs reported `IKK` warnings. The session decks and logs are
`files/usb-ocd-local-rail-skew*`. Add independently bounded non-overlap
and test both directions; complementary control alone is not sufficient.

A separate nominal transient used the same modified model, inverse IE/OE,
a 10-pF pad load, and an ideal 25-ohm return driver arbitrarily enabled
15 ns after OE's falling midpoint. With a transmitted high followed by a
returned low, internal Y crossed half the core supply 16.54 ns after OE
fell; it remained high before the return driver was enabled. This is not
a model or timing guarantee for the proposed board buffer, and it retains
the `IKK` warnings. See `files/usb-ocd-local-rail-return.spice` and its log.

The same exploratory 15-kilohm/10-pF output test gave 4.493 V high at the
SS/hot/low-supply point and 5.497 V at the FF/cold/high-supply point. This
light-load test is not a USB transmitter load or a power-off test, but it
reinforces that a 5-V I/O supply cannot be connected directly to a USB
line on the assumption that the pad outputs 3.3 V.

An additional nominal DC diagnostic modeled both unpowered rails as
1-megohm loads to ground and applied 3.3 V to the pad with OE and IE low.
The experimental corrected-node netlist drove DVDD to 2.69 V and drew about
159 microamps from the pad source; the modeled core rail stayed near zero.
Gmin stepping was needed. This is not a measured power-off current or a
model of the complete chip and its regulators, but it shows why an external
host can back-power the pad rail and why loss-of-I/O-power behavior cannot
be assumed safe.

Input SHA-256:

| Input | SHA-256 |
|---|---|
| Original sweep deck, before adding the global option | `e3aa09d9eeec34361995e7f9170775dd9d472b04d4f05c49de1b99d01c2d5fd1` |
| FD IO SPICE | `710732fd6a69e165caa2c29e4cdf81b11af41da32705fcd860b7ecfb09630dd1` |
| `sm141064.spice` / `sm141064.ngspice` | `69a7ab877344a6d477fdd11440457f64e7ad88a624504a737a161da463de8bc8` |
| `design.ngspice` | `7e222f050318388f37543a64fbd0be55cc15e4b93f57501a09f7c159c4c9e561` |
| Pad adapter | `2146105704651ea897950db02aef9ef7b8371f9c9de04e6a754e22791f17bc1f` |
| Physical top | `fe6019f5e105d83fbe2979796fa55e2620c11ef159c12982f5fdb01a863f43e5` |
| Native `phy_rx.v` | `3077a06565d11d6f70a2c51dca329e7c6883f39904b8f0c2dd2077e0550e42fe` |
| Native `sie.v` | `af9b3bbb9fcd4e863585a737b6af22b17e79f5231e24fffd7ff8f5fff670fa28` |

The PDK path resolved to Ciel revision
`792ef67037d74c8c51811eab3ce23cf793491296`. Native digital integration
remains partial; the six authenticated sampling witnesses and full acceptance
remain blocked as recorded in the
[integration status](../../hw/ip/deadhorse_mcu/docs/deadhorse-asic-integration-status.md).
Historical tests, old layout, and this attempted SPICE run do not qualify the
current chip.

## Safe implementation route

An external non-PHY digital-buffer candidate for a 5-V OCD output domain is
the [SN74LVC2G125](https://www.ti.com/lit/ds/symlink/sn74lvc2g125.pdf),
powered from 3.3 V: its inputs tolerate 5.5 V and its two outputs have
active-low enables. A spare ASIC output would have to control those enables,
with a default-disabled bias and independently safe VBUS/power-off behavior;
the candidate separate-sense pads would monitor the USB-side lines. This is
only a circuit direction, not a finished schematic or a qualified USB
transmitter. Select output series resistance from worst-case measured or
simulated drive, loading and slew, and check its powered-off characteristics,
control timing and ESD. It does not fix the GPIO differential-receiver gap.
This buffer cannot simply be inserted into the existing separate-sense
prototype: the ASIC's shared TX-enable is not exported to a physical pad,
and pads 38/39 are already consumed by sensing. A separate, safe TX-enable
signal and its pad allocation are required, or an independently verified
turnaround architecture must free a pad. Preserve the existing peripheral
and reset interfaces; no pad is silently reassigned.

For the shared-pad scratch option, one possible board experiment uses two
channels of this part for ASIC-to-USB and two for USB-to-ASIC, with their
enables controlled in opposite directions from pad 38. The return buffers
must be high-impedance before the 5-V ASIC pad drives. The datasheet permits
0-5.5 V on a **three-state** output and specifies `Ioff` at VCC=0; it limits
an actively driven output to 0-VCC. At 3.3 V +/- 0.3 V and -40 to 125 C,
its reported maximum A-to-Y delay is 5.3 ns, enable 5.7 ns, and disable
5.6 ns under the datasheet's test conditions. Input VIH/VIL are 2.0/0.8 V,
so these ordinary digital buffers do not meet the differential-receiver
requirement merely by being inserted. The two directions need verified
break-before-make, default-off bias, power-sequencing and per-corner timing;
opposite nominal enables alone do not prove contention-free operation.
The same buffer's recommended input transition limit at 3.3 V +/- 0.3 V
is 10 ns/V; weak pulls may eliminate a digital high-impedance state while
producing a slow, invalid analog input transition. Its recommended input
maximum is 5.5 V, so a 5.5-V I/O rail leaves no recommended-operating
margin for overshoot.
This remains a conceptual circuit, not a qualified schematic.

A scratch four-state model of the current shared-pad adapter and delayed
board buffers found overlapping drivers and floating TX inputs even in
four cases that decoded native SIE packets; a different modeled skew
corrupted SYNC in four cases. A synthetic staged preclaim/tail sequence
avoided observed overlap in its 16 normal-transition cases, but it does not
implement or test the necessary full native waveform retiming. Nine
active-transfer reset/VBUS cases also exposed a temporarily enabled TX
buffer after the ASIC released its inputs. These are bounded digital
results, not physical timing or protocol qualification. The circuit
contract, tests and input fingerprints are in session
`files/usb-rx-prototype/chip-turnaround/board-contract/BOARD_REPORT.md`.

A further scratch stage delays the complete sampled TX waveform and
provides a one-clock direction lead and tail. A synchronous induction
proved the stage's sampled alignment and control relationships; 20 sampled
native-SIE transactions passed through the delayed digital board model.
This does not prove asynchronous or analog behavior. In a separate
readiness sweep, 150- and 200-ns modeled RX make delays missed the first
ACK; a 100-ns pass occurred despite RX being off at SOP and is not a
safe timing bound. All nine active-transfer reset/VBUS cases retained an
enabled board TX output briefly after the ASIC released its input.
Independent BOARD_OK restoration could also resume stale TX unless it
reset the USB engine. Nothing is integrated into the maintained vendor
chain or ASIC. See session
`files/usb-rx-prototype/chip-turnaround/staged/STAGED_REPORT.md`.

In a subsequent scratch supervisor model, driving the existing USB service
reset input on board-health loss prevented stale replay in 48 sampled
abort/restart cases, but enabled TX-buffer inputs could still be unknown
while the ASIC pads were released. A 1-ns health fault was missed by the
assumed supervisor; fail-low behavior and actual fault capture are not
implemented. Of 24 sampled native-SIE transactions, all met the modeled
2-6.5-bit device-response interval, with only 39.778 ns minimum sampled
upper margin. Four longer RX-recovery cases failed. The model omits the
physical connector and board, so these are not compliance results.

An ideal RC simulation illustrates why a weak pull alone is insufficient:
10 kilohms and 10 pF from 3.3 V reached 0.8 V after 141.7 ns and remained
at 3.120 V after 5.6 ns; the local slew around 0.8 V was approximately
125 ns/V. This is not a buffer or pad model. The detailed contract and
limitations are in session
`files/usb-rx-prototype/chip-turnaround/pull-supervisor/REPORT.md`; the
separate ngspice log is `files/usb-rc-pull-ngspice.log`.

A possible discrete differential-receiver experiment, without a dedicated
USB PHY IC, is a 3.3-V-powered
[TLV3501 comparator](https://www.ti.com/lit/ds/symlink/tlv3501.pdf) across
D+ and D-, returning its logic output on spare pad 39 while pads 33/34
return single-ended states. Its Rev. E datasheet specifies 2.7-5.5 V
operation, 6-mV typical hysteresis and a 25 C, VCM=0 input-offset maximum
of 6.5 mV. Its 7-ns maximum propagation delay at 20-mV overdrive is
characterized, not production-tested, under the stated test conditions.
The receiver RTL would have to use synchronized differential data for J/K
while retaining separate SE0/SE1 detection, and account for reconvergence
and transitions; it does not currently have that interface. Simply
prioritizing equal GPIO readings as SE0 or SE1 is insufficient: both GPIO
readings can agree even when a valid differential signal is present. For
example, the nominal corrected-node DC sweep returned two lows at 0.9 V
on D+ and 0.7 V on D-, a 200-mV differential at 0.8-V common mode.
It also returned two lows at 0.7 V on D+ and 0.5 V on D-, an SE0-level
pair with the same differential polarity. Thus those GPIO outputs plus
only the sign of a differential comparator cannot distinguish these two
static examples. See the session `usb-ocd-local-rail-se0-ambiguity` deck
and log; they retain the model limitations above.
The single-ended state detector and its interaction with the differential
receiver need their own qualified thresholds and timing. Comparator
inputs are supply-clamped, so external signals with its supply off require
an explicit safe power-off and protection design. Input common-mode,
offset across all conditions, loading, ESD, timing, board behavior and USB
electrical requirements still need qualification. This is a candidate
analog front end, not a finished receiver or compliance claim.

For further feasibility work, two additional single-ended comparators and
a separately qualified reference might distinguish static SE0 from the
minimum differential signal: in an idealized millivolt model, each
threshold between 0.8 V and 0.9 V classifies both inputs at or below 0.8 V
as SE0, while at least one input exceeds the threshold for a 200-mV signal
at 0.8-2.5 V common mode. A nominal 0.85-V threshold leaves less than
50 mV for total threshold, offset, hysteresis and noise error. The
scratch `files/usb-se0-threshold-envelope.py` checks the sampled static
boundary cases, including failures beyond the envelope. This does not
establish a realizable PVT guarantee, safe power-off, SE1 handling, or
dynamic operation. USB 2.0 section 7.1.4.1 also requires rejecting a
transient false SE0 for up to 14 ns during full-speed transitions.

1. Qualify an applicable 3.3-V FD operating condition or the OCD 5-V-pad /
   3.3-V-core route, and resolve the IE/OE restriction; independently validate
   the PDK/SPICE model combination and split-rail timing if used.
   Derive full acceptance limits and measurement conditions from the current
   [USB-IF USB 2.0 specification and ECNs](https://www.usb.org/document-library/usb-20-specification).
2. If a legal GPIO option remains, measure receive behavior across common
   mode, differential polarity, single-ended states and supported PVT and
   mismatch; measure transmit levels, loading, impedance, slew, jitter,
   attach/turnaround, back-power and reset. Include the real package, board,
   connector, host loads and low-capacitance ESD. Clearly report model gaps.
3. An actual USB receiver architecture needs a differential comparator for
   J/K **and** single-ended detection for SE0/SE1. Study access to the existing
   two pads, ESD and output drive, comparator common-mode/offset/noise, 48-MHz
   sampling, revised PHY interface, power sequencing and extracted-layout
   verification. Custom analog, pad/ring modifications and protected-top
   changes require separate approval and are not implemented here.
4. Design a switched 1.5-kohm D+ pull-up and safe 5-V VBUS sensing, and
   select series resistance from actual measurements and USB load conditions,
   not the IO cell's nominal current rating. Validate CDC/RDC, complete the
   missing native sampling witness, then perform current-source synthesis,
   physical checks and qualified board/silicon tests. USB-IF compliance needs
   the applicable test procedures and appropriate lab evidence. No external
   PHY is silently substituted.

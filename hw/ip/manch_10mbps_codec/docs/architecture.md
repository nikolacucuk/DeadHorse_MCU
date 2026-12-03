# `manch_10mbps_codec` Architecture

## Scope and evidence boundary

This module implements digital Manchester symbol conversion for a nominal
10 Mb/s bit stream. It is a reusable research component, not a complete
10BASE-T physical layer or Ethernet MAC. There is no electrical line model,
analog front-end, clock/data recovery, link pulse handling, preamble/SFD,
frame CRC/FCS, MAC filtering, buffering, isolation, transformer, pad wrapper,
or board integration.

The choice follows the workspace feasibility note: direct-GPIO 10BASE-T
remains blocked on electrical evidence. The codec's logic-level `tx_line_o`
is not a voltage or differential-drive specification, and `rx_line_i` is not
a raw-PHY receiver implementation.

## Clocks and bit mapping

`CLOCKS_PER_BIT` defaults to 4. At a 40 MHz `clk_i`, each bit cell is 100 ns
(10 Mb/s), with each Manchester half-cell lasting two clock cycles. The
parameter must be a multiple of four and at least four. Clock generation,
frequency tolerance, and timing closure are outside this module.

The IEEE 802.3 bit convention is used:

| Input bit | First half-cell | Second half-cell | Mid-cell edge |
|---|---|---|---|
| 0 | high | low | falling |
| 1 | low | high | rising |

TX and RX transfer one bit per bit cell; neither interface adds Ethernet
packet framing.

## TX

`tx_valid_i && tx_ready_o` accepts one bit. `tx_last_i` marks its final bit.
The first and second half-cells are emitted for exactly
`CLOCKS_PER_BIT / 2` clock periods each. `tx_enable_o` remains high while a
symbol is active and drops at the end of the last symbol. The idle line level
is low; this is only an internal logic convention, not a 10BASE-T idle or link
pulse definition.

For a non-final bit, the next bit must be available at the next bit boundary.
If it is not, the current symbol completes and `tx_abort_o` pulses; there is
no hidden buffering or stall insertion.

## RX

`rx_active_i` and `rx_line_i` are synchronous to `clk_i`. The assertion edge
of `rx_active_i` marks the first bit-cell boundary. The receiver samples each
half-cell at its center and accepts only opposite-level pairs. Valid bits
produce a one-cycle `rx_bit_valid_o` pulse. An invalid pair or a truncated
cell produces `rx_error_o`; `rx_frame_end_o` pulses when `rx_active_i` falls.

There is no RX backpressure. Clock recovery and synchronization of an
asynchronous GPIO are not implemented. An eventual line front-end must
provide a correctly sampled, aligned input and ensure the downstream consumer
can accept each decoded bit.

## Verification

- Cocotb checks IEEE polarity, exact TX half-cell timing, consecutive TX bits,
  TX underrun abort, valid RX symbols, malformed symbols, and truncated RX.
- The SymbiYosys harness checks idle/abort safety and RX pulse exclusivity and
  covers TX/RX activity and error/end events.
- The SV smoke bench independently checks one transmitted symbol.

These are digital-block checks only. They do not prove complete Ethernet
functionality, analog performance, link interoperability, or standards
compliance.

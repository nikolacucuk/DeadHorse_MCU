# Ethernet Codec Formal Checks

Run from this directory:

```sh
sby -f manch_10mbps_codec_formal.sby
```

`safety` checks that the TX line is idle-low when disabled, TX aborts end in
idle, and RX valid/error pulses are mutually exclusive and correctly gated by
an active symbol stream. `covers` seeks TX activity, TX underrun, valid RX,
malformed RX, and frame-end traces.

These are bounded digital-control properties. They do not prove a full
Ethernet protocol, clock recovery, analog behavior, or 10BASE-T compliance.

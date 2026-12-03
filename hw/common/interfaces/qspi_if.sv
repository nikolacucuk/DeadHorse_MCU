//------------------------------------------------------------------------------
// qspi_if — Quad-SPI die-boundary interface.
//
// Groups the pad signals for one Q-SPI cardinal link (one direction of
// inter-die mesh connectivity).  Each cardinal instantiates one qspi_if
// object; the bridge module (qspi_flit_bridge) drives it from the logic
// side via the `bridge` modport; the pad-ring wrapper drives it from the
// external side via the `pad` modport.
//
// Signal conventions:
//   rx_*  — incoming serial stream (this die is SPI slave relative to
//            the adjacent die that is the SPI master for this direction).
//   tx_*  — outgoing serial stream (this die is SPI master, generating
//            sclk / cs_n and driving io_out).
//   tx_oe — output-enable for the four bidirectional IO pads; active-high.
//            In simplex-TX-only configurations (ASIC bidir pad ring) the
//            pad's OE input is driven by tx_oe rather than hardwired.
//
// Yosys compatibility note:
//   Parameterised-type interface ports are unsupported by yosys.  This
//   interface carries no parameterised types; it uses only fixed-width
//   `logic` signals, matching the pattern established in rv_if.sv and
//   rv_flit_if.sv.
//------------------------------------------------------------------------------
interface qspi_if;

    // ── Slave-RX side (driven by adjacent die / external master) ─────────
    logic        rx_sclk;   // SPI clock, captured on rising edge (CPOL=0)
    logic        rx_cs_n;   // chip-select, active-low
    logic [3:0]  rx_io;     // quad data lines (io0=MOSI, io1=MISO, io2=WP#, io3=HOLD#)

    // ── Master-TX side (driven by this die) ───────────────────────────────
    logic        tx_sclk;   // SPI clock output to adjacent die
    logic        tx_cs_n;   // chip-select output to adjacent die, active-low
    logic [3:0]  tx_io;     // quad data lines driven to adjacent die
    logic [3:0]  tx_oe;     // output-enable per data line (active-high)

    // ── Bridge modport (qspi_flit_bridge view) ────────────────────────────
    // Bridge reads the RX side (driven by external pads) and writes the TX side.
    modport bridge (
        input  rx_sclk,
        input  rx_cs_n,
        input  rx_io,
        output tx_sclk,
        output tx_cs_n,
        output tx_io,
        output tx_oe
    );

    // ── Pad modport (chip-top / pad-ring view) ─────────────────────────────
    // The pad-ring wrapper presents external inputs as outputs to the interface
    // and collects outputs from the bridge as inputs.
    modport pad (
        output rx_sclk,
        output rx_cs_n,
        output rx_io,
        input  tx_sclk,
        input  tx_cs_n,
        input  tx_io,
        input  tx_oe
    );

    // ── Monitor modport (snoop without driving) ────────────────────────────
    modport monitor (
        input rx_sclk,
        input rx_cs_n,
        input rx_io,
        input tx_sclk,
        input tx_cs_n,
        input tx_io,
        input tx_oe
    );

endinterface

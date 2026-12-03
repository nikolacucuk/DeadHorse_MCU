//------------------------------------------------------------------------------
// uart_if — UART full-duplex pair interface.
//
// Groups a single 8N1 UART TX/RX pad pair.  Used to connect the UART
// flit-bridge (uart_flit_bridge) or telemetry transmitter (uart_telemetry)
// to the pad-ring wrapper without exposing two separate scalar signals at
// every module boundary.
//
// The interface is direction-neutral: `tx` is an output of the module that
// *drives* the transmit pin and `rx` is an input from the receive pin.
// Modports define the correct direction for each role:
//
//   `link`  — the hardware module that produces TX and consumes RX.
//   `pad`   — the pad-ring wrapper that routes TX to the output pad and
//              forwards the input pad into RX.
//   `monitor` — snoop-only, no driving.
//
// Yosys compatibility: only fixed-width `logic` signals, no parameterised
// types.
//------------------------------------------------------------------------------
interface uart_if;

    logic tx;   // serial transmit line (idle = logic 1)
    logic rx;   // serial receive  line (idle = logic 1)

    // ── Module (link) modport ──────────────────────────────────────────────
    modport link (
        output tx,
        input  rx
    );

    // ── Pad-ring modport ───────────────────────────────────────────────────
    modport pad (
        input  tx,   // pad receives TX from the module
        output rx    // pad drives RX into the module
    );

    // ── Monitor modport ────────────────────────────────────────────────────
    modport monitor (
        input tx,
        input rx
    );

endinterface

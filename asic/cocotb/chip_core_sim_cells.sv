// Test-only functional stand-in for the GF180 integrated clock-gate cell
// referenced by the generated Ibex ClockGate wrapper. This simple AND model
// supports core-level simulation; it is not a glitch, timing, power, or
// physical model and must not replace the PDK cell in an ASIC netlist.
module gf180mcu_fd_sc_mcu7t5v0__icgtp_1 (
    input wire CLK,
    input wire E,
    input wire TE,
    output wire Q
);
    assign Q = CLK & (E | TE);
endmodule

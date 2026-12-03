// Functional simulation model for the four pinned GF180 OCD SRAM macros.
//
// This model is for simulation/lint manifests only. ASIC synthesis uses the
// PDK black-box/LEF/GDS/Liberty views registered in macros_3v3.yaml.
// Synchronous single-port model: active-low CEN enables one rising-edge
// access; GWEN low writes selected active-low WEN bits, otherwise Q reads A.
// Memory and Q are intentionally not reset, matching the SRAM service contract.
`default_nettype none

module gf180mcu_ocd_ip_sram__sram1024x8m8wm1 (
    input  logic       CLK,
    input  logic       CEN,
    input  logic       GWEN,
    input  logic [7:0] WEN,
    input  logic [9:0] A,
    input  logic [7:0] D,
    output logic [7:0] Q
`ifdef USE_POWER_PINS
    , inout wire VDD
    , inout wire VSS
`endif
);
    logic [7:0] mem [0:1023];

    always_ff @(posedge CLK) begin
        if (!CEN) begin
            if (!GWEN) begin
                for (int bit_index = 0; bit_index < 8; bit_index++) begin
                    if (!WEN[bit_index])
                        mem[A][bit_index] <= D[bit_index];
                end
            end else begin
                Q <= mem[A];
            end
        end
    end
endmodule

`default_nettype wire

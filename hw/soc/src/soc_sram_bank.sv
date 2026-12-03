// Four 1024 x 8 GF180 OCD SRAM lanes form one synchronous 1024 x 32 bank.
//
//  address, enable, write  --->  [lane0 lane1 lane2 lane3] ---> read_data
//  write_mask[3:0]         --->  one active-low bit mask per byte lane
//
// The storage is not reset. Read data is produced after the enabled rising
// edge; it is not meaningful as a write response. No controller is implied.
// Controller byte enables are active high; each macro's active-low WEN is
// replicated across its eight bits so one BE bit selects exactly one lane.
`default_nettype none

module soc_sram_bank (
`ifdef USE_POWER_PINS
    inout wire VDD,
    inout wire VSS,
`endif
    input  wire        clk,
    input  wire        enable,
    input  wire        write,
    input  wire [9:0]  address,
    input  wire [3:0]  write_mask,
    input  wire [31:0] write_data,
    output wire [31:0] read_data
);
    // Explicit lane instances keep placement/power hookups stable and make
    // the 32-bit word-to-four-physical-byte mapping auditable at integration.
    gf180mcu_ocd_ip_sram__sram1024x8m8wm1 lane0 (
        .CLK(clk), .CEN(~enable), .GWEN(~write), .WEN({8{~write_mask[0]}}),
        .A(address), .D(write_data[7:0]), .Q(read_data[7:0])
`ifdef USE_POWER_PINS
        , .VDD(VDD), .VSS(VSS)
`endif
    );
    gf180mcu_ocd_ip_sram__sram1024x8m8wm1 lane1 (
        .CLK(clk), .CEN(~enable), .GWEN(~write), .WEN({8{~write_mask[1]}}),
        .A(address), .D(write_data[15:8]), .Q(read_data[15:8])
`ifdef USE_POWER_PINS
        , .VDD(VDD), .VSS(VSS)
`endif
    );
    gf180mcu_ocd_ip_sram__sram1024x8m8wm1 lane2 (
        .CLK(clk), .CEN(~enable), .GWEN(~write), .WEN({8{~write_mask[2]}}),
        .A(address), .D(write_data[23:16]), .Q(read_data[23:16])
`ifdef USE_POWER_PINS
        , .VDD(VDD), .VSS(VSS)
`endif
    );
    gf180mcu_ocd_ip_sram__sram1024x8m8wm1 lane3 (
        .CLK(clk), .CEN(~enable), .GWEN(~write), .WEN({8{~write_mask[3]}}),
        .A(address), .D(write_data[31:24]), .Q(read_data[31:24])
`ifdef USE_POWER_PINS
        , .VDD(VDD), .VSS(VSS)
`endif
    );
endmodule

`default_nettype wire

// Four 1024 x 32 banks form one synchronous 4096 x 32 (16 KiB) SRAM array.
//
//  bank_select[1:0] --+--> enable only bank0 | bank1 | bank2 | bank3
//  address[9:0]  -----+--> every bank (word within the 4-KiB bank)
//  write/mask/data ---+--> every bank (inert unless that bank is enabled)
//
//            +------- bank0 (lane0..lane3) --Q--+
//  enable -->+------- bank1 (lane0..lane3) --Q--+--> read_bank mux --> read_data
//            +------- bank2 (lane0..lane3) --Q--+         ^
//            +------- bank3 (lane0..lane3) --Q--+         |
//                                  read_bank <= bank_select on enabled edge
//
// Byte address bits [13:12] select the bank and [11:2] the word, so each bank
// is a contiguous 4-KiB window. Exactly one bank (four 1024x8 macros) can see
// an active-low CEN per access; the others stay deselected. Explicit bank0..
// bank3 instances, rather than a generate loop, keep the hierarchical macro
// paths (<array>.bankN.laneM) deterministic for ASIC placement and audit.
// The caller owns the protocol: enable/bank_select/address/write/data must be
// stable around the enabled rising edge, which this block does not check.
// Storage is not reset; read_data is meaningful only after an enabled read.
`default_nettype none

module soc_sram_array (
`ifdef USE_POWER_PINS
    inout wire VDD,
    inout wire VSS,
`endif
    input  wire        clk,
    input  wire        enable,
    input  wire [1:0]  bank_select,
    input  wire        write,
    input  wire [9:0]  address,
    input  wire [3:0]  write_mask,
    input  wire [31:0] write_data,
    output wire [31:0] read_data
);
    // ------------------------------------------------------------------
    // Bank decode: one-hot enables derived from the held bank selector.
    // ------------------------------------------------------------------
    wire bank0_enable = enable && bank_select == 2'd0;
    wire bank1_enable = enable && bank_select == 2'd1;
    wire bank2_enable = enable && bank_select == 2'd2;
    wire bank3_enable = enable && bank_select == 2'd3;
    wire [31:0] bank0_data, bank1_data, bank2_data, bank3_data;

    // ------------------------------------------------------------------
    // Read-data selection.
    // ------------------------------------------------------------------
    // Registered on the same rising edge on which the enabled macros sample,
    // so the mux follows the bank that actually produced Q even if a caller
    // later changes bank_select. It needs no reset: it only matters after an
    // enabled read, which always loads it first.
    logic [1:0] read_bank;
    always_ff @(posedge clk) begin
        if (enable) read_bank <= bank_select;
    end
    assign read_data = read_bank == 2'd0 ? bank0_data :
                       read_bank == 2'd1 ? bank1_data :
                       read_bank == 2'd2 ? bank2_data : bank3_data;

    // ------------------------------------------------------------------
    // Explicit bank instances (each = lane0..lane3 GF180 1024x8 macros).
    // ------------------------------------------------------------------
    soc_sram_bank bank0 (
`ifdef USE_POWER_PINS
        .VDD(VDD), .VSS(VSS),
`endif
        .clk(clk), .enable(bank0_enable), .write(write), .address(address),
        .write_mask(write_mask), .write_data(write_data), .read_data(bank0_data)
    );
    soc_sram_bank bank1 (
`ifdef USE_POWER_PINS
        .VDD(VDD), .VSS(VSS),
`endif
        .clk(clk), .enable(bank1_enable), .write(write), .address(address),
        .write_mask(write_mask), .write_data(write_data), .read_data(bank1_data)
    );
    soc_sram_bank bank2 (
`ifdef USE_POWER_PINS
        .VDD(VDD), .VSS(VSS),
`endif
        .clk(clk), .enable(bank2_enable), .write(write), .address(address),
        .write_mask(write_mask), .write_data(write_data), .read_data(bank2_data)
    );
    soc_sram_bank bank3 (
`ifdef USE_POWER_PINS
        .VDD(VDD), .VSS(VSS),
`endif
        .clk(clk), .enable(bank3_enable), .write(write), .address(address),
        .write_mask(write_mask), .write_data(write_data), .read_data(bank3_data)
    );
endmodule

`default_nettype wire

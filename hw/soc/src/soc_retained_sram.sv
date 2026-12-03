// Physical 3 KiB retained-memory socket, implemented by four 1024 x 8 lanes.
//
// AON controller -> registered request -> falling-edge macro controls -> SRAM
//                <- synchronous macro read data -------------------------/
//
// The producer holds its registered request for a full AON clock cycle after
// accepting ownership. This adapter captures it at the falling edge; all macro
// inputs then remain stable across the next rising edge and until the next
// falling edge. The 256 unused rows are blocked by the native controller.
// The half-cycle paths and asynchronous-reset release require STA/RDC checks.
// Keeping the SRAM itself out of reset preserves the retained image across
// AON service resets; only this pending control sample is cancelled.
`default_nettype none

module soc_retained_sram (
`ifdef USE_POWER_PINS
    inout wire VDD,
    inout wire VSS,
`endif
    input wire clk, input wire reset_n,
    input wire [9:0] address, input wire enable, input wire write,
    input wire [3:0] mask, input wire [31:0] wdata,
    output wire [31:0] rdata
);
    logic [9:0] held_address;
    logic held_enable, held_write;
    logic [3:0] held_mask;
    logic [31:0] held_wdata;

    // Capture only an already accepted, registered native-controller request.
    // Reset cancels the control pipeline, never the macro storage contents.
    always_ff @(negedge clk or negedge reset_n) begin
        if (!reset_n) begin
            held_address <= 10'b0;
            held_enable <= 1'b0;
            held_write <= 1'b0;
            held_mask <= 4'b0;
            held_wdata <= 32'b0;
        end else begin
            held_address <= address;
            held_enable <= enable;
            held_write <= write;
            held_mask <= mask;
            held_wdata <= wdata;
        end
    end

    soc_sram_bank u_retained (
`ifdef USE_POWER_PINS
        .VDD(VDD), .VSS(VSS),
`endif
        .clk(clk), .enable(held_enable), .write(held_write),
        .address(held_address), .write_mask(held_mask),
        .write_data(held_wdata), .read_data(rdata)
    );
endmodule

`default_nettype wire

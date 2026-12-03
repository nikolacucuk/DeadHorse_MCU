// Thin adapter between the fixed wafer.space pad contract and Deadhorse SoC.
//
// chip_top pads -> chip_core -> soc_top -> native pad adapter/peripherals
// Analog pads remain unused; dedicated package clock and cold reset pass
// unchanged. The integrated boot/update design is not production-qualified.
// Keep this boundary structural: it enforces the fixed 12/40/2 pad contract
// without inserting reset logic, clock conversion, or pin reordering.
`default_nettype none
module chip_core #(
    parameter NUM_INPUT_PADS = 12,
    parameter NUM_BIDIR_PADS = 40,
    parameter NUM_ANALOG_PADS = 2
) (
`ifdef USE_POWER_PINS
    inout wire VDD, VSS,
`endif
    input wire clk, rst_n,
    input wire [NUM_INPUT_PADS-1:0] input_in,
    output wire [NUM_INPUT_PADS-1:0] input_pu, input_pd,
    input wire [NUM_BIDIR_PADS-1:0] bidir_in,
    output wire [NUM_BIDIR_PADS-1:0] bidir_out, bidir_oe, bidir_cs, bidir_sl,
    output wire [NUM_BIDIR_PADS-1:0] bidir_ie, bidir_pu, bidir_pd,
    inout wire [NUM_ANALOG_PADS-1:0] analog
);
    // The slot contract is fixed. Fail elaboration rather than silently
    // resizing or reassigning dedicated pads in an unsupported package.
    if (NUM_INPUT_PADS != 12 || NUM_BIDIR_PADS != 40 || NUM_ANALOG_PADS != 2) begin : invalid_pad_contract
        INVALID_DEADHORSE_PAD_CONTRACT u_error();
    end
    soc_top u_soc (
`ifdef USE_POWER_PINS
        .VDD, .VSS,
`endif
        .clk_i(clk), .rst_n_i(rst_n),
        .input_pad_i(input_in), .input_pad_pu_o(input_pu), .input_pad_pd_o(input_pd),
        .bidir_pad_i(bidir_in), .bidir_pad_o(bidir_out), .bidir_pad_oe_o(bidir_oe),
        .bidir_pad_cs_o(bidir_cs), .bidir_pad_sl_o(bidir_sl), .bidir_pad_ie_o(bidir_ie),
        .bidir_pad_pu_o(bidir_pu), .bidir_pad_pd_o(bidir_pd),
        .boot_done_o(), .boot_error_o(), .boot_error_code_o()
    );
endmodule
`default_nettype wire

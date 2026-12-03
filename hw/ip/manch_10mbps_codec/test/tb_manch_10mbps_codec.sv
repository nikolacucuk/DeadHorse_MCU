`timescale 1ns/1ps
`default_nettype none

module tb_manch_10mbps_codec (
    input  logic clk_i,
    input  logic rst_n_i,
    input  logic tx_valid_i,
    output logic tx_ready_o,
    input  logic tx_bit_i,
    input  logic tx_last_i,
    output logic tx_line_o,
    output logic tx_enable_o,
    output logic tx_abort_o,
    input  logic rx_active_i,
    input  logic rx_line_i,
    output logic rx_bit_valid_o,
    output logic rx_bit_o,
    output logic rx_frame_end_o,
    output logic rx_error_o
);
    parameter int unsigned CLOCKS_PER_BIT = 4;

    manch_10mbps_codec #(
        .CLOCKS_PER_BIT(CLOCKS_PER_BIT)
    ) dut (.*);
endmodule

`default_nettype wire

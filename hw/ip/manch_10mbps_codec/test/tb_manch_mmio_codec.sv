`timescale 1ns/1ps
`default_nettype none

module tb_manch_mmio_codec (
    input logic clk_i,
    input logic rst_n_i,
    input logic [63:0] link_in_data_i,
    input logic link_in_header_i,
    input logic [1:0] link_in_vc_i,
    input logic link_in_valid_i,
    output logic link_in_ready_o,
    output logic [63:0] link_out_data_o,
    output logic link_out_header_o,
    output logic [1:0] link_out_vc_o,
    output logic link_out_valid_o,
    input logic link_out_ready_i,
    input logic tx_sink_enable_i,
    input logic rx_inject_enable_i,
    input logic rx_inject_valid_i,
    input logic [0:0] rx_inject_data_i,
    output logic tx_line_o,
    output logic tx_enable_o,
    output logic tx_abort_o,
    output logic rx_bit_valid_o,
    output logic rx_bit_o,
    output logic rx_frame_end_o,
    output logic rx_error_o,
    output logic [15:0] drop_count_o,
    output logic rx_fifo_simul_rw_o
);
    logic [0:0] tx_data;
    logic tx_valid;
    logic tx_ready;
    logic [0:0] rx_data;
    logic rx_valid;

    soc_stream_mmio_endpoint #(
        .ENDPOINT_ID(8'd6),
        .DATA_W(1),
        .FIFO_DEPTH(4),
        .RX_HAS_READY(1'b0)
    ) endpoint (
        .clk_i, .rst_n_i,
        .link_in_data_i, .link_in_header_i, .link_in_vc_i,
        .link_in_valid_i, .link_in_ready_o,
        .link_out_data_o, .link_out_header_o, .link_out_vc_o,
        .link_out_valid_o, .link_out_ready_i,
        .stream_rx_data_i(rx_data), .stream_rx_valid_i(rx_valid),
        .stream_rx_ready_o(),
        .stream_tx_data_o(tx_data), .stream_tx_valid_o(tx_valid),
        .stream_tx_ready_i(tx_ready && tx_sink_enable_i),
        .drop_count_o
    );

    manch_10mbps_codec #(.CLOCKS_PER_BIT(4)) codec (
        .clk_i, .rst_n_i,
        .tx_valid_i(tx_valid && tx_sink_enable_i), .tx_ready_o(tx_ready),
        .tx_bit_i(tx_data[0]), .tx_last_i(1'b1),
        .tx_line_o, .tx_enable_o, .tx_abort_o,
        .rx_active_i(tx_enable_o), .rx_line_i(tx_line_o),
        .rx_bit_valid_o, .rx_bit_o, .rx_frame_end_o, .rx_error_o
    );

    always_comb begin
        if (rx_inject_enable_i) begin
            rx_data = rx_inject_data_i;
            rx_valid = rx_inject_valid_i;
        end else begin
            rx_data = rx_bit_o;
            rx_valid = rx_bit_valid_o;
        end
    end

    // Supplemental event witness: public FIFO conservation/response checks
    // remain the primary assertions for the simultaneous read/write test.
    assign rx_fifo_simul_rw_o = endpoint.rx_fifo_read && endpoint.rx_fifo_write;
endmodule

`default_nettype wire

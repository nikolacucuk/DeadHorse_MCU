`timescale 1ns/1ps
`default_nettype none

module tb_soc_peripheral_mesh (
    input logic clk_i,
    input logic rst_n_i,
    input logic [7:0] source_valid_i,
    output logic [7:0] source_ready_o,
    input logic [511:0] source_data_i,
    input logic [7:0] source_header_i,
    input logic [15:0] source_vc_i,
    output logic [7:0] sink_valid_o,
    input logic [7:0] sink_ready_i,
    output logic [511:0] sink_data_o,
    output logic [7:0] sink_header_o,
    output logic [15:0] sink_vc_o,
    output logic endpoint_valid_o,
    output logic endpoint_ready_o,
    output logic [63:0] endpoint_data_o,
    output logic endpoint_header_o,
    output logic [1:0] endpoint_vc_o,
    output logic bit_valid_o,
    output logic bit_ready_o,
    output logic bit_data_o,
    output logic decoded_valid_o,
    output logic decoded_bit_o
);
    import soc_config_pkg::*;
    localparam int unsigned CODEC_INDEX = int'(SOC_EP_MANCHESTER);
    logic [7:0] local_in_valid;
    logic [7:0] local_in_ready;
    logic [63:0] local_in_data [0:7];
    logic [7:0] local_in_header;
    logic [1:0] local_in_vc [0:7];
    logic [7:0] local_out_valid;
    logic [7:0] local_out_ready;
    logic [63:0] local_out_data [0:7];
    logic [7:0] local_out_header;
    logic [1:0] local_out_vc [0:7];
    logic codec_line;
    logic codec_enable;
    logic endpoint_tx_valid;
    logic endpoint_tx_ready;
    logic [63:0] endpoint_tx_data;
    logic endpoint_tx_header;
    logic [1:0] endpoint_tx_vc;

    for (genvar endpoint = 0; endpoint < 8; endpoint++) begin : gen_links
        assign source_ready_o[endpoint] = local_in_ready[endpoint];
        assign sink_valid_o[endpoint] = local_out_valid[endpoint];
        assign sink_data_o[64*endpoint +: 64] = local_out_data[endpoint];
        assign sink_header_o[endpoint] = local_out_header[endpoint];
        assign sink_vc_o[2*endpoint +: 2] = local_out_vc[endpoint];
        if (endpoint == SOC_EP_MANCHESTER) begin : gen_codec
            assign local_in_valid[endpoint] = endpoint_tx_valid;
            assign local_in_data[endpoint] = endpoint_tx_data;
            assign local_in_header[endpoint] = endpoint_tx_header;
            assign local_in_vc[endpoint] = endpoint_tx_vc;
            assign local_out_ready[endpoint] = endpoint_ready_o;
            assign endpoint_tx_ready = local_in_ready[endpoint];
        end else begin : gen_initiator
            assign local_in_valid[endpoint] = source_valid_i[endpoint];
            assign local_in_data[endpoint] = source_data_i[64*endpoint +: 64];
            assign local_in_header[endpoint] = source_header_i[endpoint];
            assign local_in_vc[endpoint] = source_vc_i[2*endpoint +: 2];
            assign local_out_ready[endpoint] = sink_ready_i[endpoint];
        end
    end
    assign endpoint_valid_o = local_out_valid[CODEC_INDEX];
    assign endpoint_data_o = local_out_data[CODEC_INDEX];
    assign endpoint_header_o = local_out_header[CODEC_INDEX];
    assign endpoint_vc_o = local_out_vc[CODEC_INDEX];

    soc_mesh u_mesh (
        .clk_i(clk_i), .rst_n_i(rst_n_i),
        .local_in_valid_i(local_in_valid), .local_in_ready_o(local_in_ready),
        .local_in_data_i(local_in_data), .local_in_header_i(local_in_header),
        .local_in_vc_i(local_in_vc), .local_out_valid_o(local_out_valid),
        .local_out_ready_i(local_out_ready), .local_out_data_o(local_out_data),
        .local_out_header_o(local_out_header), .local_out_vc_o(local_out_vc)
    );
    soc_stream_mmio_endpoint #(
        .ENDPOINT_ID(SOC_EP_MANCHESTER), .DATA_W(1),
        .FIFO_DEPTH(SOC_STREAM_FIFO_DEPTH), .RX_HAS_READY(1'b0)
    ) u_endpoint (
        .clk_i(clk_i), .rst_n_i(rst_n_i),
        .link_in_valid_i(endpoint_valid_o), .link_in_ready_o(endpoint_ready_o),
        .link_in_data_i(endpoint_data_o), .link_in_header_i(endpoint_header_o),
        .link_in_vc_i(endpoint_vc_o),
        .link_out_valid_o(endpoint_tx_valid), .link_out_ready_i(endpoint_tx_ready),
        .link_out_data_o(endpoint_tx_data), .link_out_header_o(endpoint_tx_header),
        .link_out_vc_o(endpoint_tx_vc),
        .stream_rx_data_i(decoded_bit_o), .stream_rx_valid_i(decoded_valid_o),
        .stream_rx_ready_o(), .stream_tx_data_o(bit_data_o),
        .stream_tx_valid_o(bit_valid_o), .stream_tx_ready_i(bit_ready_o),
        .drop_count_o()
    );
    manch_10mbps_codec #(.CLOCKS_PER_BIT(SOC_MANCHESTER_CLKS_PER_BIT)) u_codec (
        .clk_i(clk_i), .rst_n_i(rst_n_i),
        .tx_valid_i(bit_valid_o), .tx_ready_o(bit_ready_o),
        .tx_bit_i(bit_data_o), .tx_last_i(1'b1),
        .tx_line_o(codec_line), .tx_enable_o(codec_enable), .tx_abort_o(),
        .rx_active_i(codec_enable), .rx_line_i(codec_line),
        .rx_bit_valid_o(decoded_valid_o), .rx_bit_o(decoded_bit_o),
        .rx_frame_end_o(), .rx_error_o()
    );
endmodule

`default_nettype wire

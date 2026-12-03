// Wrapper under test: flit link -> mailbox endpoint, plus a separate
// 8-bit peripheral stream endpoint; both expose their network response links.
`default_nettype none

module tb_soc_endpoints (
    input  logic clk_i,
    input  logic rst_n_i,

    input  logic boot_done_i,
    input  logic boot_error_i,
    input  logic [2:0] boot_error_code_i,
    input  logic [63:0] mailbox_in_data_i,
    input  logic mailbox_in_header_i,
    input  logic [1:0] mailbox_in_vc_i,
    input  logic mailbox_in_valid_i,
    output logic mailbox_in_ready_o,
    output logic [63:0] mailbox_out_data_o,
    output logic mailbox_out_header_o,
    output logic [1:0] mailbox_out_vc_o,
    output logic mailbox_out_valid_o,
    input  logic mailbox_out_ready_i,
    output logic [15:0] mailbox_protocol_errors_o,
    output logic [15:0] mailbox_malformed_o,

    input  logic [63:0] stream_in_data_i,
    input  logic stream_in_header_i,
    input  logic [1:0] stream_in_vc_i,
    input  logic stream_in_valid_i,
    output logic stream_in_ready_o,
    output logic [63:0] stream_out_data_o,
    output logic stream_out_header_o,
    output logic [1:0] stream_out_vc_o,
    output logic stream_out_valid_o,
    input  logic stream_out_ready_i,
    input  logic [7:0] stream_rx_data_i,
    input  logic stream_rx_valid_i,
    output logic stream_rx_ready_o,
    output logic [7:0] stream_tx_data_o,
    output logic stream_tx_valid_o,
    input  logic stream_tx_ready_i,
    output logic [15:0] stream_drop_count_o,
    output logic [15:0] stream_malformed_o
);
    logic [15:0] mailbox_malformed;
    logic [15:0] stream_malformed;

    soc_mailbox_endpoint u_mailbox (
        .clk_i(clk_i),
        .rst_n_i(rst_n_i),
        .boot_done_i(boot_done_i),
        .boot_error_i(boot_error_i),
        .boot_error_code_i(boot_error_code_i),
        .link_in_data_i(mailbox_in_data_i),
        .link_in_header_i(mailbox_in_header_i),
        .link_in_vc_i(mailbox_in_vc_i),
        .link_in_valid_i(mailbox_in_valid_i),
        .link_in_ready_o(mailbox_in_ready_o),
        .link_out_data_o(mailbox_out_data_o),
        .link_out_header_o(mailbox_out_header_o),
        .link_out_vc_o(mailbox_out_vc_o),
        .link_out_valid_o(mailbox_out_valid_o),
        .link_out_ready_i(mailbox_out_ready_i),
        .protocol_error_count_o(mailbox_protocol_errors_o)
    );

    soc_stream_mmio_endpoint #(
        .ENDPOINT_ID(8'd3),
        .DATA_W(8),
        .FIFO_DEPTH(2),
        .RX_HAS_READY(1'b0)
    ) u_stream_endpoint (
        .clk_i(clk_i),
        .rst_n_i(rst_n_i),
        .link_in_data_i(stream_in_data_i),
        .link_in_header_i(stream_in_header_i),
        .link_in_vc_i(stream_in_vc_i),
        .link_in_valid_i(stream_in_valid_i),
        .link_in_ready_o(stream_in_ready_o),
        .link_out_data_o(stream_out_data_o),
        .link_out_header_o(stream_out_header_o),
        .link_out_vc_o(stream_out_vc_o),
        .link_out_valid_o(stream_out_valid_o),
        .link_out_ready_i(stream_out_ready_i),
        .stream_rx_data_i(stream_rx_data_i),
        .stream_rx_valid_i(stream_rx_valid_i),
        .stream_rx_ready_o(stream_rx_ready_o),
        .stream_tx_data_o(stream_tx_data_o),
        .stream_tx_valid_o(stream_tx_valid_o),
        .stream_tx_ready_i(stream_tx_ready_i),
        .drop_count_o(stream_drop_count_o)
    );

    assign mailbox_malformed_o = mailbox_malformed;
    assign stream_malformed_o = stream_malformed;
    assign mailbox_malformed = u_mailbox.malformed_total;
    assign stream_malformed = u_stream_endpoint.malformed_total;
endmodule

`default_nettype wire

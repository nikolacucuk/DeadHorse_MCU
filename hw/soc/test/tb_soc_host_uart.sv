// Flat-port wrapper exposes UART pins, packet flit link, and error counters.
`default_nettype none

module tb_soc_host_uart (
    input  logic clk_i,
    input  logic rst_n_i,
    input  logic uart_rx_i,
    output logic uart_tx_o,
    output logic [15:0] framing_error_count_o,
    output logic [15:0] crc_error_count_o,
    input  logic [63:0] link_in_data_i,
    input  logic link_in_header_i,
    input  logic [1:0] link_in_vc_i,
    input  logic link_in_valid_i,
    output logic link_in_ready_o,
    output logic [63:0] link_out_data_o,
    output logic link_out_header_o,
    output logic [1:0] link_out_vc_o,
    output logic link_out_valid_o,
    input  logic link_out_ready_i
);
    soc_uart_host_debug u_host (
        .clk_i(clk_i),
        .rst_n_i(rst_n_i),
        .uart_rx_i(uart_rx_i),
        .uart_tx_o(uart_tx_o),
        .framing_error_count_o(framing_error_count_o),
        .crc_error_count_o(crc_error_count_o),
        .link_in_data_i(link_in_data_i),
        .link_in_header_i(link_in_header_i),
        .link_in_vc_i(link_in_vc_i),
        .link_in_valid_i(link_in_valid_i),
        .link_in_ready_o(link_in_ready_o),
        .link_out_data_o(link_out_data_o),
        .link_out_header_o(link_out_header_o),
        .link_out_vc_o(link_out_vc_o),
        .link_out_valid_o(link_out_valid_o),
        .link_out_ready_i(link_out_ready_i)
    );
endmodule

`default_nettype wire

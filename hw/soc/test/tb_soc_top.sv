// Test-only wrapper around the production SoC top; no core/peripheral stubs.
//   pad-level inputs + flash MISO -> real soc_top -> pad outputs/status
//   Additional outputs are hierarchical probes for boot, core, bridge, QSPI,
//   and mailbox state; the production core/peripheral instances are not stubbed.
`default_nettype none

module tb_soc_top (
    input  logic clk_i,
    input  logic rst_n_i,
    input  logic [11:0] input_pad_i,
    input  logic [39:0] bidir_pad_i,
    input  logic flash_miso_i,
    output logic [39:0] bidir_pad_o,
    output logic [39:0] bidir_pad_oe_o,
    output logic host_uart_tx_o,
    output logic peripheral_uart_tx_o,
    output logic qspi_stream_valid_o,
    output logic qspi_stream_ready_o,
    output logic [31:0] qspi_stream_data_o,
    output logic [2:0] qspi_tx_fifo_count_o,
    output logic [2:0] uart_tx_fifo_count_o,
    output logic [1:0] mesh_core_valid_o,
    output logic [1:0] mesh_core_header_o,
    output logic [63:0] mesh_core_data0_o,
    output logic [63:0] mesh_core_data1_o,
    output logic flash_sclk_o,
    output logic flash_cs_n_o,
    output logic boot_done_o,
    output logic boot_error_o,
    output logic [2:0] boot_error_code_o,
    output logic [3:0] boot_write_valid_o,
    output logic [3:0] boot_write_done_o,
    output logic [1:0] core_req_valid_o,
    output logic [1:0] core_req_ready_o,
    output logic [1:0] core_rsp_valid_o,
    output logic [1:0] core_rsp_ready_o,
    output logic [1:0] core_rsp_error_o,
    output logic [1:0] clocked_req_operation_o,
    output logic [1:0] four_phase_req_operation_o,
    output logic [31:0] clocked_req_address_o,
    output logic [31:0] four_phase_req_address_o,
    output logic [31:0] clocked_req_data_o,
    output logic [31:0] four_phase_req_data_o,
    output logic four_phase_native_request_req_o,
    output logic four_phase_native_request_ack_o,
    output logic four_phase_native_response_req_o,
    output logic four_phase_native_response_ack_o,
    output logic [2:0] four_phase_bridge_state_o,
    output logic clocked_trace_valid_o,
    output logic [31:0] clocked_trace_instruction_o,
    output logic four_phase_trace_valid_o,
    output logic [31:0] four_phase_trace_pc_o,
    output logic [31:0] four_phase_trace_instruction_o,
    output logic mailbox0_full_o,
    output logic [31:0] mailbox0_data_o,
    output logic mailbox1_full_o,
    output logic [31:0] mailbox1_data_o
);
    logic [39:0] soc_bidir_pad_i;
    logic [39:0] bidir_pad_oe;
    logic [39:0] bidir_pad_cs;
    logic [39:0] bidir_pad_sl;
    logic [39:0] bidir_pad_ie;
    logic [39:0] bidir_pad_pu;
    logic [39:0] bidir_pad_pd;

    always_comb begin
        soc_bidir_pad_i = bidir_pad_i;
        soc_bidir_pad_i[12] = flash_miso_i;
    end

    soc_top u_soc (
        .clk_i(clk_i),
        .rst_n_i(rst_n_i),
        .input_pad_i(input_pad_i),
        .bidir_pad_i(soc_bidir_pad_i),
        .bidir_pad_o(bidir_pad_o),
        .bidir_pad_oe_o(bidir_pad_oe),
        .bidir_pad_cs_o(bidir_pad_cs),
        .bidir_pad_sl_o(bidir_pad_sl),
        .bidir_pad_ie_o(bidir_pad_ie),
        .bidir_pad_pu_o(bidir_pad_pu),
        .bidir_pad_pd_o(bidir_pad_pd),
        .boot_done_o(boot_done_o),
        .boot_error_o(boot_error_o),
        .boot_error_code_o(boot_error_code_o)
    );

    assign flash_sclk_o = bidir_pad_o[9];
    assign flash_cs_n_o = bidir_pad_o[10];
    assign host_uart_tx_o = bidir_pad_o[0];
    assign peripheral_uart_tx_o = bidir_pad_o[1];
    assign bidir_pad_oe_o = bidir_pad_oe;
    assign qspi_stream_valid_o = u_soc.qspi_tx_valid;
    assign qspi_stream_ready_o = u_soc.qspi_tx_ready;
    assign qspi_stream_data_o = u_soc.qspi_tx_data;
    assign qspi_tx_fifo_count_o = u_soc.u_qspi_endpoint.tx_fifo_count;
    assign uart_tx_fifo_count_o = u_soc.u_uart_endpoint.tx_fifo_count;
    assign mesh_core_valid_o = u_soc.local_in_valid[1:0];
    assign mesh_core_header_o = u_soc.local_in_header[1:0];
    assign mesh_core_data0_o = u_soc.local_in_data[0];
    assign mesh_core_data1_o = u_soc.local_in_data[1];
    assign boot_write_valid_o = u_soc.boot_write_valid;
    assign boot_write_done_o = u_soc.boot_write_done;
    assign core_req_valid_o = u_soc.c0_req_valid;
    assign core_req_ready_o = u_soc.c0_req_ready;
    assign core_rsp_valid_o = u_soc.c0_rsp_valid;
    assign core_rsp_ready_o = u_soc.c0_rsp_ready;
    assign core_rsp_error_o = u_soc.c0_rsp_error;
    assign clocked_req_operation_o = u_soc.c0_req_operation[0];
    assign four_phase_req_operation_o = u_soc.c0_req_operation[1];
    assign clocked_req_address_o = u_soc.c0_req_address[0];
    assign four_phase_req_address_o = u_soc.c0_req_address[1];
    assign clocked_req_data_o = u_soc.c0_req_data[0];
    assign four_phase_req_data_o = u_soc.c0_req_data[1];
    assign four_phase_native_request_req_o = u_soc.four_phase_request_req;
    assign four_phase_native_request_ack_o = u_soc.four_phase_request_ack;
    assign four_phase_native_response_req_o = u_soc.four_phase_response_req;
    assign four_phase_native_response_ack_o = u_soc.four_phase_response_ack;
    assign four_phase_bridge_state_o = u_soc.u_four_phase_bridge.state_r;
    assign clocked_trace_valid_o = u_soc.clocked_trace_valid;
    assign clocked_trace_instruction_o = u_soc.clocked_trace_instruction;
    assign four_phase_trace_valid_o = u_soc.four_phase_trace_valid;
    assign four_phase_trace_pc_o = u_soc.four_phase_trace_pc;
    assign four_phase_trace_instruction_o = u_soc.four_phase_trace_instruction;
    assign mailbox0_full_o = u_soc.u_mailbox_endpoint.mailbox0_full_r;
    assign mailbox0_data_o = u_soc.u_mailbox_endpoint.mailbox0_data_r;
    assign mailbox1_full_o = u_soc.u_mailbox_endpoint.mailbox1_full_r;
    assign mailbox1_data_o = u_soc.u_mailbox_endpoint.mailbox1_data_r;
endmodule

`default_nettype wire

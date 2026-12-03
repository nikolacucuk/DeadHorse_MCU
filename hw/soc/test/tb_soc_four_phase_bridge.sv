// Flat-port wrapper only: native four-phase pins <-> clocked ready/valid pins.
`default_nettype none

module tb_soc_four_phase_bridge (
    input  logic clk_i,
    input  logic rst_n_i,

    input  logic native_request_req_i,
    output logic native_request_ack_o,
    input  logic [1:0] native_request_operation_i,
    input  logic [31:0] native_request_address_i,
    input  logic [31:0] native_request_data_i,
    input  logic [3:0] native_request_mask_i,

    output logic native_response_req_o,
    input  logic native_response_ack_i,
    output logic [31:0] native_response_data_o,
    output logic native_response_error_o,

    output logic rv_request_valid_o,
    input  logic rv_request_ready_i,
    output logic [1:0] rv_request_operation_o,
    output logic [31:0] rv_request_address_o,
    output logic [31:0] rv_request_data_o,
    output logic [3:0] rv_request_mask_o,

    input  logic rv_response_valid_i,
    output logic rv_response_ready_o,
    input  logic [31:0] rv_response_data_i,
    input  logic rv_response_error_i
);
    soc_four_phase_bridge u_bridge (
        .clk_i(clk_i),
        .rst_n_i(rst_n_i),
        .native_request_req_i(native_request_req_i),
        .native_request_ack_o(native_request_ack_o),
        .native_request_operation_i(native_request_operation_i),
        .native_request_address_i(native_request_address_i),
        .native_request_data_i(native_request_data_i),
        .native_request_mask_i(native_request_mask_i),
        .native_response_req_o(native_response_req_o),
        .native_response_ack_i(native_response_ack_i),
        .native_response_data_o(native_response_data_o),
        .native_response_error_o(native_response_error_o),
        .rv_request_valid_o(rv_request_valid_o),
        .rv_request_ready_i(rv_request_ready_i),
        .rv_request_operation_o(rv_request_operation_o),
        .rv_request_address_o(rv_request_address_o),
        .rv_request_data_o(rv_request_data_o),
        .rv_request_mask_o(rv_request_mask_o),
        .rv_response_valid_i(rv_response_valid_i),
        .rv_response_ready_o(rv_response_ready_o),
        .rv_response_data_i(rv_response_data_i),
        .rv_response_error_i(rv_response_error_i)
    );
endmodule

`default_nettype wire

// Focused mesh wrapper: endpoint 0 drives endpoint 7 through the 4x2 XY mesh.
//   source ports -> 4x2 packet mesh -> sink ports (endpoint 7 is recv_*).
//   mem_req_* -> independent soc_sram_word_service -> mem_rsp_*.
// The SRAM service is a separate wrapper path, not a router destination here.
`default_nettype none

module tb_soc_mesh (
    input  logic clk_i,
    input  logic rst_n_i,
    input  logic send_valid_i,
    output logic send_ready_o,
    input  logic [63:0] send_data_i,
    input  logic send_header_i,
    input  logic [1:0] send_vc_i,
    input  logic [7:0] source_valid_i,
    output logic [7:0] source_ready_o,
    input  logic [511:0] source_data_i,
    input  logic [7:0] source_header_i,
    input  logic [15:0] source_vc_i,
    output logic [7:0] sink_valid_o,
    input  logic [7:0] sink_ready_i,
    output logic [511:0] sink_data_o,
    output logic [7:0] sink_header_o,
    output logic [15:0] sink_vc_o,
    output logic recv_valid_o,
    input  logic recv_ready_i,
    output logic [63:0] recv_data_o,
    output logic recv_header_o,
    output logic [1:0] recv_vc_o,
    input  logic mem_req_valid_i,
    output logic mem_req_ready_o,
    input  logic mem_req_write_i,
    input  logic [31:0] mem_req_address_i,
    input  logic [31:0] mem_req_data_i,
    input  logic [3:0] mem_req_mask_i,
    output logic mem_rsp_valid_o,
    input  logic mem_rsp_ready_i,
    output logic [31:0] mem_rsp_data_o,
    output logic mem_rsp_error_o
);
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

    assign local_in_valid = source_valid_i | {7'b0, send_valid_i};
    assign source_ready_o = local_in_ready;
    assign send_ready_o = local_in_ready[0];
    assign local_out_ready = {sink_ready_i[7] | recv_ready_i, 7'b111_1111};
    assign recv_valid_o = local_out_valid[7];
    assign recv_data_o = local_out_data[7];
    assign recv_header_o = local_out_header[7];
    assign recv_vc_o = local_out_vc[7];

    for (genvar endpoint = 0; endpoint < 8; endpoint++) begin : gen_inputs
        assign sink_valid_o[endpoint] = local_out_valid[endpoint];
        assign sink_header_o[endpoint] = local_out_header[endpoint];
        assign sink_data_o[64*endpoint +: 64] = local_out_data[endpoint];
        assign sink_vc_o[2*endpoint +: 2] = local_out_vc[endpoint];

        if (endpoint == 0) begin : gen_source
            assign local_in_data[endpoint] =
                source_valid_i[endpoint]
                ? source_data_i[64*endpoint +: 64] : send_data_i;
            assign local_in_header[endpoint] =
                source_valid_i[endpoint]
                ? source_header_i[endpoint] : send_header_i;
            assign local_in_vc[endpoint] =
                source_valid_i[endpoint]
                ? source_vc_i[2*endpoint +: 2] : send_vc_i;
        end else begin : gen_idle
            assign local_in_data[endpoint] =
                source_data_i[64*endpoint +: 64];
            assign local_in_vc[endpoint] =
                source_vc_i[2*endpoint +: 2];
        end
        if (endpoint != 0) begin : gen_source_header
            assign local_in_header[endpoint] = source_header_i[endpoint];
        end
    end

    soc_mesh #(.X_DIM(4), .Y_DIM(2), .ROUTER_COUNT(8)) u_mesh (
        .clk_i(clk_i), .rst_n_i(rst_n_i),
        .local_in_valid_i(local_in_valid),
        .local_in_ready_o(local_in_ready),
        .local_in_data_i(local_in_data),
        .local_in_header_i(local_in_header),
        .local_in_vc_i(local_in_vc),
        .local_out_valid_o(local_out_valid),
        .local_out_ready_i(local_out_ready),
        .local_out_data_o(local_out_data),
        .local_out_header_o(local_out_header),
        .local_out_vc_o(local_out_vc)
    );

    soc_sram_word_service u_word_memory (
        .clk_i(clk_i),
        .rst_n_i(rst_n_i),
        .req_valid_i(mem_req_valid_i),
        .req_ready_o(mem_req_ready_o),
        .req_write_i(mem_req_write_i),
        .req_address_i(mem_req_address_i),
        .req_data_i(mem_req_data_i),
        .req_mask_i(mem_req_mask_i),
        .rsp_valid_o(mem_rsp_valid_o),
        .rsp_ready_i(mem_rsp_ready_i),
        .rsp_data_o(mem_rsp_data_o),
        .rsp_error_o(mem_rsp_error_o)
    );
endmodule

`default_nettype wire

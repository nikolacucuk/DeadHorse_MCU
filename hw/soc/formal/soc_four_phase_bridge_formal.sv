// Formal boundary: constrained four-phase/ready-valid sources -> DUT
//   -> assertions on request stability, response stability, reset clearing;
// covers witness accepted request, response transfer, and response handshake.
`default_nettype none

module soc_four_phase_bridge_formal;
    (* gclk *) logic clk;
    (* anyseq *) logic rst_n;

    (* anyseq *) logic native_request_req;
    (* anyseq *) logic [1:0] native_request_operation;
    (* anyseq *) logic [31:0] native_request_address;
    (* anyseq *) logic [31:0] native_request_data;
    (* anyseq *) logic [3:0] native_request_mask;
    logic native_request_ack;

    logic native_response_req;
    (* anyseq *) logic native_response_ack;
    logic [31:0] native_response_data;
    logic native_response_error;

    logic rv_request_valid;
    (* anyseq *) logic rv_request_ready;
    logic [1:0] rv_request_operation;
    logic [31:0] rv_request_address;
    logic [31:0] rv_request_data;
    logic [3:0] rv_request_mask;

    (* anyseq *) logic rv_response_valid;
    logic rv_response_ready;
    (* anyseq *) logic [31:0] rv_response_data;
    (* anyseq *) logic rv_response_error;

    soc_four_phase_bridge dut (
        .clk_i(clk),
        .rst_n_i(rst_n),
        .native_request_req_i(native_request_req),
        .native_request_ack_o(native_request_ack),
        .native_request_operation_i(native_request_operation),
        .native_request_address_i(native_request_address),
        .native_request_data_i(native_request_data),
        .native_request_mask_i(native_request_mask),
        .native_response_req_o(native_response_req),
        .native_response_ack_i(native_response_ack),
        .native_response_data_o(native_response_data),
        .native_response_error_o(native_response_error),
        .rv_request_valid_o(rv_request_valid),
        .rv_request_ready_i(rv_request_ready),
        .rv_request_operation_o(rv_request_operation),
        .rv_request_address_o(rv_request_address),
        .rv_request_data_o(rv_request_data),
        .rv_request_mask_o(rv_request_mask),
        .rv_response_valid_i(rv_response_valid),
        .rv_response_ready_o(rv_response_ready),
        .rv_response_data_i(rv_response_data),
        .rv_response_error_i(rv_response_error)
    );

    logic f_past_valid = 1'b0;
    logic request_source_active;
    logic [69:0] request_source_bundle;
    logic response_available;
    logic response_pending_model;
    logic response_started_model;
    logic response_ack_held;
    logic [32:0] response_payload_model;

    wire rv_request_fire = rv_request_valid && rv_request_ready;
    wire rv_response_fire = rv_response_valid && rv_response_ready;

    always @(posedge clk) begin
        f_past_valid <= 1'b1;
        if (!f_past_valid)
            assume(!rst_n);

        if (!rst_n) begin
            assume(!native_request_req);
            assume(!rv_response_valid);
            assume(!native_response_ack);
            request_source_active <= 1'b0;
            request_source_bundle <= '0;
            response_available <= 1'b0;
            response_pending_model <= 1'b0;
            response_started_model <= 1'b0;
            response_ack_held <= 1'b0;
            response_payload_model <= '0;
        end else begin
            // Hold the asynchronous request and bundled data until acceptance.
            if (request_source_active && !native_request_ack) begin
                assume(native_request_req);
                assume({native_request_operation, native_request_address,
                        native_request_data, native_request_mask} ==
                       request_source_bundle);
            end
            if (!request_source_active && native_request_req &&
                !native_request_ack) begin
                request_source_bundle <=
                    {native_request_operation, native_request_address,
                     native_request_data, native_request_mask};
                request_source_active <= 1'b1;
            end
            if (request_source_active && native_request_ack)
                request_source_active <= 1'b0;
            if (f_past_valid && $past(native_request_ack))
                assume(!native_request_req);

            // Only one clocked response is allowed for each accepted request.
            assume(!rv_response_valid || response_available);
            if (f_past_valid && $past(rst_n) &&
                $past(rv_response_valid && !rv_response_ready)) begin
                assume(rv_response_valid);
                assume({rv_response_data, rv_response_error} ==
                       $past({rv_response_data, rv_response_error}));
            end
            if (f_past_valid && $past(rv_response_fire))
                assume(!rv_response_valid);

            if (rv_request_fire)
                response_available <= 1'b1;
            if (rv_response_fire)
                response_available <= 1'b0;

            // Native response acknowledge is held until request is withdrawn.
            assume(!native_response_ack || native_response_req);
            if (response_ack_held && native_response_req)
                assume(native_response_ack);
            if (!native_response_req)
                response_ack_held <= 1'b0;
            else if (native_response_ack)
                response_ack_held <= 1'b1;

            if (rv_response_fire) begin
                response_pending_model <= 1'b1;
                response_started_model <= 1'b0;
                response_payload_model <= {rv_response_data, rv_response_error};
            end
            if (native_response_req)
                response_started_model <= 1'b1;
            if (response_started_model && !native_response_req &&
                !native_response_ack) begin
                response_pending_model <= 1'b0;
                response_started_model <= 1'b0;
            end

            if (f_past_valid &&
                $past(rst_n && rv_request_valid && !rv_request_ready)) begin
                assert(rv_request_valid);
                assert({rv_request_operation, rv_request_address,
                        rv_request_data, rv_request_mask} ==
                       $past({rv_request_operation, rv_request_address,
                              rv_request_data, rv_request_mask}));
            end
            if (rv_request_valid)
                assert({rv_request_operation, rv_request_address,
                        rv_request_data, rv_request_mask} ==
                       request_source_bundle);
            if (native_response_req) begin
                assert(response_pending_model);
                assert({native_response_data, native_response_error} ==
                       response_payload_model);
                if (f_past_valid && $past(native_response_req)) begin
                    assert(native_response_data == $past(native_response_data));
                    assert(native_response_error == $past(native_response_error));
                end
            end
            if (f_past_valid && native_request_ack &&
                !$past(native_request_ack))
                assert($past(rv_request_fire));
        end

        if (!rst_n) begin
            assert(!native_request_ack);
            assert(!native_response_req);
            assert(!rv_request_valid);
            assert(!rv_response_ready);
        end
    end

    always @(posedge clk) begin
        if (rst_n && rv_request_fire)
            cover(1'b1);
        if (rst_n && rv_response_fire)
            cover(1'b1);
        if (rst_n && native_response_req && native_response_ack)
            cover(1'b1);
        if (f_past_valid && $past(rst_n && rv_request_valid &&
                                  !rv_request_ready) && !rst_n)
            cover(1'b1);
    end
endmodule

`default_nettype wire

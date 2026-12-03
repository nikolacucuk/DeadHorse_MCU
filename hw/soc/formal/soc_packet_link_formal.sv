// Independent TX/RX reference models observe accepted handshakes:
//   packet -> header flit -> payload flit; header + matching-VC payload -> packet
// Assumptions hold offered inputs stable under backpressure; assertions compare
// ordering, VC/data, reconstructed packet, and saturating malformed count.
`default_nettype none

module soc_packet_link_formal (
    (* gclk *) input logic clk,
    (* anyseq *) input logic packet_rx_ready
);
    import soc_config_pkg::*;

    (* anyseq *) logic rst_n;

    (* anyseq *) logic packet_tx_valid;
    (* anyseq *) soc_packet_t packet_tx;
    logic packet_tx_ready;
    logic flit_tx_valid;
    (* anyseq *) logic flit_tx_ready;
    logic [SOC_FLIT_W-1:0] flit_tx_data;
    logic flit_tx_header;
    logic [1:0] flit_tx_vc;

    (* anyseq *) logic flit_rx_valid;
    logic flit_rx_ready;
    (* anyseq *) logic [SOC_FLIT_W-1:0] flit_rx_data;
    (* anyseq *) logic flit_rx_header;
    (* anyseq *) logic [1:0] flit_rx_vc;
    logic packet_rx_valid;
    soc_packet_t packet_rx;
    logic [15:0] malformed_total;

    soc_packet_link_endpoint dut (
        .clk_i(clk),
        .rst_n_i(rst_n),
        .packet_tx_valid_i(packet_tx_valid),
        .packet_tx_ready_o(packet_tx_ready),
        .packet_tx_i(packet_tx),
        .flit_tx_valid_o(flit_tx_valid),
        .flit_tx_ready_i(flit_tx_ready),
        .flit_tx_data_o(flit_tx_data),
        .flit_tx_header_o(flit_tx_header),
        .flit_tx_vc_o(flit_tx_vc),
        .flit_rx_valid_i(flit_rx_valid),
        .flit_rx_ready_o(flit_rx_ready),
        .flit_rx_data_i(flit_rx_data),
        .flit_rx_header_i(flit_rx_header),
        .flit_rx_vc_i(flit_rx_vc),
        .packet_rx_valid_o(packet_rx_valid),
        .packet_rx_ready_i(packet_rx_ready),
        .packet_rx_o(packet_rx),
        .malformed_total_o(malformed_total)
    );

    logic f_past_valid = 1'b0;
    logic [1:0] tx_model_state;
    soc_packet_t tx_model_packet;
    logic [1:0] tx_model_vc;

    logic rx_model_expect_payload;
    soc_packet_header_t rx_model_header;
    logic [1:0] rx_model_vc;
    logic rx_model_valid;
    soc_packet_t rx_model_packet;
    logic [15:0] rx_model_malformed_total;

    always @(posedge clk) begin
        f_past_valid <= 1'b1;
        if (!f_past_valid)
            assume(!rst_n);

        // The two incoming ready/valid interfaces must retain the offered
        // item while stalled. Reset is allowed to cancel either transaction.
        if (f_past_valid && rst_n &&
            $past(rst_n && packet_tx_valid && !packet_tx_ready)) begin
            assume(packet_tx_valid);
            assume(packet_tx == $past(packet_tx));
        end
        if (f_past_valid && rst_n &&
            $past(rst_n && flit_rx_valid && !flit_rx_ready)) begin
            assume(flit_rx_valid);
            assume({flit_rx_data, flit_rx_header, flit_rx_vc} ==
                   $past({flit_rx_data, flit_rx_header, flit_rx_vc}));
        end

        if (!rst_n) begin
            tx_model_state <= 2'd0;
            tx_model_packet <= '0;
            tx_model_vc <= SOC_VC_REQUEST;
            rx_model_expect_payload <= 1'b0;
            rx_model_header <= '0;
            rx_model_vc <= '0;
            rx_model_valid <= 1'b0;
            rx_model_packet <= '0;
            rx_model_malformed_total <= '0;
        end else begin
            // TX reference tracks only accepted packet/flit handshakes.
            if (f_past_valid) begin
                assert(packet_tx_ready == (tx_model_state == 2'd0));
                assert(flit_tx_valid == (tx_model_state != 2'd0));
                if (tx_model_state == 2'd1) begin
                    assert(flit_tx_header);
                    assert(flit_tx_data == tx_model_packet[127:64]);
                    assert(flit_tx_vc == tx_model_vc);
                end
                if (tx_model_state == 2'd2) begin
                    assert(!flit_tx_header);
                    assert(flit_tx_data == tx_model_packet[63:0]);
                    assert(flit_tx_vc == tx_model_vc);
                end
                if (tx_model_state == 2'd3)
                    assert(1'b0);
            end

            if (tx_model_state == 2'd0) begin
                if (packet_tx_valid && packet_tx_ready) begin
                    tx_model_packet <= packet_tx;
                    tx_model_vc <=
                        (packet_tx.header.packet_type == SOC_PKT_RESPONSE ||
                         packet_tx.header.packet_type == SOC_PKT_ERROR)
                        ? SOC_VC_RESPONSE : SOC_VC_REQUEST;
                    tx_model_state <= 2'd1;
                end
            end else if (tx_model_state == 2'd1) begin
                if (flit_tx_valid && flit_tx_ready)
                    tx_model_state <= 2'd2;
            end else if (tx_model_state == 2'd2) begin
                if (flit_tx_valid && flit_tx_ready)
                    tx_model_state <= 2'd0;
            end

            // RX reference independently decodes accepted header/payload
            // flits, including malformed ordering and saturating error count.
            if (f_past_valid) begin
                assert(flit_rx_ready == !rx_model_valid);
                assert(packet_rx_valid == rx_model_valid);
                assert(malformed_total == rx_model_malformed_total);
                if (rx_model_valid)
                    assert(packet_rx == rx_model_packet);
            end

            if (rx_model_valid && packet_rx_ready)
                rx_model_valid <= 1'b0;

            if (flit_rx_valid && flit_rx_ready) begin
                if (!rx_model_expect_payload) begin
                    if (flit_rx_header && (flit_rx_vc <= SOC_VC_RESPONSE)) begin
                        rx_model_header <= soc_packet_header_t'(flit_rx_data);
                        rx_model_vc <= flit_rx_vc;
                        rx_model_expect_payload <= 1'b1;
                    end else if (rx_model_malformed_total != 16'hffff) begin
                        rx_model_malformed_total <=
                            rx_model_malformed_total + 16'd1;
                    end
                end else begin
                    if (!flit_rx_header && (flit_rx_vc == rx_model_vc)) begin
                        rx_model_packet <= {rx_model_header, flit_rx_data};
                        rx_model_valid <= 1'b1;
                    end else if (rx_model_malformed_total != 16'hffff) begin
                        rx_model_malformed_total <=
                            rx_model_malformed_total + 16'd1;
                    end
                    rx_model_expect_payload <= 1'b0;
                end
            end
        end
    end

    always @(posedge clk) begin
        cover(f_past_valid && rst_n && packet_tx_valid && packet_tx_ready);
        cover(f_past_valid && rst_n && flit_tx_valid && !flit_tx_ready);
        cover(f_past_valid && rst_n && flit_tx_valid && flit_tx_ready &&
              flit_tx_header);
        cover(f_past_valid && rst_n && flit_tx_valid && flit_tx_ready &&
              !flit_tx_header);
        cover(f_past_valid && rst_n && packet_rx_valid && !packet_rx_ready);
        cover(f_past_valid && rst_n && packet_rx_valid && packet_rx_ready);
    end
endmodule

`default_nettype wire

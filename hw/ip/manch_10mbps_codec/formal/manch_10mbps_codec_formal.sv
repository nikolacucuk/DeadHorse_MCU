`default_nettype none

module manch_10mbps_codec_formal;
    (* gclk *) wire clk_i;
    (* anyseq *) reg rst_n_i;
    (* anyseq *) reg tx_valid_i;
    (* anyseq *) reg tx_bit_i;
    (* anyseq *) reg tx_last_i;
    (* anyseq *) reg rx_active_i;
    (* anyseq *) reg rx_line_i;

    reg f_init_done = 1'b0;
    wire tx_ready_o;
    wire tx_line_o;
    wire tx_enable_o;
    wire tx_abort_o;
    wire rx_bit_valid_o;
    wire rx_bit_o;
    wire rx_frame_end_o;
    wire rx_error_o;

    manch_10mbps_codec #(
        .CLOCKS_PER_BIT(4)
    ) dut (.*);

    always @(posedge clk_i) begin
        if (!f_init_done) begin
            assume (!rst_n_i);
            f_init_done <= 1'b1;
        end else begin
            assume (rst_n_i);
        end
    end

    always @(posedge clk_i) begin
        if (f_init_done && rst_n_i) begin
            if (!tx_enable_o)
                assert (!tx_line_o);
            if (tx_abort_o) begin
                assert (!tx_enable_o);
                assert (!tx_line_o);
            end
            if (rx_bit_valid_o)
                assert ($past(rx_active_i));
            if (rx_error_o)
                assert (!rx_bit_valid_o);

            cover (tx_enable_o);
            cover (tx_abort_o);
            cover (rx_bit_valid_o);
            cover (rx_error_o);
            cover (rx_frame_end_o);
        end
    end
endmodule

`default_nettype wire

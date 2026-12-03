`timescale 1ns/1ps
`default_nettype none

module tb_manch_10mbps_smoke;
    logic clk_i = 1'b0;
    logic rst_n_i = 1'b0;
    logic tx_valid_i = 1'b0;
    logic tx_bit_i = 1'b0;
    logic tx_last_i = 1'b0;
    logic rx_active_i = 1'b0;
    logic rx_line_i = 1'b0;
    wire tx_ready_o;
    wire tx_line_o;
    wire tx_enable_o;
    wire tx_abort_o;
    wire rx_bit_valid_o;
    wire rx_bit_o;
    wire rx_frame_end_o;
    wire rx_error_o;

    always #12.5 clk_i = ~clk_i;

    manch_10mbps_codec #(
        .CLOCKS_PER_BIT(4)
    ) dut (.*);

    initial begin
        repeat (3) @(posedge clk_i);
        @(negedge clk_i);
        rst_n_i = 1'b1;
        tx_valid_i = 1'b1;
        tx_bit_i = 1'b1;
        tx_last_i = 1'b1;

        @(posedge clk_i);
        #1;
        if (!tx_enable_o || tx_line_o !== 1'b0)
            $fatal(1, "bit 1 must start low");
        tx_valid_i = 1'b0;

        @(posedge clk_i);
        #1;
        if (tx_line_o !== 1'b0)
            $fatal(1, "first half-cell duration mismatch");
        @(posedge clk_i);
        #1;
        if (tx_line_o !== 1'b1)
            $fatal(1, "bit 1 must transition low-to-high");
        @(posedge clk_i);
        #1;
        if (tx_line_o !== 1'b1)
            $fatal(1, "second half-cell duration mismatch");
        @(posedge clk_i);
        #1;
        if (tx_enable_o || tx_line_o !== 1'b0 || tx_abort_o)
            $fatal(1, "final symbol did not return to idle");

        $display("PASS: manch_10mbps_codec smoke");
        $finish;
    end
endmodule

`default_nettype wire

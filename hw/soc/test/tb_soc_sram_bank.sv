// Focused macro-bank lane/mask and synchronous-access check.
`timescale 1ns/1ps
`default_nettype none
module tb_soc_sram_bank;
    logic clk = 0;
    always #5 clk = ~clk;
    logic enable, write = 0;
    logic [9:0] address = 0;
    logic [3:0] write_mask = 0;
    logic [31:0] write_data = 0;
    wire [31:0] read_data;
    logic [31:0] expected, value;
    soc_sram_bank dut (.*);

    task automatic store(input logic [9:0] addr, input logic [31:0] data,
                         input logic [3:0] mask);
        @(negedge clk);
        address = addr; write_data = data; write_mask = mask;
        write = 1; enable = 1;
        @(negedge clk);
        enable = 0; write = 0;
    endtask

    task automatic check_word(input logic [9:0] addr, input logic [31:0] want);
        @(negedge clk);
        address = addr; enable = 1; write = 0;
        @(negedge clk);
        if (read_data !== want)
            $fatal(1, "addr=%0d got=%h expected=%h", addr, read_data, want);
        enable = 0;
    endtask

    initial begin
        // Drive a real disabled transition after model initialization. The PDK
        // model requires inactive CEN before its first asserted CEN edge.
        #1 enable = 0;
        // A nonzero first access detects a lost startup write in vendor models;
        // checking only after later accesses can conceal their initial contents.
        store(0, 32'h7654_3210, 4'hf);
        check_word(0, 32'h7654_3210);
        store(0, 32'h0, 4'hf);
        store(1023, 32'hcafe_babe, 4'hf);
        expected = 0;
        for (int mask = 0; mask < 16; mask++) begin
            value = 32'ha1b2_c3d4 ^ (32'h0101_0101 * mask);
            store(0, value, mask[3:0]);
            for (int lane = 0; lane < 4; lane++)
                if ((mask & (1 << lane)) != 0)
                    expected[8*lane +: 8] = value[8*lane +: 8];
            check_word(0, expected);
        end
        check_word(1023, 32'hcafe_babe);
        @(negedge clk);
        enable = 0; write = 1; address = 0;
        write_data = 32'hffff_ffff; write_mask = 4'hf;
        @(negedge clk);
        write = 0;
        check_word(0, expected);
        $display("PASS four SRAM lanes, all masks, edge addresses, disabled write");
        $finish;
    end
endmodule
`default_nettype wire

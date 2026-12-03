// Execute the actual compiled lite bootstrap on the emitted native LiteHart.
// The bus is a test-only SRAM/MMIO fixture, not the SoC or recovery loader.
`timescale 1ns/1ps
`default_nettype none
module tb_lite_boot;
    logic clk = 0, reset_n = 0, start = 0, irq = 0;
    always #62.5 clk = ~clk;
    logic [31:0] entry = 32'h3000_0000;
    wire bus_req, bus_bits_we, halted, clockHold;
    wire [31:0] bus_bits_addr, bus_bits_wdata;
    wire [3:0] bus_bits_be;
    logic bus_rvalid = 0, bus_err = 0;
    logic [31:0] bus_rdata = 0;
    wire bus_gnt = bus_req && !bus_rvalid;
    logic [31:0] program_words [0:13];
    string firmware_path;
    int releases = 0;
    logic qspi_handed_off = 0;

    LiteHart dut (.*);
    always @(posedge clk) begin
        if (!reset_n) begin
            bus_rvalid <= 0;
            bus_rdata <= 0;
            bus_err <= 0;
        end else begin
            bus_rvalid <= bus_gnt;
            bus_err <= 0;
            if (bus_gnt) begin
                if (!bus_bits_we && bus_bits_addr >= 32'h3000_0000 &&
                    bus_bits_addr < 32'h3000_0038) begin
                    bus_rdata <= program_words[(bus_bits_addr-32'h3000_0000) >> 2];
                end else if (bus_bits_we && bus_bits_addr == 32'h4001_3024 &&
                             bus_bits_wdata == 32'h4f57_4e01 && bus_bits_be == 4'hf) begin
                    qspi_handed_off <= 1;
                    bus_rdata <= 0;
                end else if (!bus_bits_we && bus_bits_addr == 32'h4001_301c) begin
                    if (qspi_handed_off) $fatal(1, "lite read QSPI after handoff");
                    bus_rdata <= 0;
                end else if (bus_bits_we && bus_bits_addr == 32'h4000_0304 &&
                             bus_bits_wdata == 32'h5045_5246 && bus_bits_be == 4'hf) begin
                    if (!qspi_handed_off) $fatal(1, "release before QSPI handoff");
                    releases <= releases + 1;
                    bus_rdata <= 0;
                end else begin
                    $fatal(1, "unexpected lite bus op: %h %h %b",
                           bus_bits_addr, bus_bits_wdata, bus_bits_we);
                end
            end
        end
    end
    initial begin
        if (!$value$plusargs("BOOT=%s", firmware_path)) $fatal(1, "missing BOOT path");
        $readmemh(firmware_path, program_words);
        repeat (3) @(negedge clk);
        reset_n = 1;
        @(negedge clk); start = 1;
        @(negedge clk); start = 0;
        repeat (300) @(negedge clk);
        if (releases != 1 || halted || clockHold || !dut.core.asleep)
            $fatal(1, "lite bootstrap state releases=%0d halted=%b clockHold=%b asleep=%b",
                   releases, halted, clockHold, dut.core.asleep);
        $display("PASS compiled lite bootstrap executed and issued one PERF release");
        $finish;
    end
endmodule
`default_nettype wire

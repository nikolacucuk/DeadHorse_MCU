// Check CPU-only boot authority's monotonic seal and service-epoch response.
// BOOTING -> partial/invalid writes rejected -> SEAL or FAIL -> reset epoch.
// The oracle checks one-cycle registered replies and prevents software from
// reopening a sealed/failed ROM; it does not exercise ROM image validation.
`timescale 1ns/1ps
module tb_soc_boot_control;
    logic clk = 0;
    always #5 clk = ~clk;
    logic service_reset_n = 0, core_reset_n = 0, req = 0, we = 0;
    logic [3:0] be = 4'hf;
    logic [31:0] wdata = 0;
    wire gnt, rvalid, err, boot_cpu_imem_allow, boot_done, boot_error;
    wire [31:0] rdata;
    soc_boot_control dut (.*);
    task automatic write_reg(input logic [31:0] value, input logic [3:0] mask,
                             input logic expected_error);
        @(negedge clk); req = 1; we = 1; wdata = value; be = mask;
        #1; if (!gnt) $fatal(1, "missing grant");
        @(posedge clk); #1;
        if (!rvalid || err !== expected_error) $fatal(1, "bad response");
        @(negedge clk); req = 0;
        @(posedge clk); #1; if (rvalid) $fatal(1, "duplicate response");
    endtask
    initial begin
        repeat (2) @(negedge clk);
        service_reset_n = 1; core_reset_n = 1;
        #1; if (!boot_cpu_imem_allow || boot_done || boot_error) $fatal(1, "reset state");
        write_reg(32'h5345414c, 4'h1, 1);
        if (!boot_cpu_imem_allow) $fatal(1, "partial seal changed authority");
        write_reg(32'h5345414c, 4'hf, 0);
        if (boot_cpu_imem_allow || !boot_done || boot_error) $fatal(1, "seal");
        write_reg(32'h5345414c, 4'hf, 1);
        write_reg(32'h12345678, 4'hf, 1);
        if (boot_cpu_imem_allow || !boot_done) $fatal(1, "reopened authority");
        @(negedge clk); core_reset_n = 0;
        #1; if (boot_cpu_imem_allow || boot_done || boot_error) $fatal(1, "reset hold");
        @(negedge clk); core_reset_n = 1;
        #1; if (!boot_cpu_imem_allow) $fatal(1, "new ROM epoch");
        write_reg(32'h4641494c, 4'hf, 0);
        if (boot_cpu_imem_allow || boot_done || !boot_error) $fatal(1, "failure state");
        write_reg(32'h5345414c, 4'hf, 1);
        if (!boot_error || boot_cpu_imem_allow) $fatal(1, "failure reopened");
        $display("PASS boot authority seal, reset, invalid writes and failure");
        $finish;
    end
endmodule

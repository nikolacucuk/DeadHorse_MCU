// CPU-private update register validation and sequencer drain gating.
// The LocalBus driver emulates only a CPU-side requester, not a lite master.
// descriptor writes -> bounds/arm decision -> CPU/DMA/SRAM drain -> reset-held
// update window -> validator handoff or abort/fail-closed.
// The oracle checks authorization timing and capability revocation; native DMA
// bytes and full-ROM boot are covered by the consuming integration fixture.
`timescale 1ns/1ps
`default_nettype none
module tb_soc_update_control;
    logic clk=0; always #5 clk=~clk;
    logic reset_n=0, core_reset_n=1, external_abort=0, boot_done=1;
    logic mmio_req=0, mmio_we=0;
    logic [3:0] mmio_be=4'hf;
    logic [5:0] mmio_offset=0;
    logic [31:0] mmio_wdata=0;
    wire mmio_gnt, mmio_rvalid, mmio_err;
    wire [31:0] mmio_rdata;
    logic consume_staged=0, cpu_drained=0, dma_drained=0, sram_idle=0;
    wire stop_cpu, stop_dma, stop_sram, hold_cpu_reset, imem_write_allow;
    wire window_ready, staged_valid, update_active;
    wire update_authorized, update_start;
    wire [31:0] update_address;
    wire [15:0] update_count;
    wire [4:0] update_endpoint;
    logic update_accepted=0, update_done=0, update_failed=0;
    wire validator_req, validator_busy;
    wire [31:0] validator_addr;
    logic validator_gnt=0, validator_rvalid=0, validator_err=0;
    logic [31:0] validator_rdata=0;
    soc_update_control dut (.*);

    task automatic tick;
        @(posedge clk); #1;
    endtask
    task automatic write_reg(input [5:0] offset, input [31:0] value,
                             input [3:0] be, input bit expect_error);
        @(negedge clk);
        mmio_req=1; mmio_we=1; mmio_offset=offset; mmio_wdata=value; mmio_be=be;
        while (!mmio_gnt) @(negedge clk);
        tick();
        if (!mmio_rvalid || mmio_err !== expect_error)
            $fatal(1,"MMIO offset %h error=%b expected=%b",offset,mmio_err,expect_error);
        @(negedge clk); mmio_req=0;
        tick();
    endtask
    task automatic set_descriptor(input [31:0] addr, input [31:0] count,
                                  input [31:0] endpoint, input [31:0] entry);
        write_reg(6'h04,addr,15,0);
        write_reg(6'h08,count,15,0);
        write_reg(6'h0c,endpoint,15,0);
        write_reg(6'h14,entry,15,0);
    endtask
    initial begin
        tick(); @(negedge clk); reset_n=1; tick();
        set_descriptor(32'h2000_0fff,2,1,32'h2000_0fff);
        write_reg(6'h18,32'h5550_4454,15,1); // crosses IMEM and odd entry
        set_descriptor(32'h2000_0000,1,1,32'h2000_0000);
        write_reg(6'h18,32'h5550_4454,15,1); // too short
        set_descriptor(32'h2000_0000,8,0,32'h2000_0000);
        write_reg(6'h18,32'h5550_4454,15,1); // TX endpoint
        set_descriptor(32'h2000_0000,8,1,32'h2000_0008);
        write_reg(6'h18,32'h5550_4454,15,1); // entry beyond image
        set_descriptor(32'h2000_0000,8,1,32'h2000_0000);
        write_reg(6'h18,32'hdead_beef,15,1);
        write_reg(6'h18,32'h5550_4454,3,1);
        write_reg(6'h18,32'h5550_4454,15,0);
        if (!update_active || !stop_cpu || !stop_dma)
            $fatal(1,"valid arm did not begin admission stop");
        write_reg(6'h18,32'h5550_4454,15,1); // overlapping requester
        repeat (8) begin
            tick();
            if (hold_cpu_reset || window_ready || update_authorized || stop_sram)
                $fatal(1,"released drain with offered CPU/DMA work");
        end
        @(negedge clk); cpu_drained=1; dma_drained=1;
        repeat (8) begin
            tick();
            if (window_ready || hold_cpu_reset || stop_sram)
                $fatal(1,"released drain before SRAM completed");
        end
        @(negedge clk); sram_idle=1;
        tick();
        if (!window_ready || !hold_cpu_reset || update_authorized)
            $fatal(1,"authorization preceded actual core reset");
        @(negedge clk); core_reset_n=0;
        tick();
        if (!update_authorized || !update_start)
            $fatal(1,"reset-held authorized DMA start missing");
        @(negedge clk); update_accepted=1;
        tick(); @(negedge clk); update_accepted=0;
        @(negedge clk); dma_drained=0; sram_idle=0; external_abort=1;
        tick(); @(negedge clk); external_abort=0;
        repeat (8) begin
            tick();
            if (!hold_cpu_reset || update_authorized || stop_sram || dut.seq_failed)
                $fatal(1,"abort failed to drain old offered work");
        end
        @(negedge clk); dma_drained=1; sram_idle=1;
        tick();
        if (!dut.seq_failed || !hold_cpu_reset || staged_valid)
            $fatal(1,"abort did not fail closed");
        write_reg(6'h18,32'h5550_4454,15,1);
        @(negedge clk); reset_n=0; tick();
        if (update_authorized || staged_valid || update_count!=0 || update_address!=0)
            $fatal(1,"reset retained update capability");
        $display("PASS private update bounds, overlap, drain and abort");
        $finish;
    end
endmodule
`default_nettype wire

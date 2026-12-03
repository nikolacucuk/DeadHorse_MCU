// Reset-held update-controller state and drain check; no CPU/ROM substitute.
// RUN -> drain -> reset-held DMA window -> finish drain -> validate -> restart
//                         \ abort/bad CRC -> drain -> FAILED/reset held
// Oracle checks SRAM remains available until outstanding work drains and that
// only successful validation publishes staged_valid; this is FSM-level only.
`timescale 1ns/1ps
`default_nettype none
module tb_soc_exec_update;
    logic clk = 0;
    always #5 clk = ~clk;
    logic reset_n = 0, request = 0, commit = 0, abort_update = 0;
    logic validation_done = 0, validated = 0, consume_staged = 0;
    logic cpu_drained = 0, dma_drained = 0, memory_idle = 0;
    wire stop_cpu, stop_dma, stop_sram, hold_cpu_reset;
    wire imem_write_allow, window_ready, validation_ready, failed, staged_valid;
    soc_exec_update dut (.*);

    task automatic tick;
        @(posedge clk); #1;
    endtask

    initial begin
        tick(); @(negedge clk); reset_n = 1;
        tick(); if (stop_cpu || stop_dma || hold_cpu_reset || staged_valid) $fatal(1, "reset state");
        @(negedge clk); request = 1;
        tick(); if (!stop_cpu || !stop_dma || stop_sram || hold_cpu_reset || imem_write_allow) $fatal(1, "initial drain must admit old offers");
        @(negedge clk); request = 0; cpu_drained = 1; dma_drained = 1;
        repeat (3) begin tick(); if (imem_write_allow || hold_cpu_reset) $fatal(1, "early window"); end
        @(negedge clk); memory_idle = 1;
        tick(); if (!window_ready || !hold_cpu_reset || !imem_write_allow || stop_dma) $fatal(1, "window");

        // A bad validation result cannot release or mark an image staged.
        @(negedge clk); dma_drained = 0; memory_idle = 0; commit = 1;
        tick(); if (!hold_cpu_reset || !stop_dma || stop_sram || staged_valid) $fatal(1, "invalid image drain must admit old offers");
        @(negedge clk); commit = 0;
        repeat (2) begin tick(); if (!hold_cpu_reset || validation_ready || failed) $fatal(1, "premature validation"); end
        @(negedge clk); dma_drained = 1; memory_idle = 1;
        tick(); if (!validation_ready || !hold_cpu_reset || imem_write_allow) $fatal(1, "validation admission");
        @(negedge clk); validation_done = 1; validated = 0; memory_idle = 0;
        tick(); if (!hold_cpu_reset || stop_sram || failed) $fatal(1, "invalid validation drain");
        @(negedge clk); validation_done = 0; memory_idle = 1;
        tick(); if (!failed || !hold_cpu_reset || staged_valid) $fatal(1, "invalid image not held");

        // Retry while reset-held, then publish only after the final DMA drain.
        @(negedge clk); request = 1;
        tick(); if (!window_ready || !hold_cpu_reset) $fatal(1, "retry");
        @(negedge clk); request = 0; commit = 1; validated = 1; dma_drained = 0; memory_idle = 0;
        tick(); if (!hold_cpu_reset || !stop_dma || stop_sram || staged_valid) $fatal(1, "finish drain must admit old offers");
        @(negedge clk); commit = 0;
        repeat (2) begin tick(); if (staged_valid || !hold_cpu_reset) $fatal(1, "early handoff"); end
        @(negedge clk); dma_drained = 1; memory_idle = 1;
        tick(); if (!validation_ready || staged_valid || !hold_cpu_reset) $fatal(1, "missing validation");
        @(negedge clk); validation_done = 1; memory_idle = 0;
        tick(); if (stop_sram || staged_valid || !hold_cpu_reset) $fatal(1, "validation drain must admit old offers");
        @(negedge clk); validation_done = 0;
        tick(); if (staged_valid) $fatal(1, "early validation response");
        @(negedge clk); memory_idle = 1;
        tick(); if (!staged_valid || !hold_cpu_reset || !stop_cpu) $fatal(1, "handoff reset edge");
        tick(); if (!staged_valid || hold_cpu_reset || stop_cpu) $fatal(1, "restart");
        @(negedge clk); consume_staged = 1;
        tick(); if (staged_valid) $fatal(1, "handoff not consumed");
        @(negedge clk); consume_staged = 0;

        // Abort during initial drain is remembered until all old work drains.
        cpu_drained = 0; memory_idle = 0; request = 1;
        tick();
        @(negedge clk); request = 0; abort_update = 1;
        tick(); if (hold_cpu_reset || imem_write_allow) $fatal(1, "abort before drain");
        @(negedge clk); abort_update = 0; cpu_drained = 1; memory_idle = 1;
        tick(); if (!failed || !hold_cpu_reset || staged_valid) $fatal(1, "abort not held");
        $display("PASS update drain, reset hold, invalid/abort, staged restart");
        $finish;
    end
endmodule
`default_nettype wire

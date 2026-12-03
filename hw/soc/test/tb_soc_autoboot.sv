// Autonomous trusted-loader -> retained SRAM -> native lite -> PERF release.
// The actual assembled bootstrap is checked in the vendor SRAM model.
`timescale 1ns/1ps
`default_nettype none
module tb_soc_autoboot;
    logic main_clock = 0, aon = 0, usb = 0, cold_reset_n = 1;
    always #62.5 main_clock = ~main_clock;
    always #1000 aon = ~aon; // accelerated AON for this digital test only
    always #10.4165 usb = ~usb;
    logic [11:0] input_pad;
    logic [39:0] bidir_in;
    wire [39:0] bidir_out, bidir_oe;
    wire performance_released;
    logic [31:0] expected [0:13];
    string firmware_path;
    int start_count = 0;
    always_comb begin
        input_pad = '1;
        input_pad[7] = aon;
        input_pad[8] = usb;
        input_pad[6] = 0;
        bidir_in = '1;
    end
    soc_native_platform dut (
        .main_clock, .cold_reset_n, .input_pad, .input_pu(), .input_pd(),
        .bidir_in, .bidir_out, .bidir_oe, .bidir_ie(), .bidir_cs(), .bidir_sl(),
        .bidir_pu(), .bidir_pd(), .main_core_reset_n(), .main_service_up(),
        .performance_released, .qspi_performance_owner(), .watchdog_core_reset(), .watchdog_whole_reset(),
        .watchdog_warning(), .fast_irq(), .performance_ready(1'b1),
        .mmio_req(1'b0), .mmio_addr(32'b0), .mmio_wdata(32'b0), .mmio_be(4'b0),
        .mmio_we(1'b0), .mmio_gnt(), .mmio_rvalid(), .mmio_err(), .mmio_rdata(),
        .xip_req(1'b0), .xip_addr(32'b0), .xip_gnt(), .xip_rvalid(), .xip_err(), .xip_rdata(),
        .stop_sram(1'b0), .stop_dma(1'b0), .imem_write_allow(1'b0), .boot_cpu_imem_allow(1'b0), .sram_idle(), .dma_drained(),
        .update_authorized(1'b0), .update_start(1'b0), .update_address(32'b0),
        .update_count(16'b0), .update_endpoint(5'b0), .update_accepted(), .update_done(), .update_failed(),
        .validator_active(1'b0), .validator_req(1'b0), .validator_addr(32'b0),
        .validator_gnt(), .validator_rvalid(), .validator_err(), .validator_rdata(),
        .i_req(1'b0), .i_addr(32'b0), .i_gnt(), .i_rvalid(), .i_err(), .i_rdata(),
        .d_req(1'b0), .d_addr(32'b0), .d_we(1'b0), .d_be(4'b0), .d_wdata(32'b0),
        .d_gnt(), .d_rvalid(), .d_err(), .d_rdata()
    );
    always @(posedge aon)
        if (dut.u_native.pins_liteStart) start_count <= start_count + 1;
    initial begin
        if (!$value$plusargs("BOOT=%s", firmware_path)) $fatal(1, "missing BOOT path");
        $readmemh(firmware_path, expected);
        #1 cold_reset_n = 0;
        repeat (8) @(negedge main_clock);
        cold_reset_n = 1;
        begin : wait_for_release
            for (int n = 0; n < 3000; n++) begin
                @(negedge aon);
                if (performance_released) disable wait_for_release;
            end
        end
        if (!performance_released)
            $fatal(1, "cold bootstrap did not release performance; programmed=%b start=%0d",
                   dut.u_native.pins_loaderProgrammed, start_count);
        if (start_count != 1 || !dut.u_native.pins_loaderProgrammed)
            $fatal(1, "loader did not verify/start exactly once");
        if (dut.u_native.flash.owner !== 3'd1)
            $fatal(1, "QSPI ownership was not handed to performance");
        for (int n = 0; n < 14; n++) begin
            if ({dut.u_retained.u_retained.lane3.mem[n],
                 dut.u_retained.u_retained.lane2.mem[n],
                 dut.u_retained.u_retained.lane1.mem[n],
                 dut.u_retained.u_retained.lane0.mem[n]} !== expected[n])
                $fatal(1, "retained boot word %0d mismatched", n);
        end
        $display("PASS autonomous verified lite bootstrap, retained macro, QSPI handoff and PERF release");
        $finish;
    end
endmodule
`default_nettype wire

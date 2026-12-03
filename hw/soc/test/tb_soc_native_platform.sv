// Real native lower subsystem, physical SRAM model and dedicated pad adapter.
// The external LocalBus driver stands in for the not-yet-integrated CPU.
`timescale 1ns/1ps
`default_nettype none
module tb_soc_native_platform;
    logic main_clock = 0, aon = 0, usb = 0, cold_reset_n = 0;
    always #62.5 main_clock = ~main_clock; // 8 MHz
    always #15625 aon = ~aon;             // 32 kHz
    always #10.4165 usb = ~usb;           // 48 MHz
    logic [11:0] input_pad;
    logic [39:0] bidir_in;
    wire [11:0] input_pu, input_pd;
    wire [39:0] bidir_out, bidir_oe, bidir_ie, bidir_cs, bidir_sl, bidir_pu, bidir_pd;
    wire main_core_reset_n, main_service_up, performance_released;
    wire watchdog_core_reset, watchdog_whole_reset, watchdog_warning;
    wire [14:0] fast_irq;
    logic mmio_req = 0, mmio_we = 0;
    logic [31:0] mmio_addr = 0, mmio_wdata = 0;
    logic [3:0] mmio_be = 4'hf;
    wire mmio_gnt, mmio_rvalid, mmio_err;
    wire [31:0] mmio_rdata;
    wire p_mmio_req, p_mmio_we, p_mmio_gnt, p_mmio_rvalid, p_mmio_err;
    wire [31:0] p_mmio_addr, p_mmio_wdata, p_mmio_rdata;
    wire [3:0] p_mmio_be;
    wire si_req, si_gnt, si_rvalid, si_err, sd_req, sd_gnt, sd_rvalid, sd_err, sd_we;
    wire [31:0] si_addr, si_rdata, sd_addr, sd_wdata, sd_rdata;
    wire [3:0] sd_be;
    wire xip_req, xip_gnt, xip_rvalid, xip_err;
    wire [31:0] xip_addr, xip_rdata;
    wire epoch_ready, cpu_drained;
    logic client_reset_n = 0, stop_cpu = 0;
    logic ib_i_req = 0;
    logic [31:0] ib_i_addr = 0;
    wire ib_i_gnt, ib_i_rvalid, ib_i_err;
    wire [31:0] ib_i_rdata;
    logic [31:0] read_value;
    int tx_edges [0:2];
    logic [2:0] last_tx = '1;

    // Board-level loopback through the dedicated TX and RX pad vectors.
    always_comb begin
        input_pad = '1;
        input_pad[7] = aon;
        input_pad[8] = usb;
        input_pad[6] = 0;
        for (int n = 0; n < 3; n++)
            input_pad[n] = bidir_oe[n] ? bidir_out[n] : 1'b1;
        bidir_in = '1;
    end
    always @(posedge main_clock) begin
        for (int n = 0; n < 3; n++) begin
            if (bidir_oe[n] && bidir_out[n] != last_tx[n])
                tx_edges[n] <= tx_edges[n] + 1;
            last_tx[n] <= bidir_out[n];
        end
    end
    // Ibex-compatible bus adapter: its data input is driven by the fixture.
    // ROM is deliberately never accessed in this integration test.
    soc_ibex_interconnect u_bus (
        .clk(main_clock), .service_reset_n(main_service_up),
        .client_reset_n, .stop_cpu, .epoch_ready, .cpu_drained,
        .i_req(ib_i_req), .i_addr(ib_i_addr), .i_gnt(ib_i_gnt), .i_rvalid(ib_i_rvalid),
        .i_err(ib_i_err), .i_rdata(ib_i_rdata),
        .d_req(mmio_req), .d_addr(mmio_addr), .d_we(mmio_we), .d_be(mmio_be),
        .d_wdata(mmio_wdata), .d_gnt(mmio_gnt), .d_rvalid(mmio_rvalid),
        .d_err(mmio_err), .d_rdata(mmio_rdata),
        .rom_addr(), .rom_rdata(32'b0),
        .si_req, .si_addr, .si_gnt, .si_rvalid, .si_err, .si_rdata,
        .sd_req, .sd_addr, .sd_we, .sd_be, .sd_wdata, .sd_gnt, .sd_rvalid, .sd_err, .sd_rdata,
        .mmio_req(p_mmio_req), .mmio_addr(p_mmio_addr), .mmio_wdata(p_mmio_wdata),
        .mmio_be(p_mmio_be), .mmio_we(p_mmio_we), .mmio_gnt(p_mmio_gnt),
        .mmio_rvalid(p_mmio_rvalid), .mmio_err(p_mmio_err), .mmio_rdata(p_mmio_rdata),
        .xip_req, .xip_addr, .xip_gnt, .xip_rvalid, .xip_err, .xip_rdata
    );
    soc_native_platform dut (
        .main_clock, .cold_reset_n, .input_pad, .input_pu, .input_pd,
        .bidir_in, .bidir_out, .bidir_oe, .bidir_ie, .bidir_cs, .bidir_sl, .bidir_pu, .bidir_pd,
        .main_core_reset_n, .main_service_up, .performance_released, .qspi_performance_owner(),
        .watchdog_core_reset, .watchdog_whole_reset, .watchdog_warning, .fast_irq,
        .performance_ready(1'b1),
        .mmio_req(p_mmio_req), .mmio_addr(p_mmio_addr), .mmio_wdata(p_mmio_wdata),
        .mmio_be(p_mmio_be), .mmio_we(p_mmio_we), .mmio_gnt(p_mmio_gnt),
        .mmio_rvalid(p_mmio_rvalid), .mmio_err(p_mmio_err), .mmio_rdata(p_mmio_rdata),
        .xip_req, .xip_addr, .xip_gnt, .xip_rvalid, .xip_err, .xip_rdata,
        .stop_sram(1'b0), .stop_dma(1'b0), .imem_write_allow(1'b0), .boot_cpu_imem_allow(1'b0), .sram_idle(), .dma_drained(),
        .update_authorized(1'b0), .update_start(1'b0), .update_address(32'b0),
        .update_count(16'b0), .update_endpoint(5'b0), .update_accepted(), .update_done(), .update_failed(),
        .validator_active(1'b0), .validator_req(1'b0), .validator_addr(32'b0),
        .validator_gnt(), .validator_rvalid(), .validator_err(), .validator_rdata(),
        .i_req(si_req), .i_addr(si_addr), .i_gnt(si_gnt), .i_rvalid(si_rvalid),
        .i_err(si_err), .i_rdata(si_rdata),
        .d_req(sd_req), .d_addr(sd_addr), .d_we(sd_we), .d_be(sd_be), .d_wdata(sd_wdata),
        .d_gnt(sd_gnt), .d_rvalid(sd_rvalid), .d_err(sd_err), .d_rdata(sd_rdata)
    );
    task automatic access(input logic we, input logic [31:0] addr, input logic [31:0] wdata,
                          output logic [31:0] rdata);
        int cycles;
        @(negedge main_clock);
        mmio_req = 1; mmio_we = we; mmio_addr = addr; mmio_wdata = wdata;
        cycles = 0;
        do begin
            @(posedge main_clock);
            if (++cycles > 1000) $fatal(1, "grant timeout %h", addr);
        end while (!mmio_gnt);
        @(negedge main_clock); mmio_req = 0;
        cycles = 0;
        do begin
            @(posedge main_clock);
            if (++cycles > 1000) $fatal(1, "response timeout %h", addr);
        end while (!mmio_rvalid);
        if (mmio_err) $fatal(1, "MMIO error at %h", addr);
        rdata = mmio_rdata;
    endtask
    task automatic write_reg(input logic [31:0] address, input logic [31:0] data);
        logic [31:0] ignored;
        access(1, address, data, ignored);
    endtask
    initial begin
        for (int n = 0; n < 3; n++) tx_edges[n] = 0;
        repeat (8) @(negedge main_clock);
        cold_reset_n = 1;
        client_reset_n = 1;
        repeat (4) @(posedge aon);
        repeat (10) @(posedge main_clock);
        if (!main_service_up || !epoch_ready) $fatal(1, "main service/epoch did not release");
        // Establish model CEN transition without relying on uninitialized data.
        access(0, 32'h2000_4000, 0, read_value);
        write_reg(32'h2000_4000, 32'hcafe_1234);
        access(0, 32'h2000_4000, 0, read_value);
        if (read_value !== 32'hcafe_1234) $fatal(1, "DMEM readback %h", read_value);
        // Last word of the 16-KiB DMEM (bank3) is routed and distinct from bank0.
        access(0, 32'h2000_7ffc, 0, read_value);
        write_reg(32'h2000_7ffc, 32'h7ffc_d00d);
        access(0, 32'h2000_7ffc, 0, read_value);
        if (read_value !== 32'h7ffc_d00d) $fatal(1, "DMEM top-word readback %h", read_value);
        access(0, 32'h2000_4000, 0, read_value);
        if (read_value !== 32'hcafe_1234) $fatal(1, "DMEM bank aliasing %h", read_value);
        for (int n = 0; n < 3; n++) begin
            write_reg(32'h4001_0004 + n*256, 8192);
            write_reg(32'h4001_0000 + n*256, 3);
            write_reg(32'h4001_0008 + n*256, 1);
        end
        // Launch three native transmitters before waiting for completion.
        for (int n = 0; n < 3; n++)
            write_reg(32'h4001_000c + n*256, 32'h51 + n);
        repeat (250) @(posedge main_clock);
        for (int n = 0; n < 3; n++) begin
            if (tx_edges[n] < 4) $fatal(1, "UART%0d lacked pad TX edges", n);
            access(0, 32'h4001_0014 + n*256, 0, read_value);
            if (!read_value[1]) $fatal(1, "UART%0d RX not valid status=%h", n, read_value);
            access(0, 32'h4001_0010 + n*256, 0, read_value);
            if (read_value[7:0] != 8'h51 + n)
                $fatal(1, "UART%0d RX mismatch got=%h", n, read_value);
        end
        // Stop admission without cancelling an already accepted operation.
        @(negedge main_clock); stop_cpu = 1; ib_i_req = 1; ib_i_addr = 32'h80;
        repeat (4) begin
            @(posedge main_clock);
            if (ib_i_gnt || !cpu_drained) $fatal(1, "grant while stopped");
        end
        @(negedge main_clock); ib_i_req = 0; stop_cpu = 0;

        // A core-only reset after acceptance must drain the actual SRAM write
        // while suppressing its old-epoch response, even for a short pulse.
        @(negedge main_clock);
        mmio_req = 1; mmio_we = 1; mmio_addr = 32'h2000_4004; mmio_wdata = 32'hbead_f00d;
        do @(posedge main_clock); while (!mmio_gnt);
        @(negedge main_clock); mmio_req = 0; client_reset_n = 0;
        @(negedge main_clock); client_reset_n = 1;
        repeat (12) begin
            @(posedge main_clock);
            if (mmio_rvalid || ib_i_rvalid) $fatal(1, "old epoch response leaked");
        end
        if (!epoch_ready || !cpu_drained) $fatal(1, "old epoch did not drain");
        access(0, 32'h2000_4004, 0, read_value);
        if (read_value !== 32'hbead_f00d) $fatal(1, "orphan write was lost %h", read_value);
        $display("PASS bus stop/epoch drain, DMEM and three native UART TX/RX pad loopbacks");
        $finish;
    end
endmodule
`default_nettype wire

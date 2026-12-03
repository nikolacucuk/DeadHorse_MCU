// Selected integer Ibex + native Deadhorse platform integration boundary.
//
//            Ibex instruction/data --> ordered adapter --> native buses
//                                          |                 |
//                                   external ROM data   SRAM + peripherals
//
// This module intentionally exposes the ROM and update-control contracts:
// it is not the final soc_top and cannot claim autonomous boot on its own.
//
// Reset/ownership dependencies for the performance core:
//   cold + warm + main-service + main-core + watchdog + boot + QSPI owner
//       + DMA drained
//       -> synchronized core release -> captured CPU service transactions
// A core reset is not a service reset: its accepted bus work must retire first.
`default_nettype none
module soc_ibex_platform (
`ifdef USE_POWER_PINS
    inout wire VDD, VSS,
`endif
    input wire main_clock, cold_reset_n,
    input wire [11:0] input_pad, output wire [11:0] input_pu, input_pd,
    input wire [39:0] bidir_in, output wire [39:0] bidir_out, bidir_oe, bidir_ie,
    output wire [39:0] bidir_cs, bidir_sl, bidir_pu, bidir_pd,
    output wire [31:0] rom_addr, input wire [31:0] rom_rdata,
    input wire hold_cpu_reset, stop_cpu, stop_sram, stop_dma, imem_write_allow,
    output wire cpu_drained, sram_idle, dma_drained, epoch_ready, performance_released,
    output wire boot_done, boot_error
);
    wire main_service_up, main_core_reset_n, watchdog_core_reset, qspi_performance_owner;
    wire watchdog_whole_reset, watchdog_warning;
    wire [14:0] fast_irq;
    wire core_reset_n;
    logic boot_dma_safe;
    wire i_req, i_gnt, i_rvalid, i_err, d_req, d_gnt, d_rvalid, d_err, d_we;
    wire [31:0] i_addr, i_rdata, d_addr, d_wdata, d_rdata;
    wire [3:0] d_be;
    wire si_req, si_gnt, si_rvalid, si_err, sd_req, sd_gnt, sd_rvalid, sd_err, sd_we;
    wire [31:0] si_addr, si_rdata, sd_addr, sd_wdata, sd_rdata;
    wire [3:0] sd_be;
    wire mmio_req, mmio_we, mmio_gnt, mmio_rvalid, mmio_err;
    wire [31:0] mmio_addr, mmio_wdata, mmio_rdata;
    wire [3:0] mmio_be;
    wire peripheral_req, peripheral_gnt, peripheral_rvalid, peripheral_err;
    wire [31:0] peripheral_rdata;
    wire boot_gnt, boot_rvalid, boot_err, boot_cpu_imem_allow;
    wire [31:0] boot_rdata;
    wire boot_select = mmio_addr == 32'h4000_0500;
    wire update_select = mmio_addr >= 32'h4000_0504 && mmio_addr <= 32'h4000_0520;
    wire update_gnt, update_rvalid, update_err;
    wire [31:0] update_rdata;
    wire u_stop_cpu, u_stop_dma, u_stop_sram, u_hold_reset, u_imem_allow;
    wire u_window, u_staged, u_active, u_authorized, u_start;
    wire [31:0] u_address, v_addr, v_rdata;
    wire [15:0] u_count;
    wire [4:0] u_endpoint;
    wire u_accepted, u_done, u_failed, v_req, v_gnt, v_rvalid, v_err, v_busy;
    wire effective_stop_dma = stop_dma || u_stop_dma || (!boot_done && !u_window);
    wire external_reset_ok = main_core_reset_n && !watchdog_core_reset &&
                             !watchdog_whole_reset && performance_released &&
                             qspi_performance_owner;
    logic update_reset_seen;
    wire xip_req, xip_gnt, xip_rvalid, xip_err;
    wire [31:0] xip_addr, xip_rdata;

    // CPU restart waits for the real DMA engine and peripheral fabric to
    // drain. Latch that observation for this reset epoch: live CPU MMIO can
    // make dma_drained false after release without resetting the core. This
    // avoids turning post-release activity into a second, self-induced reset.
    wire reset_prerequisites = main_service_up && main_core_reset_n &&
                              !watchdog_core_reset && !watchdog_whole_reset &&
                              performance_released && qspi_performance_owner &&
                              !hold_cpu_reset && !u_hold_reset &&
                              !(u_active && update_reset_seen);
    always_ff @(posedge main_clock or negedge reset_prerequisites) begin
        if (!reset_prerequisites) boot_dma_safe <= 1'b0;
        else if (effective_stop_dma && dma_drained) boot_dma_safe <= 1'b1;
    end
    // AON boot release and watchdog can assert reset asynchronously; native
    // ResetRelease provides synchronous release in the main clock domain.
    ResetRelease u_core_reset (
        .clk(main_clock),
        .reset_n(reset_prerequisites && boot_dma_safe),
        .released(core_reset_n)
    );
    ibex_top u_ibex (
        .clk_i(main_clock), .rst_ni(core_reset_n), .test_en_i(1'b0), .ram_cfg_i(10'b0),
        .scan_rst_ni(1'b1), .instr_rdata_intg_i(7'b0), .data_rdata_intg_i(7'b0),
        .data_wdata_intg_o(), .scramble_key_valid_i(1'b0), .scramble_key_i(128'b0),
        .scramble_nonce_i(64'b0), .scramble_req_o(), .core_sleep_o(),
        .alert_major_bus_o(), .alert_major_internal_o(), .alert_minor_o(),
        .boot_addr_i(32'b0), .crash_dump_o(),
        .data_addr_o(d_addr), .data_be_o(d_be), .data_err_i(d_err),
        .data_gnt_i(d_gnt), .data_rdata_i(d_rdata), .data_req_o(d_req),
        .data_rvalid_i(d_rvalid), .data_wdata_o(d_wdata), .data_we_o(d_we),
        .debug_req_i(1'b0), .double_fault_seen_o(),
        .fetch_enable_i(epoch_ready ? 4'h5 : 4'ha), .hart_id_i(32'd1),
        .instr_addr_o(i_addr), .instr_err_i(i_err), .instr_gnt_i(i_gnt),
        .instr_rdata_i(i_rdata), .instr_req_o(i_req), .instr_rvalid_i(i_rvalid),
        .irq_external_i(1'b0), .irq_fast_i(fast_irq), .irq_nm_i(watchdog_warning),
        .irq_software_i(1'b0), .irq_timer_i(1'b0),
        .rvfi_ext_debug_mode(), .rvfi_ext_debug_req(), .rvfi_ext_ic_scr_key_valid(),
        .rvfi_ext_irq_valid(), .rvfi_ext_mcycle(), .rvfi_ext_mhpmcounters(),
        .rvfi_ext_mhpmcountersh(), .rvfi_ext_nmi(), .rvfi_ext_nmi_int(),
        .rvfi_ext_post_mip(), .rvfi_ext_pre_mip(), .rvfi_ext_rf_wr_suppress(),
        .rvfi_halt(), .rvfi_insn(), .rvfi_intr(), .rvfi_ixl(), .rvfi_mem_addr(),
        .rvfi_mem_rdata(), .rvfi_mem_rmask(), .rvfi_mem_wdata(), .rvfi_mem_wmask(),
        .rvfi_mode(), .rvfi_order(), .rvfi_pc_rdata(), .rvfi_pc_wdata(),
        .rvfi_rd_addr(), .rvfi_rd_wdata(), .rvfi_rs1_addr(), .rvfi_rs1_rdata(),
        .rvfi_rs2_addr(), .rvfi_rs2_rdata(), .rvfi_rs3_addr(), .rvfi_rs3_rdata(),
        .rvfi_trap(), .rvfi_valid()
    );
    soc_ibex_interconnect u_bus (
        .clk(main_clock), .service_reset_n(main_service_up), .client_reset_n(core_reset_n),
        .stop_cpu(stop_cpu || u_stop_cpu), .epoch_ready, .cpu_drained,
        .i_req, .i_addr, .i_gnt, .i_rvalid, .i_err, .i_rdata,
        .d_req, .d_addr, .d_we, .d_be, .d_wdata, .d_gnt, .d_rvalid, .d_err, .d_rdata,
        .rom_addr, .rom_rdata,
        .si_req, .si_addr, .si_gnt, .si_rvalid, .si_err, .si_rdata,
        .sd_req, .sd_addr, .sd_we, .sd_be, .sd_wdata, .sd_gnt, .sd_rvalid, .sd_err, .sd_rdata,
        .mmio_req, .mmio_addr, .mmio_wdata, .mmio_be, .mmio_we,
        .mmio_gnt, .mmio_rvalid, .mmio_err, .mmio_rdata,
        .xip_req, .xip_addr, .xip_gnt, .xip_rvalid, .xip_err, .xip_rdata
    );
    // These private CPU-only addresses are decoded only on the captured
    // Ibex MMIO path; the native DMA LocalBus has no route to them. Selecting
    // the registered response from the held request preserves its owner until
    // the ordered adapter consumes the matching response.
    assign peripheral_req = mmio_req && !boot_select && !update_select;
    assign mmio_gnt = boot_select ? boot_gnt : update_select ? update_gnt : peripheral_gnt;
    assign mmio_rvalid = boot_select ? boot_rvalid : update_select ? update_rvalid : peripheral_rvalid;
    assign mmio_err = boot_select ? boot_err : update_select ? update_err : peripheral_err;
    assign mmio_rdata = boot_select ? boot_rdata : update_select ? update_rdata : peripheral_rdata;
    soc_boot_control u_boot_control (
        .clk(main_clock), .service_reset_n(main_service_up), .core_reset_n,
        .req(mmio_req && boot_select), .we(mmio_we), .be(mmio_be), .wdata(mmio_wdata),
        .gnt(boot_gnt), .rvalid(boot_rvalid), .err(boot_err), .rdata(boot_rdata),
        .boot_cpu_imem_allow, .boot_done, .boot_error
    );
    // Remember even an inter-edge external core/watchdog reset during an
    // update. A failed update remains held until the service epoch is reset.
    always_ff @(posedge main_clock or negedge main_service_up or negedge external_reset_ok) begin
        if (!main_service_up) update_reset_seen <= 1'b0;
        else if (!external_reset_ok) update_reset_seen <= 1'b1;
        else if (!u_active) update_reset_seen <= 1'b0;
    end
    soc_update_control u_update (
        .clk(main_clock), .reset_n(main_service_up), .core_reset_n,
        .external_abort(update_reset_seen || !external_reset_ok), .boot_done,
        .mmio_req(mmio_req && update_select), .mmio_we, .mmio_be,
        .mmio_offset(mmio_addr[5:0]), .mmio_wdata,
        .mmio_gnt(update_gnt), .mmio_rvalid(update_rvalid), .mmio_err(update_err),
        .mmio_rdata(update_rdata),
        .consume_staged(mmio_req && boot_select && boot_gnt && mmio_we &&
                        mmio_be == 4'hf && mmio_wdata == 32'h5345_414c),
        .cpu_drained, .dma_drained, .sram_idle,
        .stop_cpu(u_stop_cpu), .stop_dma(u_stop_dma), .stop_sram(u_stop_sram),
        .hold_cpu_reset(u_hold_reset), .imem_write_allow(u_imem_allow),
        .window_ready(u_window), .staged_valid(u_staged), .update_active(u_active),
        .update_authorized(u_authorized), .update_start(u_start), .update_address(u_address),
        .update_count(u_count), .update_endpoint(u_endpoint),
        .update_accepted(u_accepted), .update_done(u_done), .update_failed(u_failed),
        .validator_req(v_req), .validator_addr(v_addr), .validator_gnt(v_gnt),
        .validator_rvalid(v_rvalid), .validator_err(v_err), .validator_rdata(v_rdata),
        .validator_busy(v_busy)
    );
    soc_native_platform u_platform (
`ifdef USE_POWER_PINS
        .VDD, .VSS,
`endif
        .main_clock, .cold_reset_n, .input_pad, .input_pu, .input_pd,
        .bidir_in, .bidir_out, .bidir_oe, .bidir_ie, .bidir_cs, .bidir_sl, .bidir_pu, .bidir_pd,
        .main_core_reset_n, .main_service_up, .performance_released, .qspi_performance_owner,
        .watchdog_core_reset, .watchdog_whole_reset, .watchdog_warning,
        .fast_irq, .performance_ready(epoch_ready),
        .mmio_req(peripheral_req), .mmio_addr, .mmio_wdata, .mmio_be, .mmio_we,
        .mmio_gnt(peripheral_gnt), .mmio_rvalid(peripheral_rvalid),
        .mmio_err(peripheral_err), .mmio_rdata(peripheral_rdata),
        .xip_req, .xip_addr, .xip_gnt, .xip_rvalid, .xip_err, .xip_rdata,
        .stop_sram(stop_sram || u_stop_sram), .stop_dma(effective_stop_dma),
        .imem_write_allow(imem_write_allow || u_imem_allow), .boot_cpu_imem_allow,
        .sram_idle, .dma_drained,
        .update_authorized(u_authorized), .update_start(u_start), .update_address(u_address),
        .update_count(u_count), .update_endpoint(u_endpoint), .update_accepted(u_accepted),
        .update_done(u_done), .update_failed(u_failed),
        .validator_active(v_busy), .validator_req(v_req), .validator_addr(v_addr),
        .validator_gnt(v_gnt), .validator_rvalid(v_rvalid), .validator_err(v_err), .validator_rdata(v_rdata),
        .i_req(si_req), .i_addr(si_addr), .i_gnt(si_gnt), .i_rvalid(si_rvalid),
        .i_err(si_err), .i_rdata(si_rdata),
        .d_req(sd_req), .d_addr(sd_addr), .d_we(sd_we), .d_be(sd_be), .d_wdata(sd_wdata),
        .d_gnt(sd_gnt), .d_rvalid(sd_rvalid), .d_err(sd_err), .d_rdata(sd_rdata)
    );
endmodule
`default_nettype wire

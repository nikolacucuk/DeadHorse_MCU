// Native Deadhorse lower subsystem with dedicated pads and physical SRAM.
//
//              native main/XIP buses <--> future integer-CPU bus adapter
//  pads <--> SocI1Peripherals <--> DMA + split IMEM/DMEM <--> CPU SRAM ports
//                 |---- AON retained controller <--> four SRAM byte lanes
//
// This is an integration boundary, not a complete SoC: the caller must
// implement ordered CPU routing, autonomous boot and executable-update
// authorization before using it as a production top.
// Its main-clock banks and AON retained bank are distinct reset cohorts;
// reset cancels controller state, never the macro contents.
`default_nettype none
module soc_native_platform (
`ifdef USE_POWER_PINS
    inout wire VDD, VSS,
`endif
    input wire main_clock, cold_reset_n,
    input wire [11:0] input_pad,
    output wire [11:0] input_pu, input_pd,
    input wire [39:0] bidir_in,
    output wire [39:0] bidir_out, bidir_oe, bidir_ie,
    output wire [39:0] bidir_cs, bidir_sl, bidir_pu, bidir_pd,
    output wire main_core_reset_n, main_service_up, performance_released, qspi_performance_owner,
    output wire watchdog_core_reset, watchdog_whole_reset, watchdog_warning,
    output wire [14:0] fast_irq,
    input wire performance_ready,

    // Main-peripheral LocalBus: caller must retain each request through grant.
    input wire mmio_req, input wire [31:0] mmio_addr, mmio_wdata,
    input wire [3:0] mmio_be, input wire mmio_we,
    output wire mmio_gnt, mmio_rvalid, mmio_err, output wire [31:0] mmio_rdata,
    // Native XIP port accepts only aligned, performance-origin reads.
    input wire xip_req, input wire [31:0] xip_addr,
    output wire xip_gnt, xip_rvalid, xip_err, output wire [31:0] xip_rdata,
    // Split SRAM service, one outstanding globally.
    input wire stop_sram, stop_dma, imem_write_allow, boot_cpu_imem_allow,
    output wire sram_idle, dma_drained,
    input wire update_authorized, update_start,
    input wire [31:0] update_address, input wire [15:0] update_count,
    input wire [4:0] update_endpoint,
    output wire update_accepted, update_done, update_failed,
    input wire validator_active, validator_req, input wire [31:0] validator_addr,
    output wire validator_gnt, validator_rvalid, validator_err,
    output wire [31:0] validator_rdata,
    input wire i_req, input wire [31:0] i_addr,
    output wire i_gnt, i_rvalid, i_err, output wire [31:0] i_rdata,
    input wire d_req, input wire [31:0] d_addr, input wire d_we,
    input wire [3:0] d_be, input wire [31:0] d_wdata,
    output wire d_gnt, d_rvalid, d_err, output wire [31:0] d_rdata
);
    // Native pad/control signals and independent reset domains.
    wire [2:0] uart_rx, uart_tx, uart_tx_enable;
    wire spi_miso, spi_sclk, spi_mosi, spi_enable;
    wire [1:0] spi_cs_n;
    wire host_scl_in, host_sda_in, recovery_scl, recovery_sda;
    wire host_scl_low, host_sda_low, host_enable, recovery_sda_low;
    wire [3:0] qspi_dq_in, qspi_dq_out, qspi_dq_enable;
    wire qspi_sclk, qspi_sclk_enable;
    wire [1:0] qspi_cs_n, qspi_cs_enable;
    wire [8:0] actuator_out, actuator_enable;
    wire [2:0] gpio_in, gpio_out, gpio_enable;
    wire [3:0] timer_in, timer_out, timer_enable;
    wire usb_vbus, usb_dp_rx, usb_dn_rx, usb_dp_tx, usb_dn_tx;
    wire usb_tx_enable, usb_pullup, imu_drdy, aon_clock, usb_clock;
    wire warm_reset_n, main_service_reset_n, aon_service_reset_n, usb_service_reset_n;
    wire aon_service_up;
    wire [9:0] retained_address;
    wire retained_enable, retained_write;
    wire [3:0] retained_mask;
    wire [31:0] retained_wdata, retained_rdata;
    wire dma_req, dma_we, dma_gnt, dma_rvalid, dma_err;
    wire [31:0] dma_addr, dma_wdata, dma_rdata;
    wire [3:0] dma_be;
    wire [2:0] dma_origin;
    wire ram_d_gnt, ram_d_rvalid, ram_d_err;
    wire [31:0] ram_d_rdata;

    // Matching the native controller's asynchronous assertion / synchronized
    // release keeps each service controller and its physical SRAM socket in
    // one cohort. Main service reset does not substitute for the independent
    // AON service reset, and neither reset clears the SRAM array itself.
    ResetRelease u_main_reset (
        .clk(main_clock),
        .reset_n(cold_reset_n && warm_reset_n && main_service_reset_n && !watchdog_whole_reset),
        .released(main_service_up)
    );
    ResetRelease u_aon_reset (
        .clk(aon_clock),
        .reset_n(cold_reset_n && warm_reset_n && aon_service_reset_n && !watchdog_whole_reset),
        .released(aon_service_up)
    );

    soc_pad_adapter u_pads (
        .input_in(input_pad), .input_pu, .input_pd,
        .bidir_in, .bidir_out, .bidir_oe, .bidir_ie, .bidir_cs, .bidir_sl, .bidir_pu, .bidir_pd,
        .uart_rx, .uart_tx, .uart_tx_enable,
        .spi_miso, .spi_sclk, .spi_mosi, .spi_cs_n, .spi_enable,
        .host_scl_in, .host_sda_in, .recovery_scl, .recovery_sda,
        .host_scl_low, .host_sda_low, .host_enable, .recovery_sda_low,
        .qspi_dq_in, .qspi_dq_out, .qspi_dq_enable, .qspi_sclk, .qspi_sclk_enable,
        .qspi_cs_n, .qspi_cs_enable, .actuator_out, .actuator_enable,
        .gpio_in, .gpio_out, .gpio_enable, .timer_in, .timer_out, .timer_enable,
        .usb_vbus, .usb_dp_rx, .usb_dn_rx, .usb_dp_tx, .usb_dn_tx,
        .usb_tx_enable, .usb_pullup, .imu_drdy, .aon_clock, .usb_clock,
        .warm_reset_n, .main_core_reset_n, .main_service_reset_n,
        .aon_service_reset_n, .usb_service_reset_n
    );

    // The test-master pins are inert in the emitted real-lite-hart profile.
    // JTAG is not exposed because this native profile has no working transport.
    SocI1Peripherals u_native (
        .mainClock(main_clock), .coldReset_n(cold_reset_n), .warmReset_n(warm_reset_n),
        .mainServiceReset_n(main_service_reset_n),
        .main_req(mmio_req), .main_bits_addr(mmio_addr), .main_bits_wdata(mmio_wdata),
        .main_bits_be(mmio_be), .main_bits_we(mmio_we), .main_bits_origin(3'd1),
        .main_gnt(mmio_gnt), .main_rvalid(mmio_rvalid), .main_rdata(mmio_rdata), .main_err(mmio_err),
        .uartRx(uart_rx[0]), .uartTx(uart_tx[0]), .uartTxEnable(uart_tx_enable[0]),
        .pins_uartRx_0(uart_rx[1]), .pins_uartRx_1(uart_rx[2]),
        .pins_uartTx_0(uart_tx[1]), .pins_uartTx_1(uart_tx[2]),
        .pins_uartTxEnable_0(uart_tx_enable[1]), .pins_uartTxEnable_1(uart_tx_enable[2]),
        .pins_inactive_qspiDqIn(qspi_dq_in), .pins_inactive_qspiDqOut(qspi_dq_out),
        .pins_inactive_qspiDqEnable(qspi_dq_enable), .pins_inactive_qspiSclk(qspi_sclk),
        .pins_inactive_qspiSclkEnable(qspi_sclk_enable), .pins_inactive_qspiCs_n(qspi_cs_n),
        .pins_inactive_qspiCsEnable(qspi_cs_enable), .pins_inactive_actuatorOut(actuator_out),
        .pins_inactive_actuatorEnable(actuator_enable), .pins_inactive_jtagTck(1'b0),
        .pins_inactive_jtagTms(1'b0), .pins_inactive_jtagTdi(1'b0),
        .pins_inactive_jtagTdo(), .pins_inactive_jtagTdoEnable(),
        .pins_inactive_imuDrdy(imu_drdy), .pins_inactive_gpioIn(gpio_in),
        .pins_inactive_gpioOut(gpio_out), .pins_inactive_gpioEnable(gpio_enable),
        .pins_inactive_timerIn(timer_in), .pins_inactive_timerOut(timer_out),
        .pins_inactive_timerEnable(timer_enable),
        .pins_aonClock(aon_clock), .pins_usbClock(usb_clock),
        .pins_aonServiceReset_n(aon_service_reset_n), .pins_usbServiceReset_n(usb_service_reset_n),
        .pins_lite_req(1'b0), .pins_lite_bits_addr(32'b0), .pins_lite_bits_wdata(32'b0),
        .pins_lite_bits_be(4'b0), .pins_lite_bits_we(1'b0), .pins_lite_bits_origin(3'b0),
        .pins_lite_gnt(), .pins_lite_rvalid(), .pins_lite_rdata(), .pins_lite_err(),
        .pins_liteHalted(1'b0), .pins_resetReason(32'b0), .pins_crashCount(32'b0),
        .pins_liteStart(), .pins_liteEntry(), .pins_loaderLocked(), .pins_loaderBusy(),
        .pins_loaderProgrammed(), .pins_aonIrq(),
        .pins_spiMiso(spi_miso), .pins_spiTimeNow(32'b0), .pins_spiSclk(spi_sclk),
        .pins_spiMosi(spi_mosi), .pins_spiCs_n(spi_cs_n), .pins_spiEnable(spi_enable),
        .pins_i2cSclIn(host_scl_in), .pins_i2cSdaIn(host_sda_in),
        .pins_i2cSclLow(host_scl_low), .pins_i2cSdaLow(host_sda_low), .pins_i2cEnable(host_enable),
        .pins_recoveryScl(recovery_scl), .pins_recoverySda(recovery_sda),
        .pins_recoverySdaLow(recovery_sda_low), .pins_usbVbus(usb_vbus),
        .pins_usbDpRx(usb_dp_rx), .pins_usbDnRx(usb_dn_rx), .pins_usbDpTx(usb_dp_tx),
        .pins_usbDnTx(usb_dn_tx), .pins_usbTxEnable(usb_tx_enable), .pins_usbPullup(usb_pullup),
        .pins_usbWake(), .pins_usbClockRequest(), .pins_mainDemand(), .pins_aonDemand(),
        .pins_loaderWake(), .fastIrq(fast_irq), .mainHold(),
        .supervision_performanceReset(watchdog_core_reset),
        .supervision_wholeReset(watchdog_whole_reset), .supervision_warning(watchdog_warning),
        .performanceReady(performance_ready), .performanceReleased(performance_released),
        .nativeXip_req(xip_req), .nativeXip_bits_addr(xip_addr),
        .nativeXip_bits_wdata(32'b0), .nativeXip_bits_be(4'hf),
        .nativeXip_bits_we(1'b0), .nativeXip_bits_origin(3'd1),
        .nativeXip_gnt(xip_gnt), .nativeXip_rvalid(xip_rvalid), .nativeXip_rdata(xip_rdata),
        .nativeXip_err(xip_err), .qspiPerformanceOwner(qspi_performance_owner),
        .dmaQuiesce(stop_dma), .dmaDrained(dma_drained),
        .dmaUpdate_authorized(update_authorized), .dmaUpdate_start(update_start),
        .dmaUpdate_address(update_address), .dmaUpdate_count(update_count),
        .dmaUpdate_endpoint(update_endpoint), .dmaUpdate_accepted(update_accepted),
        .dmaUpdate_done(update_done), .dmaUpdate_failed(update_failed),
        .dmaMemory_req(dma_req), .dmaMemory_bits_addr(dma_addr),
        .dmaMemory_bits_wdata(dma_wdata), .dmaMemory_bits_be(dma_be), .dmaMemory_bits_we(dma_we),
        .dmaMemory_bits_origin(dma_origin), .dmaMemory_gnt(dma_gnt), .dmaMemory_rvalid(dma_rvalid),
        .dmaMemory_rdata(dma_rdata), .dmaMemory_err(dma_err),
        .retainedSram_address(retained_address), .retainedSram_enable(retained_enable),
        .retainedSram_write(retained_write), .retainedSram_mask(retained_mask),
        .retainedSram_wdata(retained_wdata), .retainedSram_rdata(retained_rdata)
    );

    // Physical SRAM macros: 32 performance (IMEM and DMEM, each four 1024x32
    // banks of four byte lanes: u_memory.u_{imem,dmem}.bank0..3.lane0..3) and
    // four retained (u_retained.u_retained.lane0..3), 36 in total.
    soc_split_sram u_memory (
`ifdef USE_POWER_PINS
        .VDD, .VSS,
`endif
        .clk(main_clock), .reset_n(main_service_up), .stop_admission(stop_sram),
        .imem_write_allow, .boot_cpu_imem_allow, .idle(sram_idle),
        .i_req, .i_addr, .i_gnt, .i_rvalid, .i_rdata, .i_err,
        .d_req(validator_active ? validator_req : d_req),
        .d_addr(validator_active ? validator_addr : d_addr),
        .d_we(validator_active ? 1'b0 : d_we), .d_be(validator_active ? 4'hf : d_be),
        .d_wdata(validator_active ? 32'b0 : d_wdata),
        .d_gnt(ram_d_gnt), .d_rvalid(ram_d_rvalid), .d_rdata(ram_d_rdata), .d_err(ram_d_err),
        .m_req(dma_req), .m_addr(dma_addr), .m_we(dma_we), .m_be(dma_be), .m_wdata(dma_wdata),
        .m_gnt(dma_gnt), .m_rvalid(dma_rvalid), .m_rdata(dma_rdata), .m_err(dma_err)
    );
    // The validator is enabled only after the CPU service has drained; its
    // busy lifetime includes a stalled offer and response, including abort.
    assign d_gnt = !validator_active && ram_d_gnt;
    assign d_rvalid = !validator_active && ram_d_rvalid;
    assign d_rdata = ram_d_rdata;
    assign d_err = ram_d_err;
    assign validator_gnt = validator_active && ram_d_gnt;
    assign validator_rvalid = validator_active && ram_d_rvalid;
    assign validator_rdata = ram_d_rdata;
    assign validator_err = ram_d_err;
    soc_retained_sram u_retained (
`ifdef USE_POWER_PINS
        .VDD, .VSS,
`endif
        .clk(aon_clock), .reset_n(aon_service_up), .address(retained_address),
        .enable(retained_enable), .write(retained_write), .mask(retained_mask),
        .wdata(retained_wdata), .rdata(retained_rdata)
    );
endmodule
`default_nettype wire

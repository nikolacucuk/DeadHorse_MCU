// Deadhorse integer MCU ASIC top, NOT production-qualified.
//
// physical pads -> native lite/peripherals -> 3 KiB retained SRAM (4 lanes)
//                    |                 |
//                    |                DMA -> split SRAM (16+16 KiB, 32 lanes)
//                    +--> selected Ibex -> ROM / native XIP / split SRAM
//
// Ibex boots only after QSPI handoff and DMA drain. The private CPU update
// controller holds reset through DMA and staged validation before restart.
// This integration is not qualified until its real update regressions pass.
//
// The wrapper deliberately contributes no second CPU or legacy peripheral:
// the generated ROM feeds the selected integer core while u_ibex_platform
// binds that core to the native Deadhorse buses, pads and memory services.
`default_nettype none
module soc_top (
`ifdef USE_POWER_PINS
    inout wire VDD, VSS,
`endif
    input wire clk_i, rst_n_i,
    input wire [11:0] input_pad_i,
    output wire [11:0] input_pad_pu_o, input_pad_pd_o,
    input wire [39:0] bidir_pad_i,
    output wire [39:0] bidir_pad_o, bidir_pad_oe_o, bidir_pad_cs_o,
    output wire [39:0] bidir_pad_sl_o, bidir_pad_ie_o, bidir_pad_pu_o, bidir_pad_pd_o,
    output wire boot_done_o, boot_error_o, output wire [2:0] boot_error_code_o
);
    wire [31:0] rom_addr, rom_rdata;
    wire cpu_drained, sram_idle, epoch_ready, performance_released;
    wire boot_done, boot_error;

    // ROM is generated reproducibly from rom_start.S + rom.c +
    // image_reader.c. Keeping the immutable words outside the native
    // peripheral block makes the CPU's reset fetch explicit; the image alone
    // does not qualify QSPI transport, fallback or production boot.
    soc_boot_rom u_rom (.address(rom_addr), .rdata(rom_rdata));
    soc_ibex_platform u_ibex_platform (
`ifdef USE_POWER_PINS
        .VDD, .VSS,
`endif
        .main_clock(clk_i), .cold_reset_n(rst_n_i),
        .input_pad(input_pad_i), .input_pu(input_pad_pu_o), .input_pd(input_pad_pd_o),
        .bidir_in(bidir_pad_i), .bidir_out(bidir_pad_o), .bidir_oe(bidir_pad_oe_o),
        .bidir_cs(bidir_pad_cs_o), .bidir_sl(bidir_pad_sl_o), .bidir_ie(bidir_pad_ie_o),
        .bidir_pu(bidir_pad_pu_o), .bidir_pd(bidir_pad_pd_o),
        .rom_addr, .rom_rdata,
        .hold_cpu_reset(1'b0), .stop_cpu(1'b0), .stop_sram(1'b0), .stop_dma(1'b0),
        .imem_write_allow(1'b0),
        .cpu_drained, .sram_idle, .dma_drained(), .epoch_ready, .performance_released,
        .boot_done, .boot_error
    );
    // Only the private ROM seal publishes boot success.
    assign boot_done_o = boot_done;
    assign boot_error_o = boot_error;
    assign boot_error_code_o = boot_error ? 3'd1 : 3'd0;
endmodule
`default_nettype wire

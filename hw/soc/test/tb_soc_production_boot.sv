// Real soc_top + native QSPI pins + GF180 SRAM models; digital NOR peer.
// cold boot/reset -> real Ibex -> UART RX/DMA update -> SRAM readback CRC
//                         -> staged ROM handoff or fail-closed reset
// Oracle checks owner-before-release, retired application entry, update writes,
// full-bank validator reads, reset/abort revocation and stalled-offer stability.
// Digital peer/model evidence only: not flash electrical or physical-pad signoff.
`timescale 1ns/1ps
`default_nettype none
module tb_soc_production_boot;
    logic clk=0, aon=0, usb=0, reset_n=1, main_service_reset_n=1;
    logic main_core_reset_n=1, warm_reset_n=1, uart_rx=1;
    logic aon_service_reset_n=1;
    always #62.5 clk=~clk;
    always #1000 aon=~aon;
    always #10.4165 usb=~usb;
    logic [11:0] inputs;
    logic [39:0] bidir_in;
    wire [39:0] bidir_out, bidir_oe;
    wire done, error;
    logic miso=1;
    logic [7:0] image [0:65535];
    integer bit_count=0, file_handle, bytes_read;
    bit reset_during_xip=0;
    bit update_mode=0, corrupt_update=0, reset_update=0;
    bit service_reset_update=0, warm_reset_update=0, resetting_update=0;
    bit abort_stall=0;
    bit core_restart=0, core_midflight=0, aon_restart=0;
    bit early_error_seen=0, update_accepted_seen=0;
    bit valid_readback_seen=0;
    integer flash_reads_after_update=0, update_mismatches=0;
    integer update_writes=0, validation_reads=0;
    logic [7:0] opcode=0;
    logic [23:0] address=0;
    string image_path;
    wire cs = !bidir_oe[15] || bidir_out[15];
    wire sclk = bidir_out[14], mosi = bidir_out[10];
    always_comb begin
        inputs='1;
        inputs[0]=uart_rx;
        inputs[6]=0; inputs[7]=aon; inputs[8]=usb; inputs[9]=warm_reset_n;
        inputs[10]=main_core_reset_n;
        inputs[11]=main_service_reset_n;
        bidir_in='1;
        bidir_in[11]=miso;
        bidir_in[36]=aon_service_reset_n;
    end
    soc_top dut (
        .clk_i(clk), .rst_n_i(reset_n),
        .input_pad_i(inputs), .input_pad_pu_o(), .input_pad_pd_o(),
        .bidir_pad_i(bidir_in), .bidir_pad_o(bidir_out), .bidir_pad_oe_o(bidir_oe),
        .bidir_pad_cs_o(), .bidir_pad_sl_o(), .bidir_pad_ie_o(), .bidir_pad_pu_o(), .bidir_pad_pd_o(),
        .boot_done_o(done), .boot_error_o(error), .boot_error_code_o()
    );
    always @(negedge cs) begin
        bit_count=0; opcode=0; address=0; miso=1;
        if (update_accepted_seen) flash_reads_after_update=flash_reads_after_update+1;
    end
    always @(posedge sclk) if (!cs) begin
        if (bit_count<8) opcode={opcode[6:0],mosi};
        else if (opcode==8'h03 && bit_count<32) address={address[22:0],mosi};
        bit_count=bit_count+1;
    end
    always @(negedge sclk) if (!cs) begin : flash_read
        integer absolute_address;
        if (opcode==8'h05 && bit_count>=8) miso=0;
        else if (opcode==8'h03 && bit_count>=32) begin
            absolute_address=address+((bit_count-32)/8);
            if (absolute_address>=24'h010000 && absolute_address<24'h020000)
                miso=image[absolute_address-24'h010000][7-((bit_count-32)%8)];
            else miso=1;
        end
    end
    always @(posedge clk)
        if (dut.u_ibex_platform.core_reset_n && !dut.u_ibex_platform.qspi_performance_owner)
            $fatal(1,"Ibex released without QSPI ownership");
    always @(posedge clk) begin
        if (core_restart && dut.u_ibex_platform.u_platform.u_native.flash.launch)
            $display("QSPI launch enabled=%b raw_select=%b can_start=%b",
                dut.u_ibex_platform.u_platform.u_native.flash.enabled,
                dut.u_ibex_platform.u_platform.u_native.flash.raw_select,
                dut.u_ibex_platform.u_platform.u_native.flash.canStart);
        if (dut.u_ibex_platform.u_platform.dma_rvalid &&
            dut.u_ibex_platform.u_platform.dma_err &&
            !dut.u_ibex_platform.u_authorized) early_error_seen=1;
        if (dut.u_ibex_platform.u_accepted) update_accepted_seen=1;
        if (update_accepted_seen && dut.u_ibex_platform.u_authorized &&
            dut.u_ibex_platform.u_platform.dma_req && dut.u_ibex_platform.u_platform.dma_gnt &&
            dut.u_ibex_platform.u_platform.dma_we) update_writes=update_writes+1;
        if (update_mode && dut.u_ibex_platform.u_update.validator_done &&
            dut.u_ibex_platform.u_update.validator_valid) valid_readback_seen=1;
        if (update_accepted_seen && !resetting_update && !valid_readback_seen && dut.u_ibex_platform.core_reset_n)
            $fatal(1,"CPU released before independent validation");
        if (update_mode && dut.u_ibex_platform.u_failed)
            $display("UPDATE native DMA failed phase=%0d",dut.u_ibex_platform.u_update.phase);
        if (update_mode && dut.u_ibex_platform.u_update.validator_done)
            $display("UPDATE validator valid=%0d crc_before_last=%h expected=%h last=%h",
                dut.u_ibex_platform.u_update.validator_valid,
                dut.u_ibex_platform.u_update.u_validator.crc,
                dut.u_ibex_platform.u_update.u_validator.expected,
                dut.u_ibex_platform.v_rdata);
        if (update_mode && dut.u_ibex_platform.v_busy && dut.u_ibex_platform.v_rvalid &&
            dut.u_ibex_platform.v_rdata !=
              (dut.u_ibex_platform.u_update.u_validator.index==0 ? (corrupt_update ? 32'h0001_0003 : 32'h0001_0001) :
               dut.u_ibex_platform.u_update.u_validator.index==4096 ? 32'h0000_0002 : 32'h0)) begin
            if (update_mismatches<8)
                $display("UPDATE mismatch word=%0d data=%h",
                    dut.u_ibex_platform.u_update.u_validator.index,dut.u_ibex_platform.v_rdata);
            update_mismatches=update_mismatches+1;
        end
        if (update_mode && dut.u_ibex_platform.v_busy && dut.u_ibex_platform.v_rvalid)
            validation_reads=validation_reads+1;
        if (dut.u_ibex_platform.u_authorized && dut.u_ibex_platform.core_reset_n)
            $fatal(1,"native update authorized with CPU out of reset");
    end
    // At 8 MHz the programmed increment 8192 produces eight clocks per bit.
    task automatic send_uart(input logic [7:0] value);
        @(negedge clk); uart_rx=0; repeat (8) @(negedge clk);
        for (int b=0;b<8;b++) begin uart_rx=value[b]; repeat (8) @(negedge clk); end
        uart_rx=1; repeat (12) @(negedge clk);
    endtask
    task automatic run_update;
        bit seen_marker, seen_accept, seen_terminal;
        seen_marker=0; seen_accept=0; seen_terminal=0;
        begin : wait_for_marker
            // Flash boot zero-fills the full 16+16-KiB SRAM image first.
            for (int n=0;n<4000000;n++) begin
                @(negedge clk);
                if (error) $fatal(1,"flash fixture boot failed");
                if (dut.u_ibex_platform.d_req && dut.u_ibex_platform.d_gnt &&
                    dut.u_ibex_platform.d_we && dut.u_ibex_platform.d_addr==32'h2000_4000 &&
                    dut.u_ibex_platform.d_wdata==1) begin
                    seen_marker=1; disable wait_for_marker;
                end
            end
        end
        if (!seen_marker) $fatal(1,"application never requested early DMA test");
        send_uart(8'ha5);
        begin : wait_for_accept
            for (int n=0;n<50000;n++) begin
                @(negedge clk);
                if (update_accepted_seen) begin seen_accept=1; disable wait_for_accept; end
            end
        end
        if (!seen_accept || !early_error_seen)
            $fatal(1,"early write was not rejected or update was not accepted: early=%0d accept=%0d phase=%0d",
                   early_error_seen,seen_accept,dut.u_ibex_platform.u_update.phase);
        if (abort_stall) begin : integrated_stalled_abort
            logic [31:0] held_address, held_data;
            logic [3:0] held_mask;
            int grants, responses;
            grants=0; responses=0;
            // Inject backpressure at the real SRAM admission gate, not at
            // the DMA grant wire: the SRAM cannot consume an ungranted offer.
            force dut.u_ibex_platform.u_platform.u_memory.stop_admission=1;
            send_uart(8'h01);
            begin : wait_offer
                for (int n=0;n<10000;n++) begin
                    @(negedge clk);
                    if (dut.u_ibex_platform.u_platform.dma_req) disable wait_offer;
                end
            end
            if (!dut.u_ibex_platform.u_platform.dma_req ||
                dut.u_ibex_platform.u_platform.dma_gnt)
                $fatal(1,"real native DMA did not present a stalled offer");
            held_address=dut.u_ibex_platform.u_platform.dma_addr;
            held_data=dut.u_ibex_platform.u_platform.dma_wdata;
            held_mask=dut.u_ibex_platform.u_platform.dma_be;
            main_core_reset_n=0;
            repeat (20) begin
                @(negedge clk);
                if (!dut.u_ibex_platform.u_platform.dma_req ||
                    dut.u_ibex_platform.u_platform.dma_gnt ||
                    dut.u_ibex_platform.dma_drained ||
                    dut.u_ibex_platform.core_reset_n ||
                    dut.u_ibex_platform.u_platform.dma_addr != held_address ||
                    dut.u_ibex_platform.u_platform.dma_wdata != held_data ||
                    dut.u_ibex_platform.u_platform.dma_be != held_mask ||
                    dut.u_ibex_platform.u_staged)
                    $fatal(1,"abort withdrew or changed stalled DMA offer");
            end
            main_core_reset_n=1;
            release dut.u_ibex_platform.u_platform.u_memory.stop_admission;
            begin : drain_offer
                for (int n=0;n<10000;n++) begin
                    @(posedge clk);
                    if (dut.u_ibex_platform.u_platform.dma_req &&
                        dut.u_ibex_platform.u_platform.dma_gnt) grants++;
                    if (dut.u_ibex_platform.u_platform.dma_rvalid) begin
                        responses++;
                        if (grants!=1 || responses!=1 ||
                            !dut.u_ibex_platform.u_platform.dma_err)
                            $fatal(1,"aborted IMEM offer not rejected after grant");
                    end
                    @(negedge clk);
                    if (dut.u_ibex_platform.u_update.seq_failed &&
                        dut.u_ibex_platform.dma_drained && responses==1)
                        disable drain_offer;
                end
            end
            if (grants!=1 || responses!=1 || !dut.u_ibex_platform.u_update.seq_failed ||
                !dut.u_ibex_platform.dma_drained || dut.u_ibex_platform.core_reset_n ||
                dut.u_ibex_platform.u_staged || valid_readback_seen ||
                flash_reads_after_update!=0)
                $fatal(1,"stalled abort failed to drain/fail closed");
            $display("PASS real UART DMA stalled offer retained, abort error response and drain");
            return;
        end
        for (int n=0;n<((reset_update || service_reset_update || warm_reset_update) ? 8 : 16384);n++) begin
            if (n==0) send_uart(corrupt_update ? 8'h03 : 8'h01);
            else if (n==2) send_uart(8'h01);
            else send_uart(8'h00);
        end
        if (reset_update) begin
            main_core_reset_n=0;
            repeat (8) @(negedge clk);
            main_core_reset_n=1;
        end
        if (service_reset_update || warm_reset_update) begin : reset_epoch
            // These reset domains invalidate the update controller itself;
            // recovery must boot the original flash image, not partial SRAM.
            if (service_reset_update) main_service_reset_n=0;
            else warm_reset_n=0;
            repeat (20) @(negedge clk);
            if (dut.u_ibex_platform.core_reset_n || dut.u_ibex_platform.u_staged ||
                dut.u_ibex_platform.u_authorized)
                $fatal(1,"service/warm reset failed to revoke update");
            resetting_update=1;
            if (service_reset_update) main_service_reset_n=1;
            else begin
                warm_reset_n=1;
                // Native loader policy deliberately invalidates warm-reset
                // image metadata; it cannot start the lite hart without a
                // fresh upload (or cold bootstrap). Check that fail-closed
                // interval before exercising the existing cold recovery.
                repeat (4000) begin
                    @(negedge clk);
                    if (dut.u_ibex_platform.core_reset_n || dut.u_ibex_platform.u_staged ||
                        dut.u_ibex_platform.u_authorized)
                        $fatal(1,"warm-reset invalidated image was restarted");
                end
                reset_n=0;
                repeat (40) @(negedge clk);
                reset_n=1;
            end
            begin : wait_for_reboot
                for (int n=0;n<4000000;n++) begin
                    @(negedge clk);
                    if (done && dut.u_ibex_platform.u_ibex.rvfi_valid &&
                        dut.u_ibex_platform.u_ibex.rvfi_pc_rdata==32'h2000_0000 &&
                        dut.u_ibex_platform.u_ibex.rvfi_insn[15:0] != 16'h0001 &&
                        !dut.u_ibex_platform.u_ibex.rvfi_trap) begin
                        seen_terminal=1; disable wait_for_reboot;
                    end
                end
            end
            if (!seen_terminal || flash_reads_after_update==0 || valid_readback_seen ||
                dut.u_ibex_platform.u_staged)
                $fatal(1,"service/warm reset did not restart original flash: entry=%b reads=%0d valid=%b staged=%b done=%b error=%b core=%b release=%b owner=%b service=%b",
                    seen_terminal,flash_reads_after_update,valid_readback_seen,
                    dut.u_ibex_platform.u_staged,done,error,dut.u_ibex_platform.core_reset_n,
                    dut.u_ibex_platform.performance_released,dut.u_ibex_platform.qspi_performance_owner,
                    dut.u_ibex_platform.main_service_up);
            $display("PASS reset-held update revoked by %s reset; flash reboot %s",
                service_reset_update ? "main-service" : "warm",
                service_reset_update ? "after service reset" : "after cold recovery");
            return;
        end
        begin : wait_for_terminal
            // 8192-word staged readback plus ROM handoff.
            for (int n=0;n<1000000;n++) begin
                @(negedge clk);
                if (corrupt_update || reset_update) begin
                    if (dut.u_ibex_platform.u_update.seq_failed) begin
                        seen_terminal=1; disable wait_for_terminal;
                    end
                end else if (done && dut.u_ibex_platform.u_ibex.rvfi_valid &&
                             dut.u_ibex_platform.u_ibex.rvfi_pc_rdata==32'h2000_0000 &&
                             dut.u_ibex_platform.u_ibex.rvfi_insn[15:0]==16'h0001 &&
                             !dut.u_ibex_platform.u_ibex.rvfi_trap) begin
                    seen_terminal=1; disable wait_for_terminal;
                end
            end
        end
        if (!seen_terminal) $fatal(1,"update terminal timeout phase=%0d seq=%0d dma_done=%0d validator=%0d",
            dut.u_ibex_platform.u_update.phase, dut.u_ibex_platform.u_update.u_sequence.state,
            dut.u_ibex_platform.u_done, dut.u_ibex_platform.v_busy);
        if ((corrupt_update || reset_update) &&
            (dut.u_ibex_platform.core_reset_n || dut.u_ibex_platform.u_staged))
            $fatal(1,"failed update did not hold CPU or revoked token");
        if (corrupt_update || reset_update) begin
            repeat (1000) begin
                @(negedge clk);
                if (dut.u_ibex_platform.core_reset_n || dut.u_ibex_platform.u_staged)
                    $fatal(1,"failed update later released CPU or retained token");
            end
        end else if (!valid_readback_seen || update_writes!=16384 ||
                     validation_reads!=8192 || update_mismatches!=0 ||
                     dut.u_ibex_platform.u_staged)
            $fatal(1,"incomplete staged handoff writes=%0d reads=%0d mismatches=%0d token=%0d",
                   update_writes,validation_reads,update_mismatches,dut.u_ibex_platform.u_staged);
        if (flash_reads_after_update != 0)
            $fatal(1,"ROM reloaded flash after staged update");
        $display("PASS real UART/native DMA update: early denied, corrupt=%0d reset=%0d",corrupt_update,reset_update);
    endtask
    task automatic wait_application;
        begin : wait_loop
            for (int n=0;n<500000;n++) begin
                @(negedge clk);
                if (error) $fatal(1,"production top boot signaled FAIL");
                if (done && dut.u_ibex_platform.u_ibex.rvfi_valid &&
                    dut.u_ibex_platform.u_ibex.rvfi_pc_rdata == 32'h2000_0000 &&
                    dut.u_ibex_platform.u_ibex.rvfi_insn[15:0] == 16'h0001 &&
                    !dut.u_ibex_platform.u_ibex.rvfi_trap)
                    disable wait_loop;
            end
        end
        if (!done || !dut.u_ibex_platform.u_ibex.rvfi_valid ||
            dut.u_ibex_platform.u_ibex.rvfi_pc_rdata != 32'h2000_0000 ||
            dut.u_ibex_platform.u_ibex.rvfi_insn[15:0] != 16'h0001 ||
            dut.u_ibex_platform.u_ibex.rvfi_trap)
            $fatal(1,"production top did not retire validated application entry");
    endtask
    initial begin
        for (int n=0;n<65536;n++) image[n]=8'hff;
        if (!$value$plusargs("IMAGE=%s",image_path)) $fatal(1,"missing IMAGE");
        reset_during_xip=$test$plusargs("MIDFLIGHT");
        update_mode=$test$plusargs("UPDATE");
        corrupt_update=$test$plusargs("CORRUPT");
        reset_update=$test$plusargs("UPDATE_RESET");
        service_reset_update=$test$plusargs("UPDATE_SERVICE_RESET");
        warm_reset_update=$test$plusargs("UPDATE_WARM_RESET");
        abort_stall=$test$plusargs("ABORT_STALL");
        core_restart=$test$plusargs("CORE_RESTART");
        core_midflight=$test$plusargs("CORE_MIDFLIGHT");
        aon_restart=$test$plusargs("AON_RESTART");
        file_handle=$fopen(image_path,"rb");
        if (!file_handle) $fatal(1,"image open failed");
        bytes_read=$fread(image,file_handle); $fclose(file_handle);
        if (bytes_read<64 || (!update_mode && bytes_read!=72)) $fatal(1,"unexpected integer fixture length");
`ifdef VERILATOR
        // Establish model initialization transitions before any clock edge.
        // This is not a hardware power-up or RDC witness.
        force dut.u_ibex_platform.core_reset_n=1;
`endif
        #1 reset_n=0;
`ifdef VERILATOR
        release dut.u_ibex_platform.core_reset_n;
        force dut.u_ibex_platform.u_platform.u_retained.u_retained.lane0.CEN=0;
        force dut.u_ibex_platform.u_platform.u_retained.u_retained.lane1.CEN=0;
        force dut.u_ibex_platform.u_platform.u_retained.u_retained.lane2.CEN=0;
        force dut.u_ibex_platform.u_platform.u_retained.u_retained.lane3.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_imem.bank0.lane0.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_imem.bank1.lane0.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_imem.bank2.lane0.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_imem.bank3.lane0.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_imem.bank0.lane1.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_imem.bank1.lane1.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_imem.bank2.lane1.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_imem.bank3.lane1.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_imem.bank0.lane2.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_imem.bank1.lane2.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_imem.bank2.lane2.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_imem.bank3.lane2.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_imem.bank0.lane3.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_imem.bank1.lane3.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_imem.bank2.lane3.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_imem.bank3.lane3.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank0.lane0.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank1.lane0.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank2.lane0.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank3.lane0.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank0.lane1.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank1.lane1.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank2.lane1.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank3.lane1.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank0.lane2.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank1.lane2.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank2.lane2.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank3.lane2.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank0.lane3.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank1.lane3.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank2.lane3.CEN=0;
        force dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank3.lane3.CEN=0;
        #1;
        release dut.u_ibex_platform.u_platform.u_retained.u_retained.lane0.CEN;
        release dut.u_ibex_platform.u_platform.u_retained.u_retained.lane1.CEN;
        release dut.u_ibex_platform.u_platform.u_retained.u_retained.lane2.CEN;
        release dut.u_ibex_platform.u_platform.u_retained.u_retained.lane3.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_imem.bank0.lane0.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_imem.bank1.lane0.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_imem.bank2.lane0.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_imem.bank3.lane0.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_imem.bank0.lane1.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_imem.bank1.lane1.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_imem.bank2.lane1.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_imem.bank3.lane1.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_imem.bank0.lane2.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_imem.bank1.lane2.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_imem.bank2.lane2.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_imem.bank3.lane2.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_imem.bank0.lane3.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_imem.bank1.lane3.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_imem.bank2.lane3.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_imem.bank3.lane3.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank0.lane0.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank1.lane0.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank2.lane0.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank3.lane0.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank0.lane1.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank1.lane1.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank2.lane1.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank3.lane1.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank0.lane2.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank1.lane2.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank2.lane2.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank3.lane2.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank0.lane3.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank1.lane3.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank2.lane3.CEN;
        release dut.u_ibex_platform.u_platform.u_memory.u_dmem.bank3.lane3.CEN;
`endif
        repeat (8) @(negedge clk);
        reset_n=1;
        if (update_mode) begin run_update(); $finish; end
        if (reset_during_xip || core_midflight) begin
            begin : wait_for_xip
                for (int n=0;n<500000;n++) begin
                    @(negedge clk);
                    if (dut.u_ibex_platform.xip_req && dut.u_ibex_platform.xip_gnt)
                        disable wait_for_xip;
                end
            end
            if (!(dut.u_ibex_platform.xip_req && dut.u_ibex_platform.xip_gnt))
                $fatal(1,"no XIP transaction to reset");
            if (core_midflight) main_core_reset_n=0;
            else main_service_reset_n=0;
            repeat (20) @(negedge clk);
            if (dut.u_ibex_platform.core_reset_n ||
                (!core_midflight && dut.u_ibex_platform.qspi_performance_owner))
                $fatal(1,"in-flight reset did not hold Ibex or revoke QSPI");
            if (core_midflight) main_core_reset_n=1;
            else main_service_reset_n=1;
        end
        wait_application();
        if (core_midflight) begin
            $display("PASS soc_top core reset during accepted XIP and flash restart");
            $finish;
        end
        if (core_restart) begin
            main_core_reset_n=0;
            repeat (20) @(negedge clk);
            if (dut.u_ibex_platform.core_reset_n ||
                !dut.u_ibex_platform.main_service_up)
                $fatal(1,"main-core reset did not isolate service");
            main_core_reset_n=1;
            wait_application();
            $display("PASS soc_top core reset and flash application restart");
            $finish;
        end
        if (aon_restart) begin
            aon_service_reset_n=0;
            repeat (8) @(negedge aon);
            if (!dut.u_ibex_platform.core_reset_n ||
                dut.u_ibex_platform.u_platform.aon_service_up ||
                !dut.u_ibex_platform.main_service_up)
                $fatal(1,"AON-service reset violated main isolation");
            // BootRelease intentionally retains its open epoch across an
            // AON service-only reset; warm/cold reset are separate policies.
            wait_application();
            aon_service_reset_n=1;
            repeat (8) @(negedge aon);
            if (!dut.u_ibex_platform.u_platform.aon_service_up ||
                !dut.u_ibex_platform.core_reset_n)
                $fatal(1,"AON-service reset release lost main execution");
            wait_application();
            $display("PASS soc_top AON-service reset isolates continuing application");
            $finish;
        end
        if (reset_during_xip)
            $display("PASS soc_top reboot after reset during active XIP");
        $display("PASS soc_top cold flash boot and application entry retirement");
        @(negedge clk); main_service_reset_n=0;
        repeat (20) @(negedge clk);
        if (dut.u_ibex_platform.core_reset_n || dut.u_ibex_platform.qspi_performance_owner)
            $fatal(1,"service reset failed to revoke boot");
        main_service_reset_n=1;
        wait_application();
        $display("PASS soc_top main-service reset and QSPI re-handoff");
        $finish;
    end
endmodule
`default_nettype wire

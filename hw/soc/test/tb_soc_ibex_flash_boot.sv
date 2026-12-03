// Experimental full integer-ROM boot against a mode-0 serial NOR fixture.
// The fixture releases the intermediate platform solely for verification;
// the production soc_top remains reset-held until all reset/update cases pass.
// A/B/golden traversal -> bounded header/payload validation -> IMEM fetch;
// optional corrupt/oversize/all-bad, trap and main-service re-handoff paths.
// Oracle inspects flash-slot traffic, copied SRAM bytes/zero-fill and fail seal.
// Digital fixture evidence only; this is not physical flash or production-top
// qualification; the real-top integration is exercised separately by
// tb_soc_production_boot, and neither fixture alone closes production signoff.
`timescale 1ns/1ps
`default_nettype none
module tb_soc_ibex_flash_boot;
    logic clk = 0, aon = 0, usb = 0, reset_n = 1;
    logic main_service_reset_n = 1;
    always #62.5 clk = ~clk;
    always #1000 aon = ~aon;
    always #10.4165 usb = ~usb;
    logic [11:0] inputs;
    logic [39:0] bidir_in;
    wire [39:0] bidir_out, bidir_oe;
    wire [31:0] rom_addr, rom_data, original_rom_data;
    wire done, error;
    bit inject_trap = 0, saw_trap_vector = 0, saw_illegal = 0;
    bit rehandoff_test = 0;
    logic miso = 1;
    logic [7:0] image [0:65535];
    string image_path;
    integer image_file, bytes_read;
    integer max_cycles = 3000000;
    integer bit_count = 0;
    integer trace_count = 0;
    integer retire_count = 0;
    integer good_slot = 0;
    bit corrupt_a = 0, oversize_a = 0, all_bad = 0, a_payload_read = 0;
    bit [2:0] slot_read = 0;
    logic [31:0] oversized_header_crc;
    logic [7:0] opcode = 0;
    logic [23:0] address = 0;
    wire flash_cs = !bidir_oe[15] || bidir_out[15];
    wire flash_clk = bidir_out[14];
    wire flash_mosi = bidir_out[10];
    function automatic [31:0] oversize_crc();
        logic [31:0] crc;
        logic [7:0] byte_value;
        crc = 32'hffffffff;
        for (int n = 0; n < 64; n++) begin
            byte_value = image[n];
            if (n == 24) byte_value = 8'h01; // IMEM size = 0x4001 (> 16 KiB)
            if (n == 25) byte_value = 8'h40;
            if (n == 26 || n == 27 || (n >= 52 && n < 56)) byte_value = 0;
            crc = crc ^ byte_value;
            for (int b = 0; b < 8; b++)
                crc = (crc >> 1) ^ ((crc & 1) ? 32'hedb88320 : 32'b0);
        end
        return ~crc;
    endfunction
    always_comb begin
        inputs = '1;
        inputs[6] = 0;
        inputs[7] = aon;
        inputs[8] = usb;
        inputs[11] = main_service_reset_n;
        bidir_in = '1;
        bidir_in[11] = miso;
    end
    soc_boot_rom u_rom (.address(rom_addr), .rdata(original_rom_data));
    // Test-only fault at the aligned boot_main entry after mtvec is established.
    assign rom_data = inject_trap && rom_addr == 32'h2a4
                    ? 32'h00000000 : original_rom_data;
    soc_ibex_platform dut (
        .main_clock(clk), .cold_reset_n(reset_n),
        .input_pad(inputs), .input_pu(), .input_pd(),
        .bidir_in, .bidir_out, .bidir_oe, .bidir_ie(), .bidir_cs(),
        .bidir_sl(), .bidir_pu(), .bidir_pd(),
        .rom_addr, .rom_rdata(rom_data),
        .hold_cpu_reset(1'b0), .stop_cpu(1'b0), .stop_sram(1'b0), .stop_dma(!done),
        .imem_write_allow(1'b0), .cpu_drained(), .sram_idle(), .dma_drained(), .epoch_ready(),
        .performance_released(), .boot_done(done), .boot_error(error)
    );
    // Board fixture, not a bypass around native QSPI. Status=ready; unused
    // slots are erased. TX is sampled at rising, RX launched falling.
    always @(negedge flash_cs) begin
        bit_count = 0;
        opcode = 0;
        address = 0;
        miso = 1;
    end
    always @(posedge flash_clk) if (!flash_cs) begin
        if (bit_count < 8) opcode = {opcode[6:0], flash_mosi};
        else if (opcode == 8'h03 && bit_count < 32)
            address = {address[22:0], flash_mosi};
        bit_count = bit_count + 1;
        // Count only bytes actually sampled, not the next bit the fixture may
        // speculatively drive before CS deasserts after the final byte.
        if (opcode == 8'h03 && bit_count > 32) begin : sampled_read
            integer absolute_address, slot;
            absolute_address = address + ((bit_count - 33) / 8);
            slot = (absolute_address >> 16) - 1;
            if (slot >= 0 && slot < 3) begin
                slot_read[slot] = 1;
                if (slot == 0 && (absolute_address & 16'hffff) >= 64)
                    a_payload_read = 1;
            end
        end
    end
    always @(negedge flash_clk) if (!flash_cs) begin
        if (opcode == 8'h05 && bit_count >= 8) miso = 0;
        else if (opcode == 8'h03 && bit_count >= 32) begin : drive_read
            integer absolute_address, slot, offset;
            logic [7:0] flash_byte;
            absolute_address = address + ((bit_count - 32) / 8);
            slot = (absolute_address >> 16) - 1;
            offset = absolute_address & 16'hffff;
            flash_byte = 8'hff;
            if (slot >= 0 && slot < 3) begin
                if (!all_bad && (slot == good_slot || (slot == 0 && (corrupt_a || oversize_a)))) begin
                    flash_byte = image[offset];
                    if (slot == 0 && corrupt_a && offset == 64)
                        flash_byte = flash_byte ^ 8'h01;
                    if (slot == 0 && oversize_a) begin
                        if (offset == 24) flash_byte = 8'h01;
                        if (offset == 25) flash_byte = 8'h40;
                        if (offset == 26 || offset == 27) flash_byte = 0;
                        if (offset >= 52 && offset < 56)
                            flash_byte = oversized_header_crc >> (8 * (offset - 52));
                    end
                end
            end
            miso = flash_byte[7 - ((bit_count - 32) % 8)];
        end
    end
    // Bounded diagnostics capture real bus requests/replies for boot failures.
    always @(posedge clk) begin
        if (dut.core_reset_n && !dut.qspi_performance_owner)
            $fatal(1, "Ibex released without QSPI performance ownership");
        if (dut.i_req && dut.i_gnt && dut.i_addr == 32'h100)
            saw_trap_vector = 1;
        if (dut.u_ibex.rvfi_valid && dut.u_ibex.rvfi_trap)
            saw_illegal = 1;
        if (retire_count < 20 && dut.u_ibex.u_ibex_core._id_stage_i_csr_access_o)
            $display("CSR access addr=%h priv=%h known=%b illegal=%b operand=%h",
                     dut.u_ibex.u_ibex_core.cs_registers_i.csr_addr_i,
                     dut.u_ibex.u_ibex_core.cs_registers_i.priv_lvl_q,
                     dut.u_ibex.u_ibex_core.cs_registers_i.known,
                     dut.u_ibex.u_ibex_core._cs_registers_i_illegal_csr_insn_o,
                     dut.u_ibex.u_ibex_core._id_stage_i_alu_operand_b_ex_o);
        if (retire_count < 20 && dut.u_ibex.rvfi_valid) begin
            $display("CPU retire pc=%h insn=%h trap=%b next=%h",
                     dut.u_ibex.rvfi_pc_rdata, dut.u_ibex.rvfi_insn,
                     dut.u_ibex.rvfi_trap, dut.u_ibex.rvfi_pc_wdata);
            retire_count = retire_count + 1;
        end
        if (trace_count < 40 && ((dut.i_req && dut.i_gnt) || (dut.d_req && dut.d_gnt))) begin
            $display("CPU grant i=%b ia=%h d=%b da=%h we=%b be=%h data=%h",
                     dut.i_req && dut.i_gnt, dut.i_addr, dut.d_req && dut.d_gnt,
                     dut.d_addr, dut.d_we, dut.d_be, dut.d_wdata);
            trace_count = trace_count + 1;
        end
        if (trace_count < 40 && (dut.i_rvalid || dut.d_rvalid))
            $display("CPU response i=%b data=%h err=%b d=%b data=%h err=%b",
                     dut.i_rvalid, dut.i_rdata, dut.i_err,
                     dut.d_rvalid, dut.d_rdata, dut.d_err);
    end
    initial begin
        for (int n = 0; n < 65536; n++) image[n] = 8'hff;
        if (!$value$plusargs("IMAGE=%s", image_path)) $fatal(1, "missing IMAGE");
        inject_trap = $test$plusargs("TRAP");
        rehandoff_test = $test$plusargs("REHANDOFF");
        corrupt_a = $test$plusargs("CORRUPT_A");
        oversize_a = $test$plusargs("OVERSIZE_A");
        all_bad = $test$plusargs("ALL_BAD");
        if ($value$plusargs("SLOT=%d", good_slot)) begin end
        if (good_slot < 0 || good_slot > 2) $fatal(1, "invalid SLOT");
        if ($value$plusargs("MAX_CYCLES=%d", max_cycles)) begin end
        image_file = $fopen(image_path, "rb");
        if (!image_file) $fatal(1, "cannot open image");
        bytes_read = $fread(image, image_file);
        $fclose(image_file);
        if (bytes_read != 72) $fatal(1, "expected the 72-byte integer linker fixture");
        oversized_header_crc = oversize_crc();
        if (oversize_a && oversized_header_crc != 32'h01170c14)
            $fatal(1, "oversized fixture header CRC differs from independent zlib calculation");
`ifdef VERILATOR
        // Establish an observable asynchronous assertion for the two-state
        // simulator before any clock edge. Hardware power-up/RDC is separate.
        force dut.core_reset_n = 1'b1;
`endif
        #1 reset_n = 0;
`ifdef VERILATOR
        release dut.core_reset_n;
        // Establish an inactive CEN transition before the first AON edge;
        // this initializes the two-state PDK model only, not hardware.
        force dut.u_platform.u_retained.u_retained.lane0.CEN = 0;
        force dut.u_platform.u_retained.u_retained.lane1.CEN = 0;
        force dut.u_platform.u_retained.u_retained.lane2.CEN = 0;
        force dut.u_platform.u_retained.u_retained.lane3.CEN = 0;
        force dut.u_platform.u_memory.u_imem.bank0.lane0.CEN = 0;
        force dut.u_platform.u_memory.u_imem.bank1.lane0.CEN = 0;
        force dut.u_platform.u_memory.u_imem.bank2.lane0.CEN = 0;
        force dut.u_platform.u_memory.u_imem.bank3.lane0.CEN = 0;
        force dut.u_platform.u_memory.u_imem.bank0.lane1.CEN = 0;
        force dut.u_platform.u_memory.u_imem.bank1.lane1.CEN = 0;
        force dut.u_platform.u_memory.u_imem.bank2.lane1.CEN = 0;
        force dut.u_platform.u_memory.u_imem.bank3.lane1.CEN = 0;
        force dut.u_platform.u_memory.u_imem.bank0.lane2.CEN = 0;
        force dut.u_platform.u_memory.u_imem.bank1.lane2.CEN = 0;
        force dut.u_platform.u_memory.u_imem.bank2.lane2.CEN = 0;
        force dut.u_platform.u_memory.u_imem.bank3.lane2.CEN = 0;
        force dut.u_platform.u_memory.u_imem.bank0.lane3.CEN = 0;
        force dut.u_platform.u_memory.u_imem.bank1.lane3.CEN = 0;
        force dut.u_platform.u_memory.u_imem.bank2.lane3.CEN = 0;
        force dut.u_platform.u_memory.u_imem.bank3.lane3.CEN = 0;
        force dut.u_platform.u_memory.u_dmem.bank0.lane0.CEN = 0;
        force dut.u_platform.u_memory.u_dmem.bank1.lane0.CEN = 0;
        force dut.u_platform.u_memory.u_dmem.bank2.lane0.CEN = 0;
        force dut.u_platform.u_memory.u_dmem.bank3.lane0.CEN = 0;
        force dut.u_platform.u_memory.u_dmem.bank0.lane1.CEN = 0;
        force dut.u_platform.u_memory.u_dmem.bank1.lane1.CEN = 0;
        force dut.u_platform.u_memory.u_dmem.bank2.lane1.CEN = 0;
        force dut.u_platform.u_memory.u_dmem.bank3.lane1.CEN = 0;
        force dut.u_platform.u_memory.u_dmem.bank0.lane2.CEN = 0;
        force dut.u_platform.u_memory.u_dmem.bank1.lane2.CEN = 0;
        force dut.u_platform.u_memory.u_dmem.bank2.lane2.CEN = 0;
        force dut.u_platform.u_memory.u_dmem.bank3.lane2.CEN = 0;
        force dut.u_platform.u_memory.u_dmem.bank0.lane3.CEN = 0;
        force dut.u_platform.u_memory.u_dmem.bank1.lane3.CEN = 0;
        force dut.u_platform.u_memory.u_dmem.bank2.lane3.CEN = 0;
        force dut.u_platform.u_memory.u_dmem.bank3.lane3.CEN = 0;
        #1;
        release dut.u_platform.u_retained.u_retained.lane0.CEN;
        release dut.u_platform.u_retained.u_retained.lane1.CEN;
        release dut.u_platform.u_retained.u_retained.lane2.CEN;
        release dut.u_platform.u_retained.u_retained.lane3.CEN;
        release dut.u_platform.u_memory.u_imem.bank0.lane0.CEN;
        release dut.u_platform.u_memory.u_imem.bank1.lane0.CEN;
        release dut.u_platform.u_memory.u_imem.bank2.lane0.CEN;
        release dut.u_platform.u_memory.u_imem.bank3.lane0.CEN;
        release dut.u_platform.u_memory.u_imem.bank0.lane1.CEN;
        release dut.u_platform.u_memory.u_imem.bank1.lane1.CEN;
        release dut.u_platform.u_memory.u_imem.bank2.lane1.CEN;
        release dut.u_platform.u_memory.u_imem.bank3.lane1.CEN;
        release dut.u_platform.u_memory.u_imem.bank0.lane2.CEN;
        release dut.u_platform.u_memory.u_imem.bank1.lane2.CEN;
        release dut.u_platform.u_memory.u_imem.bank2.lane2.CEN;
        release dut.u_platform.u_memory.u_imem.bank3.lane2.CEN;
        release dut.u_platform.u_memory.u_imem.bank0.lane3.CEN;
        release dut.u_platform.u_memory.u_imem.bank1.lane3.CEN;
        release dut.u_platform.u_memory.u_imem.bank2.lane3.CEN;
        release dut.u_platform.u_memory.u_imem.bank3.lane3.CEN;
        release dut.u_platform.u_memory.u_dmem.bank0.lane0.CEN;
        release dut.u_platform.u_memory.u_dmem.bank1.lane0.CEN;
        release dut.u_platform.u_memory.u_dmem.bank2.lane0.CEN;
        release dut.u_platform.u_memory.u_dmem.bank3.lane0.CEN;
        release dut.u_platform.u_memory.u_dmem.bank0.lane1.CEN;
        release dut.u_platform.u_memory.u_dmem.bank1.lane1.CEN;
        release dut.u_platform.u_memory.u_dmem.bank2.lane1.CEN;
        release dut.u_platform.u_memory.u_dmem.bank3.lane1.CEN;
        release dut.u_platform.u_memory.u_dmem.bank0.lane2.CEN;
        release dut.u_platform.u_memory.u_dmem.bank1.lane2.CEN;
        release dut.u_platform.u_memory.u_dmem.bank2.lane2.CEN;
        release dut.u_platform.u_memory.u_dmem.bank3.lane2.CEN;
        release dut.u_platform.u_memory.u_dmem.bank0.lane3.CEN;
        release dut.u_platform.u_memory.u_dmem.bank1.lane3.CEN;
        release dut.u_platform.u_memory.u_dmem.bank2.lane3.CEN;
        release dut.u_platform.u_memory.u_dmem.bank3.lane3.CEN;
`endif
        repeat (8) @(negedge clk);
        reset_n = 1;
        begin : wait_for_application
            for (int n = 0; n < max_cycles; n++) begin
                @(negedge clk);
                if (error && !inject_trap && !all_bad) $fatal(1, "ROM signaled boot failure");
                if (inject_trap && error && saw_trap_vector && saw_illegal && !done)
                    disable wait_for_application;
                if (all_bad && error && !done && slot_read == 3'b111)
                    disable wait_for_application;
                if (!inject_trap && !all_bad && done && dut.i_req && dut.i_addr[31:14] == 18'h08000)
                    disable wait_for_application;
            end
        end
        if (inject_trap) begin
            if (!(error && saw_trap_vector && saw_illegal && !done))
                $fatal(1, "exception did not reach FAIL: error=%b vector=%b trap=%b done=%b",
                       error, saw_trap_vector, saw_illegal, done);
            $display("PASS real Ibex exception reaches aligned trap and FAIL");
        end else if (all_bad) begin
            if (!(error && !done && slot_read == 3'b111))
                $fatal(1, "all-bad did not fail closed: error=%b done=%b slots=%b", error, done, slot_read);
            $display("PASS real Ibex all-bad slots fail closed");
        end else begin
            if (!done || dut.i_addr[31:14] != 18'h08000)
                $fatal(1, "no application fetch: done=%b error=%b pc=%h release=%b reset=%b epoch=%b bus=%0d QSPI opcode=%h address=%h",
                       done, error, dut.i_addr, dut.performance_released, dut.core_reset_n,
                       dut.epoch_ready, dut.u_bus.state, opcode, address);
            if (!slot_read[good_slot] || (good_slot != 0 && !slot_read[0]))
                $fatal(1, "expected slot traversal not observed: slots=%b target=%0d", slot_read, good_slot);
            if (oversize_a && a_payload_read)
                $fatal(1, "oversized slot A caused a payload read");
            if ({dut.u_platform.u_memory.u_imem.bank0.lane3.mem[0],
                 dut.u_platform.u_memory.u_imem.bank0.lane2.mem[0],
                 dut.u_platform.u_memory.u_imem.bank0.lane1.mem[0],
                 dut.u_platform.u_memory.u_imem.bank0.lane0.mem[0]} !==
                {image[67], image[66], image[65], image[64]})
                $fatal(1, "IMEM fixture bytes differ from validated image");
            if ({dut.u_platform.u_memory.u_dmem.bank0.lane3.mem[0],
                 dut.u_platform.u_memory.u_dmem.bank0.lane2.mem[0],
                 dut.u_platform.u_memory.u_dmem.bank0.lane1.mem[0],
                 dut.u_platform.u_memory.u_dmem.bank0.lane0.mem[0]} !==
                {image[71], image[70], image[69], image[68]})
                $fatal(1, "DMEM fixture bytes differ from validated image");
            for (int n = 1; n < 5; n++) begin
                if ({dut.u_platform.u_memory.u_dmem.bank0.lane3.mem[n],
                     dut.u_platform.u_memory.u_dmem.bank0.lane2.mem[n],
                     dut.u_platform.u_memory.u_dmem.bank0.lane1.mem[n],
                     dut.u_platform.u_memory.u_dmem.bank0.lane0.mem[n]} !== 32'b0)
                    $fatal(1, "DMEM zero-fill mismatch at word %0d", n);
            end
            $display("PASS real Ibex ROM, native QSPI, slot %0d validation and IMEM fetch", good_slot);
            if (rehandoff_test) begin
                @(negedge clk); main_service_reset_n = 0;
                repeat (20) @(negedge clk);
                if (dut.core_reset_n || dut.qspi_performance_owner)
                    $fatal(1, "main service reset did not hold Ibex and revoke QSPI ownership");
                main_service_reset_n = 1;
                begin : wait_for_reboot
                    for (int n = 0; n < max_cycles; n++) begin
                        @(negedge clk);
                        if (error) $fatal(1, "re-handoff reboot failed");
                        if (done && dut.i_req && dut.i_addr[31:14] == 18'h08000)
                            disable wait_for_reboot;
                    end
                end
                if (!done || dut.i_addr[31:14] != 18'h08000 || !dut.qspi_performance_owner)
                    $fatal(1, "no boot after main-service QSPI re-handoff");
                $display("PASS QSPI re-handoff and real Ibex reboot after main-service reset");
            end
        end
        $finish;
    end
endmodule
`default_nettype wire

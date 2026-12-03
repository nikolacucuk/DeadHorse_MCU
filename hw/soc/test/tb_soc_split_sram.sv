// Standalone split-memory protocol check against the functional macro model.
//   CPU I/D + DMA -> one outstanding slot -> IMEM/DMEM four-byte lanes
// Oracle pairs each grant with one matching response and checks data/errors,
// byte masks, authorization, stop/drain, reset cancellation and arbitration.
// This models macro protocol, not PDK timing or routed half-cycle closure.
`timescale 1ns/1ps
`default_nettype none
module tb_soc_split_sram;
    logic clk = 0;
    // Match the intended 8 MHz main-clock profile.
    always #62.5 clk = ~clk;
    logic reset_n = 0, stop_admission = 0, imem_write_allow = 0, boot_cpu_imem_allow = 0;
    wire idle;
    logic i_req = 0, d_req = 0, m_req = 0;
    logic [31:0] i_addr = 0, d_addr = 0, m_addr = 0;
    logic d_we = 0, m_we = 0;
    logic [3:0] d_be = 0, m_be = 0;
    logic [31:0] d_wdata = 0, m_wdata = 0;
    wire i_gnt, i_rvalid, i_err, d_gnt, d_rvalid, d_err, m_gnt, m_rvalid, m_err;
    wire [31:0] i_rdata, d_rdata, m_rdata;
    logic outstanding = 0;
    int expected_owner = 0, grants = 0, responses = 0, cancelled = 0;
    logic [31:0] expected_imem, expected_dmem, pattern;
    soc_split_sram dut (.*);

    // Independent edge-sampled scoreboard: no duplicate grant or response and
    // every response belongs to the last accepted master, including errors.
    always @(posedge clk) begin
        if (!reset_n) begin
            if (outstanding) cancelled = cancelled + 1;
            outstanding = 0;
        end else begin
            if ((i_gnt && i_req) || (d_gnt && d_req) || (m_gnt && m_req)) begin
                if (outstanding || (i_gnt + d_gnt + m_gnt) != 1)
                    $fatal(1, "overlapping or multiple grants");
                outstanding = 1;
                expected_owner = i_gnt ? 0 : d_gnt ? 1 : 2;
                grants = grants + 1;
            end
            if (i_rvalid || d_rvalid || m_rvalid) begin
                if (!outstanding || (i_rvalid + d_rvalid + m_rvalid) != 1 ||
                    (i_rvalid && expected_owner != 0) ||
                    (d_rvalid && expected_owner != 1) ||
                    (m_rvalid && expected_owner != 2))
                    $fatal(1, "orphan, duplicate or wrong-owner response");
                outstanding = 0;
                responses = responses + 1;
            end
        end
    end

    // Physical-bank monitor. Across both arrays at most one 1024x32 bank (four
    // macros) may see an enable at a macro sampling edge, it must be the bank
    // and array captured at grant, and error responses must enable none.
    //   IMEM 0x2000_0000..3FFF / DMEM 0x2000_4000..7FFF, bank = addr[13:12]
    int enabled_banks, bank_samples[8];
    logic [3:0] enabled_vec;
    always @(posedge clk) begin
        enabled_banks = dut.u_imem.bank0_enable + dut.u_imem.bank1_enable +
                        dut.u_imem.bank2_enable + dut.u_imem.bank3_enable +
                        dut.u_dmem.bank0_enable + dut.u_dmem.bank1_enable +
                        dut.u_dmem.bank2_enable + dut.u_dmem.bank3_enable;
        if (enabled_banks > 1) $fatal(1, "more than one SRAM bank enabled");
        if (enabled_banks == 1) begin
            if (dut.response_bad) $fatal(1, "bank enabled for an error response");
            if (dut.response_dmem ? !dut.dmem_enable : !dut.imem_enable)
                $fatal(1, "enabled bank is in the wrong array");
            enabled_vec = dut.response_dmem ?
                {dut.u_dmem.bank3_enable, dut.u_dmem.bank2_enable,
                 dut.u_dmem.bank1_enable, dut.u_dmem.bank0_enable} :
                {dut.u_imem.bank3_enable, dut.u_imem.bank2_enable,
                 dut.u_imem.bank1_enable, dut.u_imem.bank0_enable};
            if (!enabled_vec[dut.held_bank])
                $fatal(1, "enabled bank is not the bank captured at grant");
            bank_samples[(dut.response_dmem ? 4 : 0) + dut.held_bank] =
                bank_samples[(dut.response_dmem ? 4 : 0) + dut.held_bank] + 1;
        end
    end

    task automatic access(input int owner, input logic [31:0] addr,
                          input logic we, input logic [3:0] be,
                          input logic [31:0] data, input logic expect_error,
                          input logic [31:0] expect_data);
        @(negedge clk);
        case (owner)
            0: begin i_req = 1; i_addr = addr; end
            1: begin d_req = 1; d_addr = addr; d_we = we; d_be = be; d_wdata = data; end
            2: begin m_req = 1; m_addr = addr; m_we = we; m_be = be; m_wdata = data; end
            default: $fatal(1, "bad owner");
        endcase
        #1;
        if (!(owner == 0 ? i_gnt : owner == 1 ? d_gnt : m_gnt))
            $fatal(1, "missing grant owner=%0d", owner);
        @(posedge clk); #1;
        if (i_rvalid || d_rvalid || m_rvalid || idle)
            $fatal(1, "early response or idle after grant");
        @(negedge clk);
        i_req = 0; d_req = 0; m_req = 0;
        // Producers may change their bus after grant; the macro must use the
        // captured transaction, not these deliberately conflicting values.
        i_addr = 32'h2000_3ff8;
        d_addr = 32'h2000_7ff8; d_wdata = 32'hdead_beef; d_be = 4'h0; d_we = 0;
        m_addr = 32'h2000_3ff8; m_wdata = 32'hface_cafe; m_be = 4'h0; m_we = 0;
        #1;
        if (i_gnt || d_gnt || m_gnt) $fatal(1, "grant while outstanding");
        @(posedge clk); #1;
        case (owner)
            0: if (!i_rvalid || i_err !== expect_error || i_rdata !== expect_data) $fatal(1, "bad i response %h %b", i_rdata, i_err);
            1: if (!d_rvalid || d_err !== expect_error || d_rdata !== expect_data) $fatal(1, "bad d response %h %b", d_rdata, d_err);
            2: if (!m_rvalid || m_err !== expect_error || m_rdata !== expect_data) $fatal(1, "bad m response %h %b", m_rdata, m_err);
        endcase
        @(posedge clk); #1;
        if (i_rvalid || d_rvalid || m_rvalid || !idle) $fatal(1, "response did not drain");
    endtask

    initial begin
        repeat (2) @(negedge clk);
        reset_n = 1;
        imem_write_allow = 1;
        access(1, 32'h2000_0000, 1, 4'hf, 32'h1122_3344, 0, 0);
        access(1, 32'h2000_4000, 1, 4'hf, 32'h1357_9bdf, 0, 0);
        imem_write_allow = 0;
        access(1, 32'h2000_0000, 1, 4'hf, 32'hdead_beef, 1, 0);
        access(0, 32'h2000_0000, 0, 0, 0, 0, 32'h1122_3344);
        boot_cpu_imem_allow = 1;
        access(2, 32'h2000_0000, 1, 4'hf, 32'hdead_beef, 1, 0);
        access(1, 32'h2000_0000, 1, 4'hf, 32'h1122_3344, 0, 0);
        boot_cpu_imem_allow = 0;
        imem_write_allow = 1;
        access(2, 32'h2000_0000, 1, 4'h5, 32'haabb_ccdd, 0, 0);
        access(0, 32'h2000_0000, 0, 0, 0, 0, 32'h11bb_33dd);
        access(2, 32'h2000_4000, 1, 4'ha, 32'haabb_ccdd, 0, 0);
        access(1, 32'h2000_4000, 0, 0, 0, 0, 32'haa57_ccdf);
        access(2, 32'h2000_7ffc, 1, 4'hf, 32'h1234_5678, 0, 0);
        access(1, 32'h2000_7ffc, 0, 0, 0, 0, 32'h1234_5678);
        access(0, 32'h2000_4000, 0, 0, 0, 1, 0);
        access(1, 32'h2000_8000, 0, 0, 0, 1, 0);
        access(2, 32'h2000_4002, 0, 0, 0, 1, 0);

        // Bank boundaries: the same word offset (0x000 and 0xFFC) in every
        // 4-KiB bank of both arrays holds a distinct value, so a dropped or
        // stuck addr[13:12] bank bit would alias and fail the readback.
        // Bank0 word 0 of each array keeps its earlier value for later checks.
        //   IMEM bank0..3: 0x2000_0000/1000/2000/3000
        //   DMEM bank0..3: 0x2000_4000/5000/6000/7000
        for (int arr = 0; arr < 2; arr++)
            for (int b = 0; b < 4; b++)
                for (int off = 0; off < 2; off++)
                    if (b != 0 || off != 0)
                        access(arr == 0 ? 2 : 1,
                               32'h2000_0000 + arr * 32'h4000 + b * 32'h1000 + off * 32'h0ffc,
                               1, 4'hf, 32'hb000_0000 | (arr << 16) | (b << 8) | off, 0, 0);
        for (int arr = 0; arr < 2; arr++)
            for (int b = 0; b < 4; b++)
                for (int off = 0; off < 2; off++)
                    if (b != 0 || off != 0)
                        access(arr == 0 ? 0 : 2,
                               32'h2000_0000 + arr * 32'h4000 + b * 32'h1000 + off * 32'h0ffc,
                               0, 0, 0, 0, 32'hb000_0000 | (arr << 16) | (b << 8) | off);
        access(0, 32'h2000_0000, 0, 0, 0, 0, 32'h11bb_33dd);
        access(1, 32'h2000_4000, 0, 0, 0, 0, 32'haa57_ccdf);
        // Last IMEM word fetches; first DMEM word is not executable; last
        // DMEM word is valid; 0x2000_8000 is the first decode error.
        access(0, 32'h2000_3ffc, 0, 0, 0, 0, 32'hb000_0301);
        access(0, 32'h2000_4000, 0, 0, 0, 1, 0);
        access(2, 32'h2000_7ffc, 0, 0, 0, 0, 32'hb001_0301);
        access(2, 32'h2000_8000, 1, 4'hf, 32'hdead_beef, 1, 0);
        access(1, 32'h2000_7ffc, 0, 0, 0, 0, 32'hb001_0301);
        // Restore the word the earlier 0x2000_7FFC check wrote, for clarity.
        access(2, 32'h2000_7ffc, 1, 4'hf, 32'h1234_5678, 0, 0);

        // Exercise every mask through each bank, alternately using CPU and DMA.
        access(1, 32'h2000_0020, 1, 4'hf, 0, 0, 0);
        access(2, 32'h2000_4020, 1, 4'hf, 0, 0, 0);
        expected_imem = 0; expected_dmem = 0;
        for (int mask = 0; mask < 16; mask++) begin
            pattern = 32'h8123_4567 ^ (32'h0102_0408 * mask);
            access(mask % 2 == 0 ? 1 : 2, 32'h2000_0020, 1, mask[3:0], pattern, 0, 0);
            access(mask % 2 == 0 ? 2 : 1, 32'h2000_4020, 1, mask[3:0], ~pattern, 0, 0);
            for (int lane = 0; lane < 4; lane++) begin
                if ((mask & (1 << lane)) != 0) begin
                    expected_imem[8*lane +: 8] = pattern[8*lane +: 8];
                    expected_dmem[8*lane +: 8] = ~pattern[8*lane +: 8];
                end
            end
            access(0, 32'h2000_0020, 0, 0, 0, 0, expected_imem);
            access(1, 32'h2000_4020, 0, 0, 0, 0, expected_dmem);
        end

        // Stop admission during an accepted transfer; its response still
        // drains exactly once before idle becomes a usable acknowledgement.
        @(negedge clk); d_req = 1; d_addr = 32'h2000_4000; d_we = 0;
        #1; if (!d_gnt) $fatal(1, "missing pre-stop grant");
        @(posedge clk); #1; stop_admission = 1;
        @(negedge clk); d_req = 0; m_req = 1; m_addr = 32'h2000_4000;
        #1; if (idle || m_gnt) $fatal(1, "stop did not preserve outstanding transfer");
        @(posedge clk); #1; if (!d_rvalid || d_rdata !== 32'haa57_ccdf) $fatal(1, "stopped drain response");
        @(posedge clk); #1; if (!idle || m_gnt || d_rvalid) $fatal(1, "stopped drain did not settle");
        @(negedge clk); m_req = 0; stop_admission = 0;

        // Reset before the macro sampling edge cancels the accepted request;
        // no orphan response or uncommitted write may appear after restart.
        @(negedge clk); imem_write_allow = 1; m_req = 1;
        m_addr = 32'h2000_0000; m_we = 1; m_be = 4'hf; m_wdata = 32'hdeaf_babe;
        #1; if (!m_gnt) $fatal(1, "missing reset-cancel grant");
        @(posedge clk); #1; reset_n = 0; m_req = 0;
        repeat (2) @(negedge clk);
        reset_n = 1;
        access(0, 32'h2000_0000, 0, 0, 0, 0, 32'h11bb_33dd);

        // Admission stop occurs before idle is used as a drain acknowledgement.
        @(negedge clk); stop_admission = 1; d_req = 1; d_addr = 32'h2000_4000; d_we = 0;
        #1; if (d_gnt || !idle) $fatal(1, "stop did not block grant");
        repeat (3) @(negedge clk);
        if (d_gnt || d_rvalid) $fatal(1, "stopped request advanced");
        d_req = 0; stop_admission = 0;

        // Reset arbitration while preserving the physical SRAM contents.
        reset_n = 0; repeat (2) @(negedge clk); reset_n = 1;
        i_req = 1; i_addr = 32'h2000_0000;
        d_req = 1; d_addr = 32'h2000_4000; d_we = 0;
        m_req = 1; m_addr = 32'h2000_4000; m_we = 0;
        #1; if (!i_gnt || d_gnt || m_gnt) $fatal(1, "round robin i grant");
        @(posedge clk); #1; if (i_rvalid || d_gnt || m_gnt) $fatal(1, "early i response");
        @(negedge clk); i_req = 0;
        @(posedge clk); #1; if (!i_rvalid || i_rdata !== 32'h11bb_33dd) $fatal(1, "i response");
        @(posedge clk); #1;
        @(negedge clk); #1; if (!d_gnt || m_gnt) $fatal(1, "round robin d grant");
        @(posedge clk); #1; if (d_rvalid || m_gnt) $fatal(1, "early d response");
        @(negedge clk); d_req = 0;
        @(posedge clk); #1; if (!d_rvalid || d_rdata !== 32'haa57_ccdf) $fatal(1, "d response");
        @(posedge clk); #1;
        @(negedge clk); #1; if (!m_gnt) $fatal(1, "round robin m grant");
        @(posedge clk); #1; if (m_rvalid) $fatal(1, "early m response");
        @(negedge clk); m_req = 0;
        @(posedge clk); #1; if (!m_rvalid || m_rdata !== 32'haa57_ccdf) $fatal(1, "m response");
        @(posedge clk); #1; if (!idle || i_rvalid || d_rvalid || m_rvalid) $fatal(1, "drain");
        if (outstanding || grants != responses + cancelled || cancelled != 1)
            $fatal(1, "grant/response/reset count mismatch %0d/%0d/%0d", grants, responses, cancelled);
        for (int b = 0; b < 8; b++)
            if (bank_samples[b] == 0) $fatal(1, "%s bank%0d never enabled", b < 4 ? "IMEM" : "DMEM", b % 4);
        $display("PASS split SRAM 16+16 KiB, 8 banks one-hot, boundaries, CPU/DMA masks, authorization, errors, stop, reset, arbitration");
        $finish;
    end
endmodule
`default_nettype wire

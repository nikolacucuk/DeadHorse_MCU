// Staged readback against the real split SRAM and pinned GF180 macro model.
// Fill both 16-KiB arrays (all eight 1024x32 banks) -> independently read all lanes -> corrupt each bank -> reject.
// The oracle exercises the real socket wiring/model, not physical timing closure.
`timescale 1ns/1ps
`default_nettype none
module tb_soc_validator_sram;
    logic clk = 0, reset_n = 0, allow = 1;
    always #62.5 clk = ~clk;
    logic m_req = 0, m_we = 1;
    logic [31:0] m_addr = 0, m_wdata = 0;
    wire m_gnt, m_rvalid, m_err;
    wire [31:0] m_rdata;
    logic start = 0;
    wire v_req, v_gnt, v_rvalid, v_err, v_done, v_valid;
    wire [31:0] v_addr, v_rdata;
    soc_split_sram u_memory (
        .clk, .reset_n, .stop_admission(1'b0), .imem_write_allow(allow),
        .boot_cpu_imem_allow(1'b0), .idle(),
        .i_req(1'b0), .i_addr(32'b0), .i_gnt(), .i_rvalid(), .i_rdata(), .i_err(),
        .d_req(v_req), .d_addr(v_addr), .d_we(1'b0), .d_be(4'hf), .d_wdata(32'b0),
        .d_gnt(v_gnt), .d_rvalid(v_rvalid), .d_rdata(v_rdata), .d_err(v_err),
        .m_req, .m_addr, .m_we, .m_be(4'hf), .m_wdata, .m_gnt, .m_rvalid, .m_rdata, .m_err
    );
    soc_staged_validator u_validator (
        .clk, .reset_n, .start, .abort_validation(1'b0),
        .expected_crc(32'h217726b2), .entry(32'h20000000),
        .req(v_req), .addr(v_addr), .gnt(v_gnt), .rvalid(v_rvalid),
        .err(v_err), .rdata(v_rdata), .busy(), .done(v_done), .valid(v_valid)
    );
    task automatic write_word(input [31:0] address, input [31:0] data);
        @(negedge clk); m_addr = address; m_wdata = data; m_req = 1;
        do @(posedge clk); while (!m_gnt);
        @(negedge clk); m_req = 0;
        do @(negedge clk); while (!m_rvalid);
        if (m_err) $fatal(1, "SRAM write failed at %h", address);
    endtask
    task automatic validate(input bit wanted);
        @(negedge clk); start = 1;
        @(negedge clk); start = 0;
        for (int n=0;n<60000;n++) begin
            @(negedge clk);
            if (v_done) begin
                if (v_valid !== wanted) $fatal(1, "validator verdict %b expected %b", v_valid, wanted);
                return;
            end
        end
        $fatal(1, "physical SRAM validation timed out");
    endtask
    initial begin
        repeat (2) @(negedge clk); reset_n = 1;
        for (int n=0;n<8192;n++)
            write_word(32'h20000000 + 4*n,
                       {8'(4*n+3), 8'(4*n+2), 8'(4*n+1), 8'(4*n)});
        allow = 0;
        validate(1);
        allow = 1;
        write_word(32'h20003ffc, 32'hdeadbeef);
        allow = 0;
        validate(0);
        allow = 1;
        write_word(32'h20003ffc, 32'hfffefdfc);
        write_word(32'h20007ffc, 32'hdeadbeef);
        allow = 0;
        validate(0);
        $display("PASS staged validator readback over all eight PDK SRAM banks (16+16 KiB) and corruption in either bank");
        $finish;
    end
endmodule
`default_nettype wire

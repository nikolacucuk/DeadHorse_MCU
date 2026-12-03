// Readback CRC, entry bounds, response errors and abort under backpressure.
// start -> 8192 ordered words (16-KiB IMEM + 16-KiB DMEM) -> CRC/entry verdict
//       -> stall/abort/error must still retire any accepted bus response.
// The address-derived memory is an independent protocol fixture, not SRAM.
`timescale 1ns/1ps
`default_nettype none
module tb_soc_staged_validator;
    logic clk = 0, reset_n = 0;
    always #5 clk = ~clk;
    logic start = 0, abort_validation = 0, stall = 0, inject_error = 0;
    logic [31:0] expected_crc = 32'h217726b2, entry = 32'h20000000;
    wire req, busy, done, valid;
    wire [31:0] addr;
    logic pending = 0, rvalid = 0, err = 0;
    wire gnt = req && !stall && !pending;
    logic [31:0] saved_addr = 0, rdata = 0;
    integer grants = 0;
    soc_staged_validator dut (
        .clk, .reset_n, .start, .abort_validation, .expected_crc, .entry,
        .req, .addr, .gnt, .rvalid, .err, .rdata, .busy, .done, .valid
    );

    // Independent memory fixture: bytes are address modulo 256.
    always @(posedge clk) begin
        rvalid <= 0;
        if (gnt) begin
            if (addr < 32'h20000000 || addr >= 32'h20008000 || addr[1:0])
                $fatal(1, "invalid validator address %h", addr);
            saved_addr <= addr;
            pending <= 1;
            grants <= grants + 1;
        end
        if (pending) begin
            rdata <= {8'(saved_addr+3), 8'(saved_addr+2), 8'(saved_addr+1), 8'(saved_addr)};
            err <= inject_error;
            rvalid <= 1;
            pending <= 0;
        end
    end
    task automatic launch;
        @(negedge clk); start = 1;
        @(negedge clk); start = 0;
    endtask
    task automatic result(input bit wanted);
        for (int n=0;n<60000;n++) begin
            @(negedge clk);
            if (done) begin
                if (valid !== wanted) $fatal(1, "wrong validation result %b", valid);
                return;
            end
        end
        $fatal(1, "validator timed out");
    endtask

    initial begin
        repeat (2) @(negedge clk); reset_n = 1;
        launch(); result(1);
        if (grants != 8192) $fatal(1, "incorrect bank read count %0d", grants);
        expected_crc = 32'h217726b3;
        launch(); result(0);
        expected_crc = 32'h217726b2;
        entry = 32'h20004000;
        launch(); result(0);
        entry = 32'h20003ffe;   // last halfword-aligned IMEM entry is legal
        launch(); result(1);
        entry = 32'h20000001;
        launch(); result(0);
        entry = 32'h20000000;
        inject_error = 1;
        launch(); result(0);
        inject_error = 0;
        stall = 1;
        launch();
        if (!req || addr != 32'h20000000) $fatal(1, "first read not offered");
        abort_validation = 1;
        repeat (4) begin
            @(negedge clk);
            if (!req || addr != 32'h20000000 || done)
                $fatal(1, "abort withdrew stalled offer");
        end
        abort_validation = 0; stall = 0;
        result(0);
        $display("PASS staged validator CRC, bounds, errors, stalled abort");
        $finish;
    end
endmodule
`default_nettype wire

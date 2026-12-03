// Native retained controller plus actual GF180 memory integration check.
`timescale 1ns/1ps
`default_nettype none
module tb_soc_retained_sram;
    logic clk = 0;
    always #62.5 clk = ~clk;
    logic reset_n = 1;
    logic bus_req = 0, bus_bits_we = 0;
    logic [31:0] bus_bits_addr = 0, bus_bits_wdata = 0;
    logic [3:0] bus_bits_be = 0;
    logic [2:0] bus_bits_origin = 0;
    wire bus_gnt, bus_rvalid, bus_err;
    wire [31:0] bus_rdata;
    logic halted = 1, started = 0, loaderBusy = 0, locked = 0, memValid = 0;
    logic [31:0] memOffset = 0, memWord = 0;
    wire memReady, memDone, busy;
    wire [9:0] sram_address;
    wire sram_enable, sram_write;
    wire [3:0] sram_mask;
    wire [31:0] sram_wdata, sram_rdata;

    SocRetainedMemory dut (.*);
    soc_retained_sram memory (
        .clk(clk), .reset_n(reset_n),
        .address(sram_address), .enable(sram_enable), .write(sram_write),
        .mask(sram_mask), .wdata(sram_wdata), .rdata(sram_rdata)
    );

    task automatic read_word(input logic [31:0] address, input logic [31:0] expected,
                             input logic error, input logic check_value);
        int cycles;
        @(negedge clk); bus_req = 1; bus_bits_addr = address; bus_bits_we = 0;
        bus_bits_be = 4'hf; bus_bits_origin = 0;
        cycles = 0;
        do begin
            @(negedge clk); #1; cycles++;
            if (cycles > 12) $fatal(1, "read grant timeout");
        end while (!bus_gnt);
        @(posedge clk); #1; bus_req = 0;
        cycles = 0;
        while (!bus_rvalid) begin
            @(posedge clk); #1; cycles++;
            if (cycles > 12) $fatal(1, "read response timeout");
        end
        if (bus_err !== error || (check_value && bus_rdata !== expected))
            $fatal(1, "retained read %h got=%h err=%b expected=%h err=%b",
                   address, bus_rdata, bus_err, expected, error);
        @(posedge clk); #1;
    endtask

    initial begin
        #1 reset_n = 0;
        repeat (3) @(negedge clk);
        reset_n = 1;
        // The simulator is two-state at time zero; an initial read-only access
        // establishes the vendor model's CEN transition without relying on
        // uninitialized SRAM data. All later writes and reads are checked.
        read_word(32'h3000_0800, 0, 0, 0);
        // Legitimate loader transaction. Source changes after grant must not
        // alter the registered physical write.
        @(negedge clk); loaderBusy = 1; memValid = 1; memWord = 32'h1357_9bdf;
        while (!memReady) begin @(negedge clk); #1; end
        @(posedge clk); #1; memValid = 0; memWord = 32'hdead_beef;
        while (!memDone) begin @(posedge clk); #1; end
        @(posedge clk); #1; loaderBusy = 0;
        read_word(32'h3000_0000, 32'h1357_9bdf, 0, 1);

        // Permission withdrawn after the falling edge but before the advertised
        // grant edge must quarantine without touching protected program storage.
        @(negedge clk); loaderBusy = 1; memValid = 1; memWord = 32'haaaa_5555;
        while (!memReady) begin @(negedge clk); #1; end
        locked = 1;
        @(posedge clk); #1; memValid = 0;
        repeat (3) begin
            @(posedge clk); #1;
            if (memDone) $fatal(1, "revoked loader transaction completed");
        end
        @(negedge clk); reset_n = 0; locked = 0; loaderBusy = 0;
        repeat (3) @(negedge clk);
        reset_n = 1;
        read_word(32'h3000_0000, 32'h1357_9bdf, 0, 1);
        read_word(32'h3000_0c00, 0, 1, 1);
        $display("PASS retained GF180 loader, revocation, synchronous read and reset retention");
        $finish;
    end
    initial begin #200000; $fatal(1, "test timeout"); end
endmodule
`default_nettype wire

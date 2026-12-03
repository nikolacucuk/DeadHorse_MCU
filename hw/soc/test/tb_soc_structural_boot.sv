// Real top smoke: cold loader and lite handoff using physical SRAM models.
// Flash is absent; this does not claim successful application boot or update.
// Trusted bootstrap -> native QSPI-owner handoff -> selected performance release.
// Oracle checks trusted lite words in retained SRAM and withheld application
// boot status; accelerated AON is simulation-only, not a clock qualification.
`timescale 1ns/1ps
`default_nettype none
module tb_soc_structural_boot;
    logic clk = 0, aon = 0, usb = 0, reset_n = 1;
    always #62.5 clk = ~clk;
    always #1000 aon = ~aon; // accelerated AON only for this simulation
    always #10.4165 usb = ~usb;
    logic [11:0] inputs;
    logic [39:0] bidir;
    wire done, error;
    logic [31:0] expected [0:511];
    string firmware_path;
    integer starts = 0, firmware_words;
    always_comb begin
        inputs = '1;
        inputs[6] = 0;
        inputs[7] = aon;
        inputs[8] = usb;
        bidir = '1;
    end
    soc_top dut (
        .clk_i(clk), .rst_n_i(reset_n),
        .input_pad_i(inputs), .input_pad_pu_o(), .input_pad_pd_o(),
        .bidir_pad_i(bidir), .bidir_pad_o(), .bidir_pad_oe_o(),
        .bidir_pad_cs_o(), .bidir_pad_sl_o(), .bidir_pad_ie_o(),
        .bidir_pad_pu_o(), .bidir_pad_pd_o(),
        .boot_done_o(done), .boot_error_o(error), .boot_error_code_o()
    );
    always @(posedge aon)
        if (dut.u_ibex_platform.u_platform.u_native.pins_liteStart) starts <= starts + 1;
    initial begin
        if (!$value$plusargs("BOOT=%s", firmware_path)) $fatal(1, "missing BOOT");
        if (!$value$plusargs("WORDS=%d", firmware_words) || firmware_words < 1 || firmware_words > 512)
            $fatal(1, "invalid firmware word count");
        $readmemh(firmware_path, expected, 0, firmware_words-1);
        #1 reset_n = 0;
`ifdef VERILATOR
        // The PDK model requires an inactive CEN transition before use.
        // This two-state simulator otherwise initializes CEN high without
        // an observable transition. Pulse only model inputs before any AON
        // edge; this is not a memory read or evidence of hardware reset.
        force dut.u_ibex_platform.u_platform.u_retained.u_retained.lane0.CEN = 0;
        force dut.u_ibex_platform.u_platform.u_retained.u_retained.lane1.CEN = 0;
        force dut.u_ibex_platform.u_platform.u_retained.u_retained.lane2.CEN = 0;
        force dut.u_ibex_platform.u_platform.u_retained.u_retained.lane3.CEN = 0;
        #1;
        release dut.u_ibex_platform.u_platform.u_retained.u_retained.lane0.CEN;
        release dut.u_ibex_platform.u_platform.u_retained.u_retained.lane1.CEN;
        release dut.u_ibex_platform.u_platform.u_retained.u_retained.lane2.CEN;
        release dut.u_ibex_platform.u_platform.u_retained.u_retained.lane3.CEN;
`endif
        repeat (8) @(negedge clk);
        reset_n = 1;
        begin : wait_for_lite
            for (int n = 0; n < 3000; n++) begin
                @(negedge aon);
                if (dut.u_ibex_platform.performance_released) disable wait_for_lite;
            end
        end
        if (!dut.u_ibex_platform.performance_released || starts != 1)
            $fatal(1, "native release not reached: release=%b starts=%0d",
                   dut.u_ibex_platform.performance_released, starts);
        if (dut.u_ibex_platform.u_platform.u_native.flash.owner !== 3'd1)
            $fatal(1, "native QSPI owner");
        if (done !== 1'b0 || error !== 1'b0)
            $fatal(1, "premature boot status");
        for (int n = 0; n < firmware_words; n++)
            if ({dut.u_ibex_platform.u_platform.u_retained.u_retained.lane3.mem[n],
                 dut.u_ibex_platform.u_platform.u_retained.u_retained.lane2.mem[n],
                 dut.u_ibex_platform.u_platform.u_retained.u_retained.lane1.mem[n],
                 dut.u_ibex_platform.u_platform.u_retained.u_retained.lane0.mem[n]} !== expected[n])
                $fatal(1, "retained firmware mismatch at word %0d", n);
        $display("PASS structural native lite boot and QSPI handoff");
        $finish;
    end
endmodule
`default_nettype wire

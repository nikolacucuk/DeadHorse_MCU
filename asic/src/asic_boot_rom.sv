// SPDX-License-Identifier: Apache-2.0
//
// Ibex boot ROM: issue a raw single-lane SPI-NOR read, copy 1024 bytes into
// executable SRAM, and jump to its base. This is real RV32I machine code (all
// instructions are RV32IMC-compatible); the C extension remains enabled in
// Ibex but this fixed ROM image uses 32-bit instruction encodings.
//
// Boot flow (Ibex reset PC is boot_addr_i + 0x80):
//   ROM[0x080] -> QSPI MMIO start 0x03/address 0/length 1024
//             -> poll RX_READY, load byte, SB to 0x0001_0000..0x0001_03ff
//             -> poll DONE -> JALR to 0x0001_0000
//
// The executable image is exactly 1024 raw bytes at flash offset 0. Image
// producers pad shorter programs to 1024 bytes; there is no header or CRC.
`default_nettype none

module asic_boot_rom (
    input  logic [31:0] address_i,
    output logic [31:0] instruction_o
);
    // A harmless ADDI x0,x0,0 fills unused ROM words. The range check and bus
    // error are handled by chip_core; this module only selects ROM contents.
    always_comb begin
        instruction_o = 32'h0000_0013;
        unique case (address_i[9:2])
            // 0x080: lui   t0,0x40002       # QSPI MMIO base
            8'h20: instruction_o = 32'h4000_22b7;
            //       addi  t1,x0,1024
            8'h21: instruction_o = 32'h4000_0313;
            //       sw    t1,8(t0)          # transfer length
            8'h22: instruction_o = 32'h0062_a423;
            //       addi  t1,x0,0
            8'h23: instruction_o = 32'h0000_0313;
            //       sw    t1,4(t0)          # flash address
            8'h24: instruction_o = 32'h0062_a223;
            //       addi  t1,x0,1
            8'h25: instruction_o = 32'h0010_0313;
            //       sw    t1,16(t0)         # start 0x03 read
            8'h26: instruction_o = 32'h0062_a823;
            //       lui   t2,0x10           # executable SRAM base
            8'h27: instruction_o = 32'h0001_03b7;
            //       addi  s0,t2,0           # preserve jump target
            8'h28: instruction_o = 32'h0003_8413;
            // copy: lw    t3,0(t0)          # status
            8'h29: instruction_o = 32'h0002_ae03;
            //       andi  t4,t3,8           # ERROR?
            8'h2a: instruction_o = 32'h008e_7e93;
            //       bne   t4,x0,failed
            8'h2b: instruction_o = 32'h020e_9e63;
            //       andi  t4,t3,1           # RX_READY?
            8'h2c: instruction_o = 32'h001e_7e93;
            //       beq   t4,x0,copy
            8'h2d: instruction_o = 32'hfe0e_88e3;
            //       lw    t4,12(t0)         # RX_DATA; accepted read pops byte
            8'h2e: instruction_o = 32'h00c2_ae83;
            //       sb    t4,0(t2)
            8'h2f: instruction_o = 32'h01d3_8023;
            //       addi  t2,t2,1
            8'h30: instruction_o = 32'h0013_8393;
            //       addi  t1,t1,-1
            8'h31: instruction_o = 32'hfff3_0313;
            //       bne   t1,x0,copy
            8'h32: instruction_o = 32'hfc03_1ee3;
            // wait: lw    t3,0(t0)
            8'h33: instruction_o = 32'h0002_ae03;
            //       andi  t4,t3,8           # ERROR?
            8'h34: instruction_o = 32'h008e_7e93;
            //       bne   t4,x0,failed
            8'h35: instruction_o = 32'h000e_9a63;
            //       andi  t4,t3,4           # DONE?
            8'h36: instruction_o = 32'h004e_7e93;
            //       beq   t4,x0,wait
            8'h37: instruction_o = 32'hfe0e_88e3;
            //       fence.i                 # drain/flush prefetched ROM
            8'h38: instruction_o = 32'h0000_100f;
            //       jalr  x0,0(s0)          # execute copied raw image
            8'h39: instruction_o = 32'h0004_0067;
            // failed: lui   t0,0x40000      # expose boot failure on GPIO0
            8'h3a: instruction_o = 32'h4000_02b7;
            //       addi  t1,x0,1
            8'h3b: instruction_o = 32'h0010_0313;
            //       sw    t1,0(t0)          # set GPIO0 output value
            8'h3c: instruction_o = 32'h0062_a023;
            //       sw    t1,4(t0)          # enable GPIO0 output
            8'h3d: instruction_o = 32'h0062_a223;
            //       jal   x0,failed
            8'h3e: instruction_o = 32'h0000_006f;
            default: ;
        endcase
    end
endmodule

`default_nettype wire

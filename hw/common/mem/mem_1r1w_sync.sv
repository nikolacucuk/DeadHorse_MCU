`default_nettype none

//------------------------------------------------------------------------------
// mem_1r1w_sync
//
// Single-clock 1R1W synchronous memory wrapper used by tile/common memory
// blocks. This module is the 8-bit lane primitive for higher-level byte-lane
// wrappers (for example mem_bytelane_sync).
//
// Selection flow:
//
//                    STYLE_HINT
//                        |
//      +-----------------+-----------------+
//      |                 |                 |
//    DIST(1)          BLOCK(2)       MACRO_INTENT(>=3)
//      |                 |                 |
// inferred LUTRAM   inferred BRAM     OCD macro lane (preferred)
//                                    or FD 256x8 lane, else fallback
//
// Macro-intent eligibility requires DATA_W == 8.
//------------------------------------------------------------------------------

/* verilator lint_off VARHIDDEN */
module mem_1r1w_sync #(
    parameter int unsigned DATA_W = 8,
    parameter int unsigned DEPTH = 16,
    parameter int unsigned ADDR_W = (DEPTH <= 1) ? 1 : $clog2(DEPTH),
    parameter int unsigned STYLE_HINT = 0
) (
    input  wire                         clk,
    input  wire                         rd_en,
    input  wire [ADDR_W-1:0]            rd_addr,
    output logic [DATA_W-1:0]           rd_data,
    input  wire                         wr_en,
    input  wire [ADDR_W-1:0]            wr_addr,
    input  wire [DATA_W-1:0]            wr_data
);
    // ---------------------------
    // Style selector localparams
    // ---------------------------
    localparam int unsigned STYLE_AUTO = 0;
    localparam int unsigned STYLE_DISTRIBUTED = 1;
    localparam int unsigned STYLE_BLOCK = 2;
    localparam int unsigned STYLE_MACRO_INTENT = 3;

    // -----------------
    // Parameter guards
    // -----------------
    initial begin
        if (DEPTH < 1) begin
            $fatal(1, "mem_1r1w_sync: DEPTH must be >= 1 (got %0d)", DEPTH);
        end
    end

`ifdef DEADHORSE_GF180_SRAM_SP_MACRO
    localparam bit GF180_MACRO_ENABLED = 1'b1;
`else
    localparam bit GF180_MACRO_ENABLED = 1'b0;
`endif

    // OCD 3.3 V SRAM macro flag.  When both OCD and FD flags are defined,
    // OCD takes priority on STYLE_HINT>=3 paths.
`ifdef DEADHORSE_GF180_OCD_SRAM_SP_MACRO
    localparam bit GF180_OCD_MACRO_ENABLED = 1'b1;
`else
    localparam bit GF180_OCD_MACRO_ENABLED = 1'b0;
`endif

    // Macro-intent eligibility is only for byte-lane memories (DATA_W == 8).
    // OCD and FD paths have different macro choices:
    //   * OCD path: depth-tiered 256/512/1024 macros (banked as needed)
    //   * FD path : 256x8 macro banking
    localparam bit GF180_FD_256_ENABLED =
        GF180_MACRO_ENABLED && (DATA_W == 8);
    localparam bit GF180_OCD_256_ENABLED =
        GF180_OCD_MACRO_ENABLED && (DATA_W == 8);

    localparam int unsigned SRAM256_DEPTH = 256;
    localparam int unsigned SRAM256_BANKS =
        (DEPTH <= SRAM256_DEPTH) ? 1 : ((DEPTH + SRAM256_DEPTH - 1) / SRAM256_DEPTH);
    localparam int unsigned SRAM256_BANK_SEL_W =
        (SRAM256_BANKS <= 1) ? 1 : $clog2(SRAM256_BANKS);

    function automatic [SRAM256_BANK_SEL_W-1:0] addr_bank_sel_256(
        input logic [ADDR_W-1:0] addr
    );
        integer bit_idx;
        begin
            addr_bank_sel_256 = '0;
            for (bit_idx = 0; bit_idx < SRAM256_BANK_SEL_W; bit_idx = bit_idx + 1) begin
                if ((8 + bit_idx) < ADDR_W) begin
                    addr_bank_sel_256[bit_idx] = addr[8 + bit_idx];
                end
            end
        end
    endfunction

    function automatic [7:0] addr_low_256(
        input logic [ADDR_W-1:0] addr
    );
        integer bit_idx;
        begin
            addr_low_256 = '0;
            for (bit_idx = 0; bit_idx < 8; bit_idx = bit_idx + 1) begin
                if (bit_idx < ADDR_W) begin
                    addr_low_256[bit_idx] = addr[bit_idx];
                end
            end
        end
    endfunction

    // ── sram512x8 bank helpers (used by the OCD 256<DEPTH≤512 path) ──────────
    localparam int unsigned SRAM512_DEPTH = 512;
    localparam int unsigned SRAM512_BANKS =
        (DEPTH <= SRAM512_DEPTH) ? 1 : ((DEPTH + SRAM512_DEPTH - 1) / SRAM512_DEPTH);
    localparam int unsigned SRAM512_BANK_SEL_W =
        (SRAM512_BANKS <= 1) ? 1 : $clog2(SRAM512_BANKS);

    function automatic [SRAM512_BANK_SEL_W-1:0] addr_bank_sel_512(
        input logic [ADDR_W-1:0] addr
    );
        integer bit_idx;
        begin
            addr_bank_sel_512 = '0;
            for (bit_idx = 0; bit_idx < SRAM512_BANK_SEL_W; bit_idx = bit_idx + 1) begin
                if ((9 + bit_idx) < ADDR_W) begin
                    addr_bank_sel_512[bit_idx] = addr[9 + bit_idx];
                end
            end
        end
    endfunction

    function automatic [8:0] addr_low_512(
        input logic [ADDR_W-1:0] addr
    );
        integer bit_idx;
        begin
            addr_low_512 = '0;
            for (bit_idx = 0; bit_idx < 9; bit_idx = bit_idx + 1) begin
                if (bit_idx < ADDR_W) begin
                    addr_low_512[bit_idx] = addr[bit_idx];
                end
            end
        end
    endfunction

    // ── sram1024x8 bank helpers (used by the OCD DEPTH>512 path) ─────────────
    localparam int unsigned SRAM1024_DEPTH = 1024;
    localparam int unsigned SRAM1024_BANKS =
        (DEPTH <= SRAM1024_DEPTH) ? 1 : ((DEPTH + SRAM1024_DEPTH - 1) / SRAM1024_DEPTH);
    localparam int unsigned SRAM1024_BANK_SEL_W =
        (SRAM1024_BANKS <= 1) ? 1 : $clog2(SRAM1024_BANKS);

    function automatic [SRAM1024_BANK_SEL_W-1:0] addr_bank_sel_1024(
        input logic [ADDR_W-1:0] addr
    );
        integer bit_idx;
        begin
            addr_bank_sel_1024 = '0;
            for (bit_idx = 0; bit_idx < SRAM1024_BANK_SEL_W; bit_idx = bit_idx + 1) begin
                if ((10 + bit_idx) < ADDR_W) begin
                    addr_bank_sel_1024[bit_idx] = addr[10 + bit_idx];
                end
            end
        end
    endfunction

    function automatic [9:0] addr_low_1024(
        input logic [ADDR_W-1:0] addr
    );
        integer bit_idx;
        begin
            addr_low_1024 = '0;
            for (bit_idx = 0; bit_idx < 10; bit_idx = bit_idx + 1) begin
                if (bit_idx < ADDR_W) begin
                    addr_low_1024[bit_idx] = addr[bit_idx];
                end
            end
        end
    endfunction

    // -------------------------------
    // Storage implementation selector
    // -------------------------------
    if (STYLE_HINT == STYLE_DISTRIBUTED) begin : gen_dist
        (* ram_style = "distributed" *) logic [DATA_W-1:0] mem [0:DEPTH-1];

        always_ff @(posedge clk) begin
            if (wr_en) begin
                mem[wr_addr] <= wr_data;
            end
            if (rd_en) begin
                if (wr_en && (wr_addr == rd_addr)) begin
                    rd_data <= wr_data;
                end else begin
                    rd_data <= mem[rd_addr];
                end
            end
        end
    end else if (STYLE_HINT == STYLE_BLOCK) begin : gen_block
        (* ram_style = "block" *) logic [DATA_W-1:0] mem [0:DEPTH-1];

        always_ff @(posedge clk) begin
            if (wr_en) begin
                mem[wr_addr] <= wr_data;
            end
            if (rd_en) begin
                rd_data <= mem[rd_addr];
            end
        end
    end else if (STYLE_HINT >= STYLE_MACRO_INTENT) begin : gen_macro_intent
        // STYLE_HINT >= 3 all map to macro intent.  STYLE_HINT=4
        // (OCD_SERIAL) from mem_bytelane_sync also lands here.
        // OCD has priority when both macro flags are defined.
        if (GF180_OCD_256_ENABLED) begin : gen_gf180_ocd_macro_banked
            // OCD macro tier visual:
            //   DEPTH <= 256   -> sram256x8 tier
            //   DEPTH <= 512   -> sram512x8 tier
            //   DEPTH >  512   -> sram1024x8 tier
            //   DEPTH > tier   -> banked instances
            // Optimal OCD macro tier selection minimises physical macro count:
            //   DEPTH ≤  256 → sram256x8   (0.068 mm², 3778 bytes/mm²)
            //   DEPTH ≤  512 → sram512x8   (0.097 mm², 5279 bytes/mm²; saves 29% vs 2×256)
            //   DEPTH > 512  → sram1024x8  (0.155 mm², 6589 bytes/mm²; saves 43% vs 4×256)
            // Banks for DEPTH > macro size: ceil(DEPTH/macro_size) instances.
            if (DEPTH <= 256) begin : gen_ocd_macro_256
                logic [7:0] macro_q [0:SRAM256_BANKS-1];
                logic [SRAM256_BANK_SEL_W-1:0] rd_bank_sel_r;
                logic [SRAM256_BANK_SEL_W-1:0] rd_bank_sel_c;
                logic [SRAM256_BANK_SEL_W-1:0] wr_bank_sel_c;
                logic bypass_valid_r;
                logic [7:0] bypass_data_r;
                logic macro_conflict_c;

                assign rd_bank_sel_c = addr_bank_sel_256(rd_addr);
                assign wr_bank_sel_c = addr_bank_sel_256(wr_addr);
                assign macro_conflict_c = rd_en && wr_en && (wr_addr != rd_addr) &&
                                          (rd_bank_sel_c == wr_bank_sel_c);

                for (genvar bk = 0; bk < SRAM256_BANKS; bk++) begin : gen_bank
                    logic bk_rd_active_c;
                    logic bk_wr_active_c;
                    logic bk_cen_c;
                    logic bk_gwen_c;
                    logic [7:0] bk_phys_addr_c;

                    assign bk_rd_active_c = rd_en && (rd_bank_sel_c == SRAM256_BANK_SEL_W'(bk));
                    assign bk_wr_active_c = wr_en && (wr_bank_sel_c == SRAM256_BANK_SEL_W'(bk));
                    assign bk_cen_c = ~(bk_rd_active_c | bk_wr_active_c);
                    assign bk_gwen_c = ~bk_wr_active_c;
                    assign bk_phys_addr_c = bk_wr_active_c ? addr_low_256(wr_addr)
                                                           : addr_low_256(rd_addr);

                    gf180mcu_ocd_ip_sram__sram256x8m8wm1 u_sram (
`ifdef USE_POWER_PINS
                        .VDD  (),
                        .VSS  (),
`endif
                        .CLK  (clk),
                        .CEN  (bk_cen_c),
                        .GWEN (bk_gwen_c),
                        .WEN  (bk_gwen_c ? 8'hFF : 8'h00),
                        .A    (bk_phys_addr_c),
                        .D    (wr_data),
                        .Q    (macro_q[bk])
                    );
                end

                always_ff @(posedge clk) begin
                    if (rd_en) begin
                        rd_bank_sel_r <= rd_bank_sel_c;
                    end
                    bypass_valid_r <= rd_en && wr_en && (wr_addr == rd_addr);
                    if (rd_en && wr_en && (wr_addr == rd_addr)) begin
                        bypass_data_r <= wr_data;
                    end
                end

                always_comb begin
                    rd_data = bypass_valid_r ? bypass_data_r : macro_q[rd_bank_sel_r];
                end

`ifndef SYNTHESIS
                always_ff @(posedge clk) begin
                    if (macro_conflict_c) begin
                        $error(
                            {
                                "mem_1r1w_sync OCD sram256x8 conflict: ",
                                "1RW macro cannot read/write different addresses in same bank cycle"
                            }
                        );
                    end
                end
`endif
            end else if (DEPTH <= 512) begin : gen_ocd_macro_512
                // sram512x8: 0.097 mm² per macro vs 2×0.068=0.136 mm² for sram256x8 banking.
                logic [7:0] macro_q [0:SRAM512_BANKS-1];
                logic [SRAM512_BANK_SEL_W-1:0] rd_bank_sel_r;
                logic [SRAM512_BANK_SEL_W-1:0] rd_bank_sel_c;
                logic [SRAM512_BANK_SEL_W-1:0] wr_bank_sel_c;
                logic bypass_valid_r;
                logic [7:0] bypass_data_r;
                logic macro_conflict_c;

                assign rd_bank_sel_c = addr_bank_sel_512(rd_addr);
                assign wr_bank_sel_c = addr_bank_sel_512(wr_addr);
                assign macro_conflict_c = rd_en && wr_en && (wr_addr != rd_addr) &&
                                          (rd_bank_sel_c == wr_bank_sel_c);

                for (genvar bk = 0; bk < SRAM512_BANKS; bk++) begin : gen_bank
                    logic bk_rd_active_c;
                    logic bk_wr_active_c;
                    logic bk_cen_c;
                    logic bk_gwen_c;
                    logic [8:0] bk_phys_addr_c;

                    assign bk_rd_active_c = rd_en && (rd_bank_sel_c == SRAM512_BANK_SEL_W'(bk));
                    assign bk_wr_active_c = wr_en && (wr_bank_sel_c == SRAM512_BANK_SEL_W'(bk));
                    assign bk_cen_c = ~(bk_rd_active_c | bk_wr_active_c);
                    assign bk_gwen_c = ~bk_wr_active_c;
                    assign bk_phys_addr_c = bk_wr_active_c ? addr_low_512(wr_addr)
                                                           : addr_low_512(rd_addr);

                    gf180mcu_ocd_ip_sram__sram512x8m8wm1 u_sram (
`ifdef USE_POWER_PINS
                        .VDD  (),
                        .VSS  (),
`endif
                        .CLK  (clk),
                        .CEN  (bk_cen_c),
                        .GWEN (bk_gwen_c),
                        .WEN  (bk_gwen_c ? 8'hFF : 8'h00),
                        .A    (bk_phys_addr_c),
                        .D    (wr_data),
                        .Q    (macro_q[bk])
                    );
                end

                always_ff @(posedge clk) begin
                    if (rd_en) begin
                        rd_bank_sel_r <= rd_bank_sel_c;
                    end
                    bypass_valid_r <= rd_en && wr_en && (wr_addr == rd_addr);
                    if (rd_en && wr_en && (wr_addr == rd_addr)) begin
                        bypass_data_r <= wr_data;
                    end
                end

                always_comb begin
                    rd_data = bypass_valid_r ? bypass_data_r : macro_q[rd_bank_sel_r];
                end

`ifndef SYNTHESIS
                always_ff @(posedge clk) begin
                    if (macro_conflict_c) begin
                        $error(
                            {
                                "mem_1r1w_sync OCD sram512x8 conflict: ",
                                "1RW macro cannot read/write different addresses in same bank cycle"
                            }
                        );
                    end
                end
`endif
            end else begin : gen_ocd_macro_1024
                // sram1024x8: 0.155 mm² per macro vs 4×0.068=0.271 mm² for sram256x8 banking
                // (saves 43%).  Banks for DEPTH > 1024: ceil(DEPTH/1024) instances.
                logic [7:0] macro_q [0:SRAM1024_BANKS-1];
                logic [SRAM1024_BANK_SEL_W-1:0] rd_bank_sel_r;
                logic [SRAM1024_BANK_SEL_W-1:0] rd_bank_sel_c;
                logic [SRAM1024_BANK_SEL_W-1:0] wr_bank_sel_c;
                logic bypass_valid_r;
                logic [7:0] bypass_data_r;
                logic macro_conflict_c;

                assign rd_bank_sel_c = addr_bank_sel_1024(rd_addr);
                assign wr_bank_sel_c = addr_bank_sel_1024(wr_addr);
                assign macro_conflict_c = rd_en && wr_en && (wr_addr != rd_addr) &&
                                          (rd_bank_sel_c == wr_bank_sel_c);

                for (genvar bk = 0; bk < SRAM1024_BANKS; bk++) begin : gen_bank
                    logic bk_rd_active_c;
                    logic bk_wr_active_c;
                    logic bk_cen_c;
                    logic bk_gwen_c;
                    logic [9:0] bk_phys_addr_c;

                    assign bk_rd_active_c = rd_en && (rd_bank_sel_c == SRAM1024_BANK_SEL_W'(bk));
                    assign bk_wr_active_c = wr_en && (wr_bank_sel_c == SRAM1024_BANK_SEL_W'(bk));
                    assign bk_cen_c = ~(bk_rd_active_c | bk_wr_active_c);
                    assign bk_gwen_c = ~bk_wr_active_c;
                    assign bk_phys_addr_c = bk_wr_active_c ? addr_low_1024(wr_addr)
                                                           : addr_low_1024(rd_addr);

                    gf180mcu_ocd_ip_sram__sram1024x8m8wm1 u_sram (
`ifdef USE_POWER_PINS
                        .VDD  (),
                        .VSS  (),
`endif
                        .CLK  (clk),
                        .CEN  (bk_cen_c),
                        .GWEN (bk_gwen_c),
                        .WEN  (bk_gwen_c ? 8'hFF : 8'h00),
                        .A    (bk_phys_addr_c),
                        .D    (wr_data),
                        .Q    (macro_q[bk])
                    );
                end

                always_ff @(posedge clk) begin
                    if (rd_en) begin
                        rd_bank_sel_r <= rd_bank_sel_c;
                    end
                    bypass_valid_r <= rd_en && wr_en && (wr_addr == rd_addr);
                    if (rd_en && wr_en && (wr_addr == rd_addr)) begin
                        bypass_data_r <= wr_data;
                    end
                end

                always_comb begin
                    rd_data = bypass_valid_r ? bypass_data_r : macro_q[rd_bank_sel_r];
                end

`ifndef SYNTHESIS
                always_ff @(posedge clk) begin
                    if (macro_conflict_c) begin
                        $error(
                            {
                                "mem_1r1w_sync OCD sram1024x8 conflict: ",
                                "1RW macro cannot read/write different addresses in same bank cycle"
                            }
                        );
                    end
                end
`endif
            end
        end else if (GF180_FD_256_ENABLED) begin : gen_gf180_fd_sp_macro_256_banked
            logic [7:0] macro_q [0:SRAM256_BANKS-1];
            logic [SRAM256_BANK_SEL_W-1:0] rd_bank_sel_r;
            logic [SRAM256_BANK_SEL_W-1:0] rd_bank_sel_c;
            logic [SRAM256_BANK_SEL_W-1:0] wr_bank_sel_c;
            logic bypass_valid_r;
            logic [7:0] bypass_data_r;
            logic macro_conflict_c;

            assign rd_bank_sel_c = addr_bank_sel_256(rd_addr);
            assign wr_bank_sel_c = addr_bank_sel_256(wr_addr);
            assign macro_conflict_c = rd_en && wr_en && (wr_addr != rd_addr) &&
                                      (rd_bank_sel_c == wr_bank_sel_c);

            for (genvar bk = 0; bk < SRAM256_BANKS; bk++) begin : gen_bank
                logic bk_rd_active_c;
                logic bk_wr_active_c;
                logic bk_cen_c;
                logic bk_gwen_c;
                logic [7:0] bk_phys_addr_c;

                assign bk_rd_active_c = rd_en && (rd_bank_sel_c == SRAM256_BANK_SEL_W'(bk));
                assign bk_wr_active_c = wr_en && (wr_bank_sel_c == SRAM256_BANK_SEL_W'(bk));
                assign bk_cen_c = ~(bk_rd_active_c | bk_wr_active_c);
                assign bk_gwen_c = ~bk_wr_active_c;
                assign bk_phys_addr_c = bk_wr_active_c ? addr_low_256(wr_addr)
                                                       : addr_low_256(rd_addr);

                gf180mcu_fd_ip_sram__sram256x8m8wm1 u_sram (
                    .CLK  (clk),
                    .CEN  (bk_cen_c),
                    .GWEN (bk_gwen_c),
                    .WEN  (bk_gwen_c ? 8'hFF : 8'h00),
                    .A    (bk_phys_addr_c),
                    .D    (wr_data),
                    .Q    (macro_q[bk]),
                    .VDD  (),
                    .VSS  ()
                );
            end

            always_ff @(posedge clk) begin
                if (rd_en) begin
                    rd_bank_sel_r <= rd_bank_sel_c;
                end
                bypass_valid_r <= rd_en && wr_en && (wr_addr == rd_addr);
                if (rd_en && wr_en && (wr_addr == rd_addr)) begin
                    bypass_data_r <= wr_data;
                end
            end

            always_comb begin
                rd_data = bypass_valid_r ? bypass_data_r : macro_q[rd_bank_sel_r];
            end

`ifndef SYNTHESIS
            always_ff @(posedge clk) begin
                if (macro_conflict_c) begin
                    $error(
                        {
                            "mem_1r1w_sync STYLE_HINT>=3 conflict: ",
                            "1RW macro cannot read/write different addresses in same bank cycle"
                        }
                    );
                end
            end
`endif
        end else begin : gen_macro_fallback
            // Fallback for unsupported geometry or when macro lane is disabled.
            (* ram_style = "block" *) logic [DATA_W-1:0] mem [0:DEPTH-1];

            always_ff @(posedge clk) begin
                if (wr_en) begin
                    mem[wr_addr] <= wr_data;
                end
                if (rd_en) begin
                    if (wr_en && (wr_addr == rd_addr)) begin
                        rd_data <= wr_data;
                    end else begin
                        rd_data <= mem[rd_addr];
                    end
                end
            end
        end
    end else begin : gen_auto
        logic [DATA_W-1:0] mem [0:DEPTH-1];

        always_ff @(posedge clk) begin
            if (wr_en) begin
                mem[wr_addr] <= wr_data;
            end
            if (rd_en) begin
                if (wr_en && (wr_addr == rd_addr)) begin
                    rd_data <= wr_data;
                end else begin
                    rd_data <= mem[rd_addr];
                end
            end
        end
    end
endmodule
/* verilator lint_on VARHIDDEN */

`default_nettype wire

`default_nettype none

//------------------------------------------------------------------------------
// mem_bytelane_sync
//
// Byte-enabled synchronous simple-dual-port memory wrapper.
//
// High-level dataflow:
//
//   wr_* + wr_byte_en ---> per-byte merge / lane write ---> storage backend
//                                                          |
//   rd_addr + ena ---------------------------------------> read path ------> rd_data
//                                                          |
//                                            same-cycle write/read bypass
//
// STYLE_HINT selection:
//   +-----------+----------------------+------------------------------------+
//   | STYLE     | Backend              | Notes                              |
//   +-----------+----------------------+------------------------------------+
//   | 0 (AUTO)  | FF array             | Sim-friendly, small memories       |
//   | 2 (BLOCK) | Xilinx XPM BRAM      | Synth path uses xpm_memory_sdpram  |
//   | 3 (MACRO) | Byte-lane macro path | One 8-bit tile_mem per byte lane   |
//   | 4 (OCD)   | Serialized OCD path  | waitrequest during multi-round op  |
//   +-----------+----------------------+------------------------------------+
//------------------------------------------------------------------------------
//
//   STYLE_HINT = 0 (AUTO / FF)
//       Plain flip-flop array with byte-enable merge.  Suitable for
//       simulation and small memories.  No vendor primitives used.
//
//   STYLE_HINT = 2 (BLOCK — Xilinx FPGA)
//       Under SYNTHESIS: Xilinx xpm_memory_sdpram with byte-enable write.
//       In simulation: same as AUTO path.
//
//   STYLE_HINT = 3 (MACRO_INTENT — GF180MCU SRAM)
//       One mem_1r1w_sync #(.STYLE_HINT(3)) instance per byte lane.
//       When GF180 macro flags are enabled, each 8-bit lane maps through
//       sram256x8m8wm1 (OCD preferred over FD), address-banked for depths
//       above 256.  For disabled macro lanes, mem_1r1w_sync falls
//       back to block-style FF inference per lane.
//
//   STYLE_HINT = 4 (OCD_SERIAL — GF180 OCD 1RW SRAM)
//       For DEPTH <= 1024, DATA_W is serialized over multiple rounds across
//       sram1024x8-class storage with waitrequest handshake.
//       For DEPTH > 1024, falls back to byte-lane banked macro-intent path.
//
// Constraints
// -----------
//   * DATA_W must be a multiple of 8 (BYTE_LANES = DATA_W / 8).
//   * DEPTH >= 1.
//   * Read latency is 1 clock cycle (registered output).
//   * Write-through bypass: if wr_en is asserted to the same address as
//     rd_addr in the same cycle, the written data is forwarded to rd_data
//     one cycle later (write-first semantics preserved in simulation).
//
// SRAM reuse across multiple tiles
// ----------------------------------
//   Each tile owns its own mem_bytelane_sync instances.  The SRAM
//   macros are tightly coupled to tile-local read/write control logic and
//   operate at tile bandwidth.  Sharing a SRAM across tiles would require
//   an arbitration network and additional latency.  On a multi-tile die the
//   expected configuration is one set of SRAM instances per tile, placed
//   adjacent to the tile logic inside that tile's floorplan boundary.  If
//   die area justifies it, a future shared-memory subsystem could be placed
//   outside the tile hierarchy and accessed via a memory bus, but that is a
//   separate architectural refactoring step.

module mem_bytelane_sync #(
    parameter int unsigned MEM_W      = 8,
    parameter int unsigned DEPTH      = 16,
    parameter int unsigned BYTE_LANES = MEM_W / 8,
    parameter int unsigned ADDR_W     = (DEPTH <= 1) ? 1 : $clog2(DEPTH),
    parameter int unsigned STYLE_HINT = 0
) (
    input  wire                   clk,
    input  wire                   rst_n,
    input  wire                   ena,
    input  wire  [ADDR_W-1:0]     rd_addr,
    output logic [MEM_W-1:0]      rd_data,
    input  wire                   wr_en,
    input  wire  [ADDR_W-1:0]     wr_addr,
    input  wire  [MEM_W-1:0]      wr_data,
    input  wire  [BYTE_LANES-1:0] wr_byte_en,
    // waitrequest: asserted high while a serialized OCD multi-round access is
    // in progress (STYLE_HINT == 4 only).  Always 0 for all other styles so
    // existing callers need no changes when the style is not OCD_SERIAL.
    output logic                  waitrequest
);
    // ---------------------------
    // Style selector localparams
    // ---------------------------
    localparam int unsigned STYLE_AUTO       = 0;
    localparam int unsigned STYLE_BLOCK      = 2;
    localparam int unsigned STYLE_MACRO      = 3;
    localparam int unsigned STYLE_OCD_SERIAL = 4;

    // -----------------
    // Parameter guards
    // -----------------
    initial begin
        if (DEPTH < 1) begin
            $fatal(1, "mem_bytelane_sync: DEPTH must be >= 1 (got %0d)", DEPTH);
        end
        if ((MEM_W % 8) != 0) begin
            $fatal(
                1,
                "mem_bytelane_sync: DATA_W must be a multiple of 8 (got %0d)",
                MEM_W);
        end
        if ((BYTE_LANES * 8) != MEM_W) begin
            $fatal(1,
                "mem_bytelane_sync: BYTE_LANES*8 must equal DATA_W (%0d vs %0d)",
                (BYTE_LANES * 8), MEM_W);
        end
    end

    // ---------------------------------------------------------------
    // STYLE_HINT == STYLE_MACRO : byte-banked GF180MCU SRAM instances
    // ---------------------------------------------------------------
    if (STYLE_HINT == STYLE_MACRO) begin : gen_macro

        assign waitrequest = 1'b0;
        logic [7:0] lane_rd [0:BYTE_LANES-1];
        logic [MEM_W-1:0] rd_data_raw_c;
        logic [MEM_W-1:0] rd_data_bypass_c;

        for (genvar lane = 0; lane < BYTE_LANES; lane++) begin : gen_lane
            mem_1r1w_sync #(
                .DATA_W     (8),
                .DEPTH      (DEPTH),
                .STYLE_HINT (STYLE_MACRO)
            ) u_lane (
                .clk     (clk),
                .rd_en   (ena),
                .rd_addr (rd_addr),
                .rd_data (lane_rd[lane]),
                .wr_en   (ena && wr_en && wr_byte_en[lane]),
                .wr_addr (wr_addr),
                .wr_data (wr_data[lane*8 +: 8])
            );
        end

        // Write-first bypass: when wr_addr == rd_addr and wr_en is asserted,
        // forward the byte-enabled wr_data over the SRAM output so the read
        // matches the write-first semantics of gen_auto / gen_block.  Pure
        // combinational logic — no FFs added.
        always_comb begin
            for (int i = 0; i < BYTE_LANES; i++) begin
                rd_data_raw_c[i*8 +: 8] = lane_rd[i];
            end
            rd_data_bypass_c = rd_data_raw_c;
            for (int byte_idx = 0; byte_idx < BYTE_LANES; byte_idx = byte_idx + 1) begin
                if (wr_byte_en[byte_idx]) begin
                    rd_data_bypass_c[byte_idx*8 +: 8] = wr_data[byte_idx*8 +: 8];
                end
            end
            rd_data = (wr_en && (wr_addr == rd_addr)) ? rd_data_bypass_c : rd_data_raw_c;
        end

    // ---------------------------------------------------------------
    // STYLE_HINT == STYLE_BLOCK : Xilinx xpm_memory_sdpram BRAM
    // ---------------------------------------------------------------
    end else if (STYLE_HINT == STYLE_BLOCK) begin : gen_block

        assign waitrequest = 1'b0;
`ifdef SYNTHESIS
        logic [MEM_W-1:0] rd_data_raw;
        logic [MEM_W-1:0] rd_data_bypass_c;
        integer byte_idx;

        xpm_memory_sdpram #(
            .ADDR_WIDTH_A        (ADDR_W),
            .ADDR_WIDTH_B        (ADDR_W),
            .AUTO_SLEEP_TIME     (0),
            .BYTE_WRITE_WIDTH_A  (8),
            .CASCADE_HEIGHT      (0),
            .CLOCKING_MODE       ("common_clock"),
            .ECC_MODE            ("no_ecc"),
            .MEMORY_INIT_FILE    ("none"),
            .MEMORY_INIT_PARAM   ("0"),
            .MEMORY_OPTIMIZATION ("true"),
            .MEMORY_PRIMITIVE    ("block"),
            .MEMORY_SIZE         (BYTE_LANES * 8 * DEPTH),
            .MESSAGE_CONTROL     (0),
            .READ_DATA_WIDTH_B   (BYTE_LANES * 8),
            .READ_LATENCY_B      (1),
            .READ_RESET_VALUE_B  ("0"),
            .RST_MODE_A          ("SYNC"),
            .RST_MODE_B          ("SYNC"),
            .SIM_ASSERT_CHK      (0),
            .USE_EMBEDDED_CONSTRAINT(0),
            .USE_MEM_INIT        (1),
            .WAKEUP_TIME         ("disable_sleep"),
            .WRITE_DATA_WIDTH_A  (BYTE_LANES * 8),
            .WRITE_MODE_B        ("read_first")
        ) u_mem (
            .sleep          (1'b0),
            .clka           (clk),
            .ena            (ena),
            .wea            (wr_en ? wr_byte_en : '0),
            .addra          (wr_addr),
            .dina           (wr_data),
            .injectsbiterra (1'b0),
            .injectdbiterra (1'b0),
            .clkb           (clk),
            .enb            (ena),
            .rstb           (1'b0),
            .regceb         (1'b1),
            .addrb          (rd_addr),
            .doutb          (rd_data_raw),
            .sbiterrb       (),
            .dbiterrb       ()
        );

        always_comb begin
            rd_data_bypass_c = rd_data_raw;
            for (byte_idx = 0; byte_idx < BYTE_LANES; byte_idx = byte_idx + 1) begin
                if (wr_byte_en[byte_idx]) begin
                    rd_data_bypass_c[byte_idx*8 +: 8] = wr_data[byte_idx*8 +: 8];
                end
            end
            rd_data = (wr_en && (wr_addr == rd_addr)) ? rd_data_bypass_c : rd_data_raw;
        end
`else
        // Simulation fallback for STYLE_BLOCK (no xpm_memory_sdpram available)
        (* ram_style = "block" *) logic [MEM_W-1:0] mem [0:DEPTH-1];
        logic [MEM_W-1:0] merged_wr_data_c;
        integer byte_idx;

        always_comb begin
            merged_wr_data_c = mem[wr_addr];
            for (byte_idx = 0; byte_idx < BYTE_LANES; byte_idx = byte_idx + 1) begin
                if (wr_byte_en[byte_idx]) begin
                    merged_wr_data_c[byte_idx*8 +: 8] = wr_data[byte_idx*8 +: 8];
                end
            end
        end

        initial begin
            for (int init_idx = 0; init_idx < DEPTH; init_idx++) begin
                mem[init_idx] = '0;
            end
            rd_data = '0;
        end

        always_ff @(posedge clk) begin
            if (!rst_n) begin
                rd_data <= '0;
            end else if (ena) begin
                if (wr_en) begin
                    mem[wr_addr] <= merged_wr_data_c;
                end
                if (wr_en && (wr_addr == rd_addr)) begin
                    rd_data <= merged_wr_data_c;
                end else begin
                    rd_data <= mem[rd_addr];
                end
            end
        end
`endif

    // ---------------------------------------------------------------
    // STYLE_HINT == STYLE_OCD_SERIAL : OCD sram1024x8, serialized access
    //
    // Serialized mapping sketch:
    //
    //   logical byte index b = round * LANES_OCD + lane
    //   phys_addr = round * DEPTH + logical_addr
    //
    //   round 0 -> bytes [0 .. LANES_OCD-1]
    //   round 1 -> bytes [LANES_OCD .. 2*LANES_OCD-1]
    //   ...
    //
    // Each logical entry of width DATA_W bits and depth DEPTH is mapped onto
    // LANES_OCD parallel OCD sram1024x8 macros, where:
    //
    //   PHYS_DEPTH = 1024 (fixed: one sram1024x8 per lane)
    //   ROUNDS     = PHYS_DEPTH / DEPTH          (e.g. 8 for DEPTH=128)
    //   LANES_OCD  = ceil(BYTE_LANES / ROUNDS)   (lanes in parallel per round)
    //
    // Physical addressing:   phys_addr = round * DEPTH + logic_addr
    //
    // Read timing (ROUNDS=8 example, DEPTH=128):
    //   Cycle 0 : rd_en → round-0 address presented to SRAMs; waitrequest=1
    //   ...
    //   Cycle 7 : round-6 Q captured; round-7 issued;  waitrequest=1
    //   Cycle 8 : round-7 Q available (combinatorial from SRAM output);
    //             rd_data assembled; waitrequest=0
    //
    // Write timing: same ROUNDS-cycle serialization.  waitrequest is also
    // asserted during writes so a pending read does not race with an in-flight
    // write to the same physical addresses.
    //
    // For DEPTH=PHYS_DEPTH (e.g. DEPTH=1024): ROUNDS=1, LANES_OCD=BYTE_LANES,
    // one cycle access — equivalent to a parallel sram1024x8 array, no stall.
    //
    // Requires: DEPTH divides PHYS_DEPTH evenly (verified by $fatal assertion below).
    // ---------------------------------------------------------------
    end else if (STYLE_HINT == STYLE_OCD_SERIAL) begin : gen_ocd_serial

        localparam int unsigned PHYS_DEPTH = 1024;

        // ── DEPTH > PHYS_DEPTH: address-banked, no serialization ────────────
        // Each byte lane maps to one mem_1r1w_sync(DEPTH,STYLE_MACRO).
        // Macro tier selection inside mem_1r1w_sync is depth-dependent
        // (256/512/1024 with banking as needed).
        // waitrequest = 0, latency = 1 cycle (same as STYLE_MACRO).
        if (DEPTH > PHYS_DEPTH) begin : gen_ocd_banked

            assign waitrequest = 1'b0;
            logic [7:0] lane_rd_bk [0:BYTE_LANES-1];
            logic [MEM_W-1:0] rd_data_raw_bk_c;
            logic [MEM_W-1:0] rd_data_bypass_bk_c;

            for (genvar lane = 0; lane < BYTE_LANES; lane++) begin : gen_lane
                mem_1r1w_sync #(
                    .DATA_W     (8),
                    .DEPTH      (DEPTH),
                    .STYLE_HINT (STYLE_MACRO)
                ) u_ocd (
                    .clk     (clk),
                    .rd_en   (ena),
                    .rd_addr (rd_addr),
                    .rd_data (lane_rd_bk[lane]),
                    .wr_en   (ena && wr_en && wr_byte_en[lane]),
                    .wr_addr (wr_addr),
                    .wr_data (wr_data[lane*8 +: 8])
                );
            end

            // Same combinational write-first bypass as gen_macro.
            always_comb begin
                for (int i = 0; i < BYTE_LANES; i++) begin
                    rd_data_raw_bk_c[i*8 +: 8] = lane_rd_bk[i];
                end
                rd_data_bypass_bk_c = rd_data_raw_bk_c;
                for (int byte_idx = 0; byte_idx < BYTE_LANES; byte_idx = byte_idx + 1) begin
                    if (wr_byte_en[byte_idx]) begin
                        rd_data_bypass_bk_c[byte_idx*8 +: 8] = wr_data[byte_idx*8 +: 8];
                    end
                end
                rd_data = (wr_en && (wr_addr == rd_addr)) ? rd_data_bypass_bk_c : rd_data_raw_bk_c;
            end

        // ── DEPTH <= PHYS_DEPTH: serialized ROUNDS-cycle path ───────────────
        end else begin : gen_ocd_rounds

        // ── Static parameters ──────────────────────────────────────────────
        localparam int unsigned ROUNDS     = PHYS_DEPTH / DEPTH;
        localparam int unsigned LANES_OCD  = (BYTE_LANES + ROUNDS - 1) / ROUNDS;
        localparam int unsigned PHYS_AW    = $clog2(PHYS_DEPTH); // 9
        localparam int unsigned RND_W      = $clog2(ROUNDS + 1); // counter: 0..ROUNDS

        // Sanity checks (elaboration-time)
        initial begin
            if ((PHYS_DEPTH % DEPTH) != 0) begin
                $fatal(1,
                    "mem_bytelane_sync OCD_SERIAL: DEPTH=%0d must divide %0d",
                    DEPTH, PHYS_DEPTH);
            end
        end

        // ── SRAM instances: LANES_OCD parallel 1r1w wrappers ───────────────
        // Each wrapper is DEPTH=PHYS_DEPTH and resolves to banked
        // sram256x8m8wm1 macros on GF180 macro-intent paths.
        logic [7:0]       ocd_q [0:LANES_OCD-1];   // registered SRAM output
        logic [PHYS_AW-1:0] ocd_addr_r;            // registered physical address to SRAM
        logic             ocd_wr_en_r;
        logic [7:0]       ocd_wr_data_r [0:LANES_OCD-1];
        logic [LANES_OCD-1:0] ocd_wr_be_r;

        for (genvar lane = 0; lane < LANES_OCD; lane++) begin : gen_ocd_lane
            mem_1r1w_sync #(
                .DATA_W     (8),
                .DEPTH      (PHYS_DEPTH),
                .STYLE_HINT (STYLE_MACRO)  // maps to OCD macro when DEADHORSE_GF180_OCD_SRAM_SP_MACRO defined
            ) u_ocd (
                .clk     (clk),
                .rd_en   (1'b1),
                .rd_addr (ocd_addr_r),
                .rd_data (ocd_q[lane]),
                .wr_en   (ocd_wr_en_r && ocd_wr_be_r[lane]),
                .wr_addr (ocd_addr_r),
                .wr_data (ocd_wr_data_r[lane])
            );
        end

        // ── FSM state ──────────────────────────────────────────────────────
        // rd_ctr_r / wr_ctr_r:  0 = idle, 1..ROUNDS = in progress
        // rd_ctr_r == ROUNDS means all addresses issued; ocd_q has last-round
        // data combinatorially this cycle → rd_data valid this cycle.
        logic [RND_W-1:0]  rd_ctr_r;
        logic [RND_W-1:0]  wr_ctr_r;
        logic [ADDR_W-1:0] rd_addr_r;    // held logical read address
        logic              rd_req_seen_r;
        logic [ADDR_W-1:0] wr_addr_r;    // held logical write address
        logic [MEM_W-1:0] wr_data_r;    // held write data
        logic [BYTE_LANES-1:0] wr_byte_en_r;
        // Accumulator for rounds 0..ROUNDS-2 (last round comes directly from ocd_q)
        logic [(ROUNDS > 1 ? ROUNDS-1 : 1)*LANES_OCD*8-1:0] rd_accum_r;

        // ── Read data: combinatorial assembly ─────────────────────────────
        // At rd_ctr_r == ROUNDS: ocd_q[lane] = SRAM output for round ROUNDS-1
        //   (issued one cycle ago at rd_ctr_r == ROUNDS-1).
        // rd_accum_r holds rounds 0..ROUNDS-2 captured in earlier cycles.
        // rd_data is assembled combinatorially so it is valid at rd_ctr_r == ROUNDS
        // (no extra register stage, keeping total latency at ROUNDS cycles).
        // After the access completes (rd_ctr_r → 0), the combinatorial rd_data
        // stays stable until the next access changes ocd_addr_r.
        always_comb begin
            rd_data = '0;
            // Rounds 0..ROUNDS-2 from registered accumulator
            for (int r = 0; r < ROUNDS - 1; r++) begin
                for (int lane = 0; lane < LANES_OCD; lane++) begin
                    automatic int bit_base = (r * LANES_OCD + lane) * 8;
                    if (bit_base < MEM_W) begin
                        rd_data[bit_base +: 8] = rd_accum_r[r * LANES_OCD * 8 + lane * 8 +: 8];
                    end
                end
            end
            // Last round (ROUNDS-1) from live ocd_q (registered SRAM output)
            for (int lane = 0; lane < LANES_OCD; lane++) begin
                automatic int bit_base = ((ROUNDS - 1) * LANES_OCD + lane) * 8;
                if (bit_base < MEM_W) begin
                    rd_data[bit_base +: 8] = ocd_q[lane];
                end
            end
        end

        // ── waitrequest ────────────────────────────────────────────────────
        // Asserted during cycles 0..ROUNDS-1 of a read (rd_ctr_r in [1..ROUNDS-1]).
        // Asserted during all cycles of a write (wr_ctr_r != 0).
        // Deasserted at rd_ctr_r == ROUNDS (read complete, rd_data valid) and when idle.
        assign waitrequest = ((rd_ctr_r != '0) && (rd_ctr_r != RND_W'(ROUNDS)))
                           || (wr_ctr_r != '0);

        // ── Physical address drive ──────────────────────────────────────────
        // ocd_addr_r is registered — updated each cycle to the next round's address.
        // During reads: ocd_addr_r = round * DEPTH + rd_addr_r (registered from FSM)
        // During writes: ocd_addr_r = round * DEPTH + wr_addr_r
        // Idle: keep last address (stale reads are harmless — ocd_q unused).

        // ── Main FSM ───────────────────────────────────────────────────────
        // Read side uses address-change triggering with first-request tracking
        // (rd_req_seen_r) so the first request is never dropped when rd_addr
        // equals reset value.
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                rd_ctr_r     <= '0;
                wr_ctr_r     <= '0;
                rd_addr_r    <= '0;
            rd_req_seen_r <= 1'b0;
                wr_addr_r    <= '0;
                wr_data_r    <= '0;
                wr_byte_en_r <= '0;
                rd_accum_r   <= '0;
                ocd_addr_r   <= '0;
                ocd_wr_en_r  <= 1'b0;
                ocd_wr_be_r  <= '0;
                for (int l = 0; l < LANES_OCD; l++) ocd_wr_data_r[l] <= 8'h00;
            end else begin
                // Default: no write to SRAM this cycle
                ocd_wr_en_r <= 1'b0;
                ocd_wr_be_r <= '0;

                // ── Read FSM ──────────────────────────────────────────────
                if (rd_ctr_r == '0) begin
                    // Idle: start new read when rd_en and address changes (or first read)
                    if (ena && (!rd_req_seen_r || (rd_addr != rd_addr_r))) begin
                        rd_addr_r  <= rd_addr;
                        rd_req_seen_r <= 1'b1;
                        rd_accum_r <= '0;
                        // Issue round-0 address; ocd_q will have it 1 cycle later (rd_ctr_r == 1)
                        ocd_addr_r <= PHYS_AW'(rd_addr);
                        rd_ctr_r   <= RND_W'(1);
                    end
                end else if (rd_ctr_r == RND_W'(ROUNDS)) begin
                    // Final state: rd_data valid this cycle (combinatorial).
                    // Return to idle and accept a new read if address changed.
                    rd_ctr_r <= '0;
                    if (ena && (!rd_req_seen_r || (rd_addr != rd_addr_r))) begin
                        rd_addr_r  <= rd_addr;
                        rd_req_seen_r <= 1'b1;
                        rd_accum_r <= '0;
                        ocd_addr_r <= PHYS_AW'(rd_addr);
                        rd_ctr_r   <= RND_W'(1);
                    end
                end else begin
                    // Running (rd_ctr_r in [1..ROUNDS-1]):
                    // Capture SRAM output for round (rd_ctr_r - 1) into accumulator.
                    if (rd_ctr_r < RND_W'(ROUNDS)) begin
                        // Rounds 0..ROUNDS-2 go into the accumulator.
                        // Round ROUNDS-1 is captured combinatorially via ocd_q at rd_ctr_r == ROUNDS.
                        automatic int r = int'(rd_ctr_r) - 1;
                        if (r < (ROUNDS - 1)) begin
                            for (int lane = 0; lane < LANES_OCD; lane++) begin
                                rd_accum_r[r * LANES_OCD * 8 + lane * 8 +: 8] <= ocd_q[lane];
                            end
                        end
                    end
                    // Issue next round's address
                    ocd_addr_r <= PHYS_AW'(rd_ctr_r) * PHYS_AW'(DEPTH) + PHYS_AW'(rd_addr_r);
                    rd_ctr_r   <= rd_ctr_r + 1;
                end

                // ── Write FSM ─────────────────────────────────────────────
                // Writes are accepted when no read or write is active.
                // They serialize across ROUNDS cycles, one round per cycle.
                if (wr_ctr_r == '0) begin
                    if (ena && wr_en && rd_ctr_r == '0) begin
                        // Capture write operands and start round-0 write
                        wr_addr_r    <= wr_addr;
                        wr_data_r    <= wr_data;
                        wr_byte_en_r <= wr_byte_en;
                        // Round 0: physical addr = 0 * DEPTH + wr_addr
                        ocd_addr_r   <= PHYS_AW'(wr_addr);
                        // Build per-lane write enables for round 0
                        for (int lane = 0; lane < LANES_OCD; lane++) begin
                            automatic int byte_idx = 0 * LANES_OCD + lane;
                            ocd_wr_be_r[lane]   <= (byte_idx < BYTE_LANES)
                                                ? wr_byte_en[byte_idx] : 1'b0;
                            ocd_wr_data_r[lane] <= (byte_idx < BYTE_LANES) ?
                                                   wr_data[byte_idx * 8 +: 8] : 8'h00;
                        end
                        ocd_wr_en_r <= 1'b1;
                        wr_ctr_r    <= RND_W'(1);
                    end
                end else if (wr_ctr_r == RND_W'(ROUNDS)) begin
                    // Write complete
                    wr_ctr_r    <= '0;
                    ocd_wr_en_r <= 1'b0;
                end else begin
                    // Running write: issue round wr_ctr_r
                    ocd_addr_r <= PHYS_AW'(wr_ctr_r) * PHYS_AW'(DEPTH) + PHYS_AW'(wr_addr_r);
                    for (int lane = 0; lane < LANES_OCD; lane++) begin
                        automatic int byte_idx = int'(wr_ctr_r) * LANES_OCD + lane;
                        ocd_wr_be_r[lane]   <= (byte_idx < BYTE_LANES)
                                            ? wr_byte_en_r[byte_idx] : 1'b0;
                        ocd_wr_data_r[lane] <= (byte_idx < BYTE_LANES) ?
                                               wr_data_r[byte_idx * 8 +: 8] : 8'h00;
                    end
                    ocd_wr_en_r <= 1'b1;
                    wr_ctr_r    <= wr_ctr_r + 1;
                end
            end
        end

        end // gen_ocd_rounds / gen_ocd_banked

    // ---------------------------------------------------------------
    // STYLE_HINT == STYLE_AUTO (or any other value) : FF array
    // ---------------------------------------------------------------
    end else begin : gen_auto

        assign waitrequest = 1'b0;

        logic [MEM_W-1:0] mem [0:DEPTH-1];
        logic [MEM_W-1:0] merged_wr_data_c;
        integer byte_idx;

        always_comb begin
            merged_wr_data_c = mem[wr_addr];
            for (byte_idx = 0; byte_idx < BYTE_LANES; byte_idx = byte_idx + 1) begin
                if (wr_byte_en[byte_idx]) begin
                    merged_wr_data_c[byte_idx*8 +: 8] = wr_data[byte_idx*8 +: 8];
                end
            end
        end

        initial begin
            for (int init_idx = 0; init_idx < DEPTH; init_idx++) begin
                mem[init_idx] = '0;
            end
            rd_data = '0;
        end

        always_ff @(posedge clk) begin
            if (!rst_n) begin
                rd_data <= '0;
            end else if (ena) begin
                if (wr_en) begin
                    mem[wr_addr] <= merged_wr_data_c;
                end
                if (wr_en && (wr_addr == rd_addr)) begin
                    rd_data <= merged_wr_data_c;
                end else begin
                    rd_data <= mem[rd_addr];
                end
            end
        end

    end

endmodule

`default_nettype wire

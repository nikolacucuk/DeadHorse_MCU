// CPU-armed, reset-held executable DMA update controller.
//
// private CPU MMIO -> captured descriptor -> quiesce/drain -> hold CPU reset
//   -> native RX DMA -> quiesce/drain -> independent SRAM CRC -> ROM handoff
//
// This private MMIO target is reachable only from the selected performance
// CPU's ordered bus. No lite/native LocalBus master is connected to it.
// The CRC detects corruption, not an unauthorized image or malicious CPU.
// The descriptor is software-programmed before arm, then held stable across
// the reset-held DMA window; only a validated staged handoff reaches ROM.
`default_nettype none
module soc_update_control (
    input wire clk, reset_n, core_reset_n, external_abort, boot_done,
    input wire mmio_req, mmio_we, input wire [3:0] mmio_be,
    input wire [5:0] mmio_offset, input wire [31:0] mmio_wdata,
    output wire mmio_gnt, output logic mmio_rvalid, mmio_err,
    output logic [31:0] mmio_rdata,
    input wire consume_staged,
    input wire cpu_drained, dma_drained, sram_idle,
    output wire stop_cpu, stop_dma, stop_sram, hold_cpu_reset, imem_write_allow,
    output wire window_ready, staged_valid, update_active,
    output wire update_authorized, output logic update_start,
    output wire [31:0] update_address, output wire [15:0] update_count,
    output wire [4:0] update_endpoint,
    input wire update_accepted, update_done, update_failed,
    output wire validator_req, output wire [31:0] validator_addr,
    input wire validator_gnt, validator_rvalid, validator_err,
    input wire [31:0] validator_rdata, output wire validator_busy
);
    // Registers may only be changed by the performance CPU before an arm.
    // Capturing the descriptor here separates pre-reset CPU privilege from
    // the later DMA transfer, which runs while that CPU is held in reset.
    logic [31:0] address, crc_expected, entry;
    logic [15:0] count;
    logic [4:0] endpoint;
    logic seq_request, seq_commit, seq_abort, validate_start;
    logic [2:0] phase;
    localparam [2:0] READY=0, WAIT_WINDOW=1, WAIT_ACCEPT=2, WAIT_DMA=3,
                     WAIT_VERIFY=4, WAIT_RESULT=5, FAILED=6;
    wire seq_failed, validator_done, validator_valid, validation_ready;
    wire [32:0] descriptor_end = {1'b0,address} + {17'b0,count};
    // Executable updates target IMEM only: 0x2000_0000..0x2000_3FFF (16 KiB).
    wire descriptor_valid = address >= 32'h2000_0000 &&
        descriptor_end <= 33'h0_2000_4000 && count >= 2 &&
        endpoint < 8 && endpoint[0] &&
        entry >= address && !entry[0] && ({1'b0,entry}+33'd2 <= descriptor_end);
    wire write_ok = mmio_we && mmio_be == 4'hf && phase == READY && boot_done;
    wire arm = write_ok && mmio_offset == 6'h18 &&
               mmio_wdata == 32'h5550_4454 && descriptor_valid;
    wire take = mmio_req && mmio_gnt;
    assign mmio_gnt = reset_n && !mmio_rvalid;
    assign update_address = address;
    assign update_count = count;
    assign update_endpoint = endpoint;
    assign update_active = phase != READY || staged_valid;
    // Even a malformed or repeated pulse cannot authorize a native start
    // unless the controller is in the reset-held window.
    assign update_authorized = window_ready && hold_cpu_reset && !core_reset_n;

    soc_exec_update u_sequence (
        .clk, .reset_n, .request(seq_request), .commit(seq_commit),
        .abort_update(seq_abort || external_abort),
        .validation_done(validator_done), .validated(validator_valid),
        .consume_staged(consume_staged || external_abort),
        .cpu_drained, .dma_drained, .memory_idle(sram_idle && !validator_busy),
        .stop_cpu, .stop_dma, .stop_sram, .hold_cpu_reset, .imem_write_allow,
        .window_ready, .validation_ready, .failed(seq_failed), .staged_valid
    );
    soc_staged_validator u_validator (
        .clk, .reset_n, .start(validate_start), .abort_validation(external_abort || seq_abort),
        .expected_crc(crc_expected), .entry,
        .req(validator_req), .addr(validator_addr), .gnt(validator_gnt),
        .rvalid(validator_rvalid), .err(validator_err), .rdata(validator_rdata),
        .busy(validator_busy), .done(validator_done), .valid(validator_valid)
    );

    // Registered LocalBus reply is held for one cycle per accepted access.
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            mmio_rvalid <= 0; mmio_err <= 0; mmio_rdata <= 0;
            address <= 0; count <= 0; endpoint <= 0; crc_expected <= 0; entry <= 0;
            seq_request <= 0; seq_commit <= 0; seq_abort <= 0;
            validate_start <= 0; update_start <= 0; phase <= READY;
        end else begin
            mmio_rvalid <= take;
            seq_request <= 0; seq_commit <= 0; seq_abort <= 0;
            validate_start <= 0; update_start <= 0;
            if (take) begin
                mmio_err <= 0; mmio_rdata <= 0;
                if (mmio_be != 4'hf) mmio_err <= 1;
                else if (!mmio_we) begin
                    case (mmio_offset)
                        6'h04: mmio_rdata <= address;
                        6'h08: mmio_rdata <= {16'b0,count};
                        6'h0c: mmio_rdata <= {27'b0,endpoint};
                        6'h10: mmio_rdata <= crc_expected;
                        6'h14: mmio_rdata <= entry;
                        6'h1c: mmio_rdata <= {28'b0,staged_valid,seq_failed,window_ready,phase!=READY};
                        // ROM reads this before using its DMEM stack.
                        6'h20: mmio_rdata <= staged_valid && !boot_done ? entry : 0;
                        default: mmio_err <= 1;
                    endcase
                end else if (!write_ok) mmio_err <= 1;
                else begin
                    case (mmio_offset)
                        6'h04: address <= mmio_wdata;
                        6'h08: if (mmio_wdata[31:16] == 0) count <= mmio_wdata[15:0]; else mmio_err <= 1;
                        6'h0c: if (mmio_wdata[31:5] == 0) endpoint <= mmio_wdata[4:0]; else mmio_err <= 1;
                        6'h10: crc_expected <= mmio_wdata;
                        6'h14: entry <= mmio_wdata;
                        6'h18: if (arm) begin
                            seq_request <= 1; phase <= WAIT_WINDOW;
                        end else mmio_err <= 1;
                        default: mmio_err <= 1;
                    endcase
                end
            end
            case (phase)
                WAIT_WINDOW: if (external_abort) begin seq_abort <= 1; phase <= FAILED; end
                    else if (update_authorized) begin update_start <= 1; phase <= WAIT_ACCEPT; end
                WAIT_ACCEPT: if (external_abort || update_failed) begin seq_abort <= 1; phase <= FAILED; end
                    else if (update_accepted) phase <= WAIT_DMA;
                WAIT_DMA: if (external_abort || update_failed) begin seq_abort <= 1; phase <= FAILED; end
                    else if (update_done) begin seq_commit <= 1; phase <= WAIT_VERIFY; end
                WAIT_VERIFY: if (external_abort) begin seq_abort <= 1; phase <= FAILED; end
                    else if (validation_ready) begin validate_start <= 1; phase <= WAIT_RESULT; end
                WAIT_RESULT: if (external_abort) begin seq_abort <= 1; phase <= FAILED; end
                    else if (validator_done && !validator_valid) phase <= FAILED;
                    else if (staged_valid) phase <= READY;
                default: begin end
            endcase
            // Revoke the captured capability after consumption or failure.
            // The DMA engine has already snapshotted a started descriptor.
            if (consume_staged || phase == FAILED || seq_failed) begin
                address <= 0; count <= 0; endpoint <= 0; crc_expected <= 0; entry <= 0;
            end
        end
    end
endmodule
`default_nettype wire

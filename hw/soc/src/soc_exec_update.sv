// Reset-held executable-update sequencer; integration must provide real drains.
//
// request -> stop CPU/DMA -> drain -> hold CPU reset -> DMA update window
//         -> stop DMA -> drain -> validate -> drain -> staged-valid -> restart
// Abort or failed validation drains and remains reset-held until a new request.
// SRAM admission stays open during each drain: closing it sooner would strand
// already-granted work and make the drain condition impossible to satisfy.
//
// All inputs are synchronous to clk. cpu_drained includes instruction, data,
// MMIO and XIP responses; dma_drained includes peripheral and memory work.
// memory_idle must refer to the split SRAM service after stop_sram is asserted.
// Validation uses an independently arbitrated read-only client while
// validation_ready is high. The caller must report validation_done only after
// independently checking the image. staged_valid is a handoff, not
// authentication or a ROM implementation.
`default_nettype none

module soc_exec_update (
    input wire clk, input wire reset_n,
    input wire request, input wire commit, input wire abort_update,
    input wire validation_done, input wire validated, input wire consume_staged,
    input wire cpu_drained, input wire dma_drained, input wire memory_idle,
    output logic stop_cpu, output logic stop_dma, output logic stop_sram,
    output logic hold_cpu_reset, output logic imem_write_allow,
    output logic window_ready, output logic validation_ready, output logic failed,
    output logic staged_valid
);
    typedef enum logic [3:0] {
        RUN, DRAIN, WINDOW, FINISH_DRAIN, VERIFY, VERIFY_DRAIN, ABORT_DRAIN, RELEASE, FAILED
    } state_t;
    state_t state;
    logic abort_pending;

    // Admission controls remain asserted throughout the reset transition;
    // DMA is reopened only during the explicit reset-held update window.
    // stop_sram is delayed until all offers/responses (including validator
    // readback) drain, then remains asserted in RELEASE/FAILED.
    always_comb begin
        stop_cpu = (state != RUN);
        stop_dma = (state != RUN && state != WINDOW);
        // Existing CPU/DMA/validator offers must still reach SRAM while their
        // clients drain. Closing the SRAM gate at DRAIN entry deadlocks an
        // already-offered transfer and is not a valid flush.
        stop_sram = (state == RELEASE || state == FAILED);
        hold_cpu_reset = (state == WINDOW || state == FINISH_DRAIN ||
                          state == VERIFY || state == VERIFY_DRAIN || state == ABORT_DRAIN ||
                          state == RELEASE || state == FAILED);
        window_ready = (state == WINDOW);
        validation_ready = (state == VERIFY);
        imem_write_allow = window_ready;
        failed = (state == FAILED);
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state <= RUN;
            abort_pending <= 1'b0;
            staged_valid <= 1'b0;
        end else begin
            case (state)
                RUN: begin
                    if (consume_staged) staged_valid <= 1'b0;
                    if (request) begin
                        staged_valid <= 1'b0;
                        abort_pending <= 1'b0;
                        state <= DRAIN;
                    end
                end
                DRAIN: begin
                    if (abort_update) abort_pending <= 1'b1;
                    if (cpu_drained && dma_drained && memory_idle) begin
                        if (abort_pending || abort_update) state <= FAILED;
                        else state <= WINDOW;
                    end
                end
                WINDOW: begin
                    if (abort_update) state <= ABORT_DRAIN;
                    else if (commit) state <= FINISH_DRAIN;
                end
                FINISH_DRAIN: begin
                    if (abort_update) state <= ABORT_DRAIN;
                    else if (dma_drained && memory_idle) state <= VERIFY;
                end
                VERIFY: begin
                    if (abort_update) state <= ABORT_DRAIN;
                    else if (validation_done) begin
                        if (validated) state <= VERIFY_DRAIN;
                        else state <= ABORT_DRAIN;
                    end
                end
                VERIFY_DRAIN: begin
                    if (abort_update) state <= ABORT_DRAIN;
                    else if (memory_idle) begin
                        staged_valid <= 1'b1;
                        state <= RELEASE;
                    end
                end
                ABORT_DRAIN: begin
                    if (dma_drained && memory_idle) state <= FAILED;
                end
                RELEASE: state <= RUN;
                FAILED: begin
                    if (request) begin
                        staged_valid <= 1'b0;
                        abort_pending <= 1'b0;
                        state <= WINDOW;
                    end
                end
                default: state <= FAILED;
            endcase
        end
    end
`ifdef FORMAL
    always_ff @(posedge clk) begin
        if (reset_n) begin
            assert(!imem_write_allow || (hold_cpu_reset && stop_cpu && window_ready));
            assert(!window_ready || !stop_dma);
            assert(!validation_ready || (hold_cpu_reset && stop_cpu && stop_dma && !imem_write_allow));
            assert(!failed || (hold_cpu_reset && stop_cpu && stop_dma && stop_sram));
        end
    end
`endif
endmodule

`default_nettype wire

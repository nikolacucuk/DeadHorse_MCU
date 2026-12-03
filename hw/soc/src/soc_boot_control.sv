// Monotonic ROM write-authority seal and boot status.
// Only the CPU's private MMIO route reaches this register; DMA cannot.
//
// core reset -> ROM writes allowed -> SEAL -> application (no reopen)
//                                  -> FAIL -> stopped/error status
//
// This does not implement a staged-image handoff or executable-update drain.
// The service epoch owns the response register; core reset restarts the
// monotonic ROM/application state without discarding an accepted MMIO reply.
`default_nettype none
module soc_boot_control (
    input wire clk, service_reset_n, core_reset_n,
    input wire req, we, input wire [3:0] be, input wire [31:0] wdata,
    output wire gnt, output logic rvalid, err, output logic [31:0] rdata,
    output wire boot_cpu_imem_allow, boot_done, boot_error
);
    typedef enum logic [1:0] {BOOTING, SEALED, FAILED} boot_state_t;
    boot_state_t boot_state;
    wire legal_write = we && be == 4'hf &&
        ((wdata == 32'h5345_414c && boot_state == BOOTING) ||
         (wdata == 32'h4641_494c && boot_state == BOOTING));
    wire legal_read = !we && be == 4'hf;
    wire take = req && gnt;
    wire boot_reset_n = core_reset_n && service_reset_n;
    assign gnt = service_reset_n && !rvalid;
    assign boot_cpu_imem_allow = core_reset_n && boot_state == BOOTING;
    assign boot_done = boot_state == SEALED;
    assign boot_error = boot_state == FAILED;

    // Core reset re-enters ROM and restores the one-way BOOTING state. Only
    // reset can reopen ROM-write authority; SEAL/FAIL cannot be software-undone.
    always_ff @(posedge clk or negedge boot_reset_n) begin
        if (!boot_reset_n) boot_state <= BOOTING;
        else if (take && legal_write) begin
            if (wdata == 32'h5345_414c) boot_state <= SEALED;
            else boot_state <= FAILED;
        end
    end
    // Response belongs to the service epoch, so a client-only reset cannot
    // discard an accepted transfer before the interconnect drains it. This
    // keeps grant/response accounting intact across CPU-only reset epochs.
    always_ff @(posedge clk or negedge service_reset_n) begin
        if (!service_reset_n) begin
            rvalid <= 1'b0; err <= 1'b0; rdata <= 32'b0;
        end else begin
            rvalid <= take;
            if (take) begin
                err <= !(legal_write || legal_read);
                rdata <= legal_read ? {30'b0, boot_state} : 32'b0;
            end
        end
    end
endmodule
`default_nettype wire

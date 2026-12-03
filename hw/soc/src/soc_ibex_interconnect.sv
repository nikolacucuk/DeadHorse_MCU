// Ordered, single-outstanding Ibex instruction/data service adapter.
//
// Ibex I/D -> captured request -> ROM | SRAM | native XIP | native MMIO
//                                  -> response -> matching Ibex channel
// IDLE -> OFFER (stable payload until grant) -> WAIT_RESPONSE
//      -> RETURN_RESPONSE (original I/D owner) -> IDLE
//
// A core-only reset drops the client epoch, not the service transaction.
// Offered requests remain stable until grant and accepted requests drain;
// replies from the old epoch are never delivered to the restarted core.
// One global outstanding request avoids response tags while the saved owner
// and destination keep instruction/data and downstream responses matched.
`default_nettype none
module soc_ibex_interconnect (
    input wire clk, service_reset_n, client_reset_n, stop_cpu,
    output wire epoch_ready, cpu_drained,
    input wire i_req, input wire [31:0] i_addr,
    output wire i_gnt, i_rvalid, i_err, output wire [31:0] i_rdata,
    input wire d_req, input wire [31:0] d_addr, input wire d_we,
    input wire [3:0] d_be, input wire [31:0] d_wdata,
    output wire d_gnt, d_rvalid, d_err, output wire [31:0] d_rdata,
    output wire [31:0] rom_addr, input wire [31:0] rom_rdata,
    output wire si_req, output wire [31:0] si_addr,
    input wire si_gnt, si_rvalid, si_err, input wire [31:0] si_rdata,
    output wire sd_req, output wire [31:0] sd_addr, output wire sd_we,
    output wire [3:0] sd_be, output wire [31:0] sd_wdata,
    input wire sd_gnt, sd_rvalid, sd_err, input wire [31:0] sd_rdata,
    output wire mmio_req, output wire [31:0] mmio_addr, mmio_wdata,
    output wire [3:0] mmio_be, output wire mmio_we,
    input wire mmio_gnt, mmio_rvalid, mmio_err, input wire [31:0] mmio_rdata,
    output wire xip_req, output wire [31:0] xip_addr,
    input wire xip_gnt, xip_rvalid, xip_err, input wire [31:0] xip_rdata
);
    typedef enum logic [2:0] {IDLE, OFFER, WAIT_RESPONSE, RETURN_RESPONSE} state_t;
    typedef enum logic [2:0] {ROM, SRAM_I, SRAM_D, XIP, MMIO, INVALID} destination_t;
    state_t state;
    destination_t destination;
    logic epoch_alive, prefer_data, is_data, held_we;
    logic [31:0] held_addr, held_wdata, result;
    logic [3:0] held_be;
    logic result_error;
    wire epoch_reset_n = client_reset_n && service_reset_n;
    wire client_up = client_reset_n && service_reset_n && epoch_alive;
    wire take_data = d_req && (!i_req || prefer_data);
    wire accept = state == IDLE && client_up && !stop_cpu && (i_req || d_req);
    wire selected_data = take_data;
    wire [31:0] selected_addr = selected_data ? d_addr : i_addr;
    wire selected_we = selected_data && d_we;
    wire hit_rom = selected_addr[31:16] == 16'h0000;
    // 16-KiB IMEM 0x2000_0000..0x2000_3FFF, DMEM 0x2000_4000..0x2000_7FFF.
    wire hit_imem = selected_addr[31:14] == 18'h08000;
    wire hit_dmem = selected_addr[31:14] == 18'h08001;
    wire hit_xip = selected_addr[31:28] == 4'h1;
    wire hit_sram = hit_imem || (selected_data && hit_dmem);
    wire downstream_grant = (destination == SRAM_I && si_gnt) ||
                            (destination == SRAM_D && sd_gnt) ||
                            (destination == XIP && xip_gnt) ||
                            (destination == MMIO && mmio_gnt);
    wire downstream_valid = (destination == SRAM_I && si_rvalid) ||
                            (destination == SRAM_D && sd_rvalid) ||
                            (destination == XIP && xip_rvalid) ||
                            (destination == MMIO && mmio_rvalid);
    wire [31:0] downstream_data = destination == SRAM_I ? si_rdata :
                                  destination == SRAM_D ? sd_rdata :
                                  destination == XIP ? xip_rdata : mmio_rdata;
    wire downstream_error = destination == SRAM_I ? si_err :
                            destination == SRAM_D ? sd_err :
                            destination == XIP ? xip_err : mmio_err;
    assign i_gnt = accept && !selected_data;
    assign d_gnt = accept && selected_data;
    assign epoch_ready = client_up;
    assign cpu_drained = state == IDLE;
    assign i_rvalid = state == RETURN_RESPONSE && !is_data && client_up;
    assign d_rvalid = state == RETURN_RESPONSE && is_data && client_up;
    assign i_rdata = result; assign d_rdata = result;
    assign i_err = result_error; assign d_err = result_error;
    assign rom_addr = held_addr;
    assign si_req = state == OFFER && destination == SRAM_I;
    assign sd_req = state == OFFER && destination == SRAM_D;
    assign mmio_req = state == OFFER && destination == MMIO;
    assign xip_req = state == OFFER && destination == XIP;
    assign si_addr = held_addr;
    assign sd_addr = held_addr; assign sd_we = held_we;
    assign sd_be = held_be; assign sd_wdata = held_wdata;
    assign mmio_addr = held_addr; assign mmio_we = held_we;
    assign mmio_be = held_be; assign mmio_wdata = held_wdata;
    assign xip_addr = held_addr;

    // This asynchronous epoch flag remembers even short reset pulses; it is
    // reopened only after the prior service transaction has fully retired.
    always_ff @(posedge clk or negedge epoch_reset_n) begin
        if (!epoch_reset_n) epoch_alive <= 1'b0;
        else if (state == IDLE) epoch_alive <= 1'b1;
    end
    always_ff @(posedge clk or negedge service_reset_n) begin
        if (!service_reset_n) begin
            state <= IDLE; destination <= INVALID; prefer_data <= 1'b0;
            is_data <= 1'b0; held_we <= 1'b0; held_addr <= 0;
            held_wdata <= 0; held_be <= 0; result <= 0; result_error <= 0;
        end else begin
            case (state)
                IDLE: if (accept) begin
                    is_data <= selected_data; held_addr <= selected_addr;
                    held_we <= selected_we; held_wdata <= d_wdata;
                    held_be <= selected_data ? d_be : 4'hf;
                    prefer_data <= !selected_data;
                    if (selected_addr[1:0] != 0 ||
                        (hit_rom && selected_we) || (hit_xip && selected_we))
                        destination <= INVALID;
                    else if (hit_rom) destination <= ROM;
                    else if (hit_sram) destination <= selected_data ? SRAM_D : SRAM_I;
                    else if (hit_xip) destination <= XIP;
                    else if (selected_data) destination <= MMIO;
                    else destination <= INVALID;
                    state <= OFFER;
                end
                OFFER: begin
                    if (destination == ROM || destination == INVALID) begin
                        result <= destination == ROM ? rom_rdata : 32'b0;
                        result_error <= destination == INVALID;
                        state <= RETURN_RESPONSE;
                    end else if (downstream_grant) state <= WAIT_RESPONSE;
                end
                WAIT_RESPONSE: if (downstream_valid) begin
                    result <= downstream_error || held_we ? 32'b0 : downstream_data;
                    result_error <= downstream_error;
                    state <= RETURN_RESPONSE;
                end
                RETURN_RESPONSE: state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end
endmodule
`default_nettype wire

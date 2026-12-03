// Split 16 KiB instruction/data SRAM service for the integer ASIC composition.
//
//  instruction --\
//  CPU data ------+--> round-robin, one global outstanding --> IMEM/DMEM
//  DMA ----------/                    each: 4 banks x 4 byte lanes (16 macros)
//
//  0x2000_0000..0x2000_3FFF  IMEM  u_imem.bank0..bank3   addr[13:12] = bank
//  0x2000_4000..0x2000_7FFF  DMEM  u_dmem.bank0..bank3   addr[11:2]  = word
//  0x2000_8000 and above     decode error; no macro is enabled
//
// Each accepted request gets one ordered response, including writes/errors.
// stop_admission blocks all grants; idle then indicates no accepted response
// remains. The integrating reset/update controller must assert stop first,
// drain idle, and supply imem_write_allow only in an authorized update window.
// boot_cpu_imem_allow grants only CPU data writes, never DMA writes.
// This module alone is not that controller and does not provide boot or flush.
//
// Grant edge: capture bank, word address, data and masks. At the following
// falling edge assert the selected array's enable; only the held bank's four
// macros see CEN, and their next rising edge performs the access.
// Deassert enable on the subsequent falling edge, preserving macro hold time.
// This half-cycle enable path must be constrained and checked in STA.
// The registered response owner is held through that macro sample and the
// response phase, so the one global outstanding slot cannot be reused early.
`default_nettype none

module soc_split_sram (
`ifdef USE_POWER_PINS
    inout wire VDD,
    inout wire VSS,
`endif
    input wire clk, input wire reset_n,
    input wire stop_admission, input wire imem_write_allow, input wire boot_cpu_imem_allow,
    output wire idle,
    input wire i_req, input wire [31:0] i_addr,
    output logic i_gnt, output wire i_rvalid,
    output wire [31:0] i_rdata, output wire i_err,
    input wire d_req, input wire [31:0] d_addr, input wire d_we,
    input wire [3:0] d_be, input wire [31:0] d_wdata,
    output logic d_gnt, output wire d_rvalid,
    output wire [31:0] d_rdata, output wire d_err,
    input wire m_req, input wire [31:0] m_addr, input wire m_we,
    input wire [3:0] m_be, input wire [31:0] m_wdata,
    output logic m_gnt, output wire m_rvalid,
    output wire [31:0] m_rdata, output wire m_err
);
    logic [1:0] next_owner, selected_owner;
    typedef enum logic [1:0] {IDLE, ISSUE, RESPONSE} state_t;
    state_t state;
    logic response_bad, response_write, response_dmem;
    logic [1:0] response_owner;
    logic [9:0] held_address;
    logic [1:0] held_bank;
    logic [31:0] held_wdata;
    logic [3:0] held_be;
    logic imem_enable, dmem_enable;
    logic chosen;
    logic [31:0] selected_addr, selected_wdata;
    logic [3:0] selected_be;
    logic selected_we, hit_imem, hit_dmem, bad, accepted;
    wire [31:0] imem_data, dmem_data;

    // Round-robin chooses at most one live request. ISSUE and RESPONSE retain
    // ownership until the response is consumed, preventing bank overtaking;
    // stop_admission closes only new grants, leaving accepted work to finish.
    always_comb begin
        chosen = 1'b0;
        selected_owner = 2'd0;
        case (next_owner)
            2'd0: begin
                if (i_req) begin chosen = 1'b1; selected_owner = 2'd0; end
                else if (d_req) begin chosen = 1'b1; selected_owner = 2'd1; end
                else if (m_req) begin chosen = 1'b1; selected_owner = 2'd2; end
            end
            2'd1: begin
                if (d_req) begin chosen = 1'b1; selected_owner = 2'd1; end
                else if (m_req) begin chosen = 1'b1; selected_owner = 2'd2; end
                else if (i_req) begin chosen = 1'b1; selected_owner = 2'd0; end
            end
            default: begin
                if (m_req) begin chosen = 1'b1; selected_owner = 2'd2; end
                else if (i_req) begin chosen = 1'b1; selected_owner = 2'd0; end
                else if (d_req) begin chosen = 1'b1; selected_owner = 2'd1; end
            end
        endcase
        i_gnt = reset_n && !stop_admission && state == IDLE && chosen && selected_owner == 2'd0;
        d_gnt = reset_n && !stop_admission && state == IDLE && chosen && selected_owner == 2'd1;
        m_gnt = reset_n && !stop_admission && state == IDLE && chosen && selected_owner == 2'd2;
        selected_addr = i_addr;
        selected_we = 1'b0;
        selected_be = 4'hf;
        selected_wdata = 32'b0;
        case (selected_owner)
            2'd1: begin selected_addr = d_addr; selected_we = d_we; selected_be = d_be; selected_wdata = d_wdata; end
            2'd2: begin selected_addr = m_addr; selected_we = m_we; selected_be = m_be; selected_wdata = m_wdata; end
            default: begin end
        endcase
        // 16-KiB windows: 0x2000_0000 >> 14 = 0x08000 (IMEM), 0x08001 (DMEM).
        hit_imem = selected_addr[31:14] == 18'h08000;
        hit_dmem = selected_addr[31:14] == 18'h08001;
        bad = (selected_addr[1:0] != 2'b00) ||
              !(hit_imem || hit_dmem) ||
              (selected_owner == 2'd0 && !hit_imem) ||
              (hit_imem && selected_we && !imem_write_allow &&
               !(selected_owner == 2'd1 && boot_cpu_imem_allow));
        accepted = i_gnt || d_gnt || m_gnt;
    end

    assign idle = state == IDLE;
    assign i_rvalid = state == RESPONSE && response_owner == 2'd0;
    assign d_rvalid = state == RESPONSE && response_owner == 2'd1;
    assign m_rvalid = state == RESPONSE && response_owner == 2'd2;
    wire [31:0] result = (response_bad || response_write) ? 32'b0 :
                         response_dmem ? dmem_data : imem_data;
    assign i_rdata = result; assign d_rdata = result; assign m_rdata = result;
    assign i_err = response_bad; assign d_err = response_bad; assign m_err = response_bad;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state <= IDLE;
            next_owner <= 2'd0;
            response_owner <= 2'd0;
            response_bad <= 1'b0;
            response_write <= 1'b0;
            response_dmem <= 1'b0;
            held_address <= 10'b0;
            held_bank <= 2'b0;
            held_wdata <= 32'b0;
            held_be <= 4'b0;
        end else begin
            case (state)
                IDLE: if (accepted) begin
                    response_owner <= selected_owner;
                    response_bad <= bad;
                    response_write <= selected_we;
                    response_dmem <= hit_dmem;
                    held_bank <= selected_addr[13:12];
                    held_address <= selected_addr[11:2];
                    held_wdata <= selected_wdata;
                    held_be <= selected_be;
                    next_owner <= (selected_owner == 2'd2) ? 2'd0 : selected_owner + 2'd1;
                    state <= ISSUE;
                end
                ISSUE: state <= RESPONSE;
                RESPONSE: state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end

    // Only the active-low macro enable is launched on the falling edge.
    // Address/data/BE were captured at grant and cannot change until the
    // response drains. Bad decodes and unauthorized IMEM writes never enable
    // an array, so they cannot partially mutate physical storage. Within the
    // enabled array, soc_sram_array gates CEN to the held bank only.
    always_ff @(negedge clk or negedge reset_n) begin
        if (!reset_n) begin
            imem_enable <= 1'b0;
            dmem_enable <= 1'b0;
        end else begin
            imem_enable <= state == ISSUE && !response_bad && !response_dmem;
            dmem_enable <= state == ISSUE && !response_bad && response_dmem;
        end
    end

    soc_sram_array u_imem (
`ifdef USE_POWER_PINS
        .VDD(VDD), .VSS(VSS),
`endif
        .clk(clk), .enable(imem_enable), .bank_select(held_bank), .write(response_write),
        .address(held_address), .write_mask(held_be), .write_data(held_wdata), .read_data(imem_data)
    );
    soc_sram_array u_dmem (
`ifdef USE_POWER_PINS
        .VDD(VDD), .VSS(VSS),
`endif
        .clk(clk), .enable(dmem_enable), .bank_select(held_bank), .write(response_write),
        .address(held_address), .write_mask(held_be), .write_data(held_wdata), .read_data(dmem_data)
    );
endmodule

`default_nettype wire

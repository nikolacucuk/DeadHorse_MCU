// Reset-held staged image readback validator.
//
// start -> IMEM 4096 words -> DMEM 4096 words -> CRC/entry verdict
//                         abort/error -> drain current offer -> fail
//
// The CRC covers all 32768 bytes (16-KiB IMEM then 16-KiB DMEM, i.e.
// 0x2000_0000..0x2000_7FFF) in ascending address order, least-significant
// byte first per word, using CRC-32/ISO-HDLC. Checking complete banks includes
// tails and avoids trusting a producer's declared segment lengths. This block
// does not authenticate an image or grant DMA/CPU access to SRAM.
// Entry validity is checked independently (even address inside IMEM); the
// complete-bank digest is compared only after the final granted read returns.
`default_nettype none
module soc_staged_validator (
    input wire clk, reset_n,
    input wire start, abort_validation,
    input wire [31:0] expected_crc, entry,
    output logic req, output logic [31:0] addr,
    input wire gnt, rvalid, err, input wire [31:0] rdata,
    output logic busy, done, valid
);
    typedef enum logic [1:0] {IDLE, OFFER, WAIT_RESPONSE} state_t;
    state_t state;
    logic [12:0] index;
    logic [31:0] crc, expected;
    logic cancelled, entry_ok;

    // CRC is updated independently from the producer using SRAM readback.
    function automatic [31:0] crc_word(input [31:0] previous, input [31:0] word);
        reg [31:0] value;
        begin
            value = previous;
            for (integer byte_index = 0; byte_index < 4; byte_index = byte_index + 1) begin
                value = value ^ ((word >> (8 * byte_index)) & 32'hff);
                for (integer bit_index = 0; bit_index < 8; bit_index = bit_index + 1)
                    value = (value >> 1) ^ (value[0] ? 32'hedb88320 : 32'b0);
            end
            crc_word = value;
        end
    endfunction

    always_comb begin
        busy = state != IDLE;
        req = state == OFFER;
        addr = 32'h2000_0000 + {17'b0, index, 2'b00};
    end

    // An abort never withdraws an offered request: an ungranted offer remains
    // stable until accepted, then its response is consumed before done pulses.
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state <= IDLE;
            index <= 0;
            crc <= 32'hffff_ffff;
            expected <= 0;
            cancelled <= 0;
            entry_ok <= 0;
            done <= 0;
            valid <= 0;
        end else begin
            done <= 0;
            case (state)
                IDLE: if (start) begin
                    index <= 0;
                    crc <= 32'hffff_ffff;
                    expected <= expected_crc;
                    entry_ok <= entry[31:14] == 18'h08000 && !entry[0];
                    cancelled <= abort_validation;
                    valid <= 0;
                    state <= OFFER;
                end
                OFFER: begin
                    if (abort_validation) cancelled <= 1;
                    if (gnt) state <= WAIT_RESPONSE;
                end
                WAIT_RESPONSE: begin
                    if (abort_validation) cancelled <= 1;
                    if (rvalid) begin
                        if (cancelled || abort_validation || err) begin
                            done <= 1;
                            valid <= 0;
                            state <= IDLE;
                        end else if (index == 13'd8191) begin
                            done <= 1;
                            valid <= entry_ok && (~crc_word(crc, rdata) == expected);
                            state <= IDLE;
                        end else begin
                            crc <= crc_word(crc, rdata);
                            index <= index + 1'b1;
                            state <= OFFER;
                        end
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
`default_nettype wire

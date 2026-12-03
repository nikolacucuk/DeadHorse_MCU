// SPDX-License-Identifier: Apache-2.0
//
// 1-1-1 SPI-NOR read master for boot and CPU MMIO access.
//
//       MMIO ADDRESS/LENGTH/START
//                  |
//     0x03 + 24-bit address, MSB first
//                  |
//       mode-0 byte shifter ----> IO0/MOSI
//                  ^             IO1/MISO <---- flash
//                  |
//       one-byte RX holding register --RX_READY/POP--> Ibex
//
// The controller deliberately supports only standard 0x03 single-lane reads;
// IO2/WP# and IO3/HOLD# are held high and are not used for quad transfers.
// SCLK is low and CS# high in reset and idle. With the default 10 MHz system
// clock and 5 MHz SPI target, SCLK toggles on every system-clock cycle.
`default_nettype none

module asic_spi_nor_master #(
    parameter int unsigned SYS_CLK_HZ = 10_000_000,
    parameter int unsigned SPI_CLK_HZ = 5_000_000
) (
    input  logic        clk_i,
    input  logic        rst_n_i,

    input  logic        start_i,
    input  logic [23:0] address_i,
    input  logic [23:0] length_i,
    output logic        busy_o,
    output logic        done_o,
    output logic        error_o,
    output logic        rx_valid_o,
    output logic [7:0]  rx_data_o,
    input  logic        rx_pop_i,

    output logic        sclk_o,
    output logic        cs_n_o,
    output logic [3:0]  io_o,
    output logic [3:0]  io_oe_o,
    input  logic [3:0]  io_i
);
    localparam int unsigned HALF_PERIOD =
        (SPI_CLK_HZ == 0) ? 1 : SYS_CLK_HZ / (2 * SPI_CLK_HZ);
    localparam int unsigned DIV_W =
        (HALF_PERIOD <= 1) ? 1 : $clog2(HALF_PERIOD);

    typedef enum logic [1:0] {
        ST_IDLE,
        ST_SHIFT,
        ST_BYTE_DONE,
        ST_WAIT_POP
    } state_e;
    typedef enum logic [2:0] {
        PH_COMMAND,
        PH_ADDRESS_2,
        PH_ADDRESS_1,
        PH_ADDRESS_0,
        PH_DATA
    } phase_e;

    state_e state_r;
    phase_e phase_r;
    logic [23:0] address_r;
    logic [23:0] remaining_r;
    logic [7:0] tx_shift_r;
    logic [7:0] rx_shift_r;
    logic [7:0] rx_data_r;
    logic [2:0] bit_index_r;
    logic [DIV_W-1:0] divider_r;
    logic mosi_r;

    // IO1 is input-only. The other three data pins are outputs: MOSI carries
    // the serial stream while WP#/HOLD# stay inactive high even when idle.
    assign io_o = {2'b11, 1'b0, mosi_r};
    assign io_oe_o = 4'b1101;
    assign rx_data_o = rx_data_r;

    always_ff @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            state_r <= ST_IDLE;
            phase_r <= PH_COMMAND;
            address_r <= '0;
            remaining_r <= '0;
            tx_shift_r <= 8'hff;
            rx_shift_r <= '0;
            rx_data_r <= '0;
            bit_index_r <= 3'd7;
            divider_r <= '0;
            mosi_r <= 1'b1;
            sclk_o <= 1'b0;
            cs_n_o <= 1'b1;
            busy_o <= 1'b0;
            done_o <= 1'b0;
            error_o <= 1'b0;
            rx_valid_o <= 1'b0;
        end else begin
            unique case (state_r)
                ST_IDLE: begin
                    sclk_o <= 1'b0;
                    cs_n_o <= 1'b1;
                    mosi_r <= 1'b1;
                    divider_r <= '0;
                    if (start_i) begin
                        done_o <= 1'b0;
                        error_o <= 1'b0;
                        rx_valid_o <= 1'b0;
                        if (length_i == 0) begin
                            // A zero-length request is rejected without
                            // asserting CS# or clocking the external device.
                            error_o <= 1'b1;
                            done_o <= 1'b1;
                        end else begin
                            address_r <= address_i;
                            remaining_r <= length_i;
                            busy_o <= 1'b1;
                            cs_n_o <= 1'b0;
                            phase_r <= PH_COMMAND;
                            tx_shift_r <= 8'h03;
                            rx_shift_r <= '0;
                            bit_index_r <= 3'd7;
                            mosi_r <= 1'b0;
                            state_r <= ST_SHIFT;
                        end
                    end
                end

                ST_SHIFT: begin
                    if (divider_r == DIV_W'(HALF_PERIOD - 1)) begin
                        divider_r <= '0;
                        if (!sclk_o) begin
                            // Mode-0 samples MISO on each rising edge.
                            sclk_o <= 1'b1;
                            rx_shift_r <= {rx_shift_r[6:0], io_i[1]};
                        end else begin
                            // MOSI changes only while SCLK is low.
                            sclk_o <= 1'b0;
                            if (bit_index_r == 0) begin
                                state_r <= ST_BYTE_DONE;
                            end else begin
                                bit_index_r <= bit_index_r - 3'd1;
                                tx_shift_r <= {tx_shift_r[6:0], 1'b1};
                                mosi_r <= tx_shift_r[6];
                            end
                        end
                    end else begin
                        divider_r <= divider_r + DIV_W'(1);
                    end
                end

                ST_BYTE_DONE: begin
                    rx_shift_r <= '0;
                    bit_index_r <= 3'd7;
                    divider_r <= '0;
                    unique case (phase_r)
                        PH_COMMAND: begin
                            phase_r <= PH_ADDRESS_2;
                            tx_shift_r <= address_r[23:16];
                            mosi_r <= address_r[23];
                            state_r <= ST_SHIFT;
                        end
                        PH_ADDRESS_2: begin
                            phase_r <= PH_ADDRESS_1;
                            tx_shift_r <= address_r[15:8];
                            mosi_r <= address_r[15];
                            state_r <= ST_SHIFT;
                        end
                        PH_ADDRESS_1: begin
                            phase_r <= PH_ADDRESS_0;
                            tx_shift_r <= address_r[7:0];
                            mosi_r <= address_r[7];
                            state_r <= ST_SHIFT;
                        end
                        PH_ADDRESS_0: begin
                            phase_r <= PH_DATA;
                            tx_shift_r <= 8'hff;
                            mosi_r <= 1'b1;
                            state_r <= ST_SHIFT;
                        end
                        PH_DATA: begin
                            // rx_shift_r contains all eight rising-edge
                            // samples before the final falling edge.
                            rx_data_r <= rx_shift_r;
                            rx_valid_o <= 1'b1;
                            remaining_r <= remaining_r - 24'd1;
                            state_r <= ST_WAIT_POP;
                        end
                        default: begin
                            error_o <= 1'b1;
                            busy_o <= 1'b0;
                            done_o <= 1'b1;
                            cs_n_o <= 1'b1;
                            sclk_o <= 1'b0;
                            state_r <= ST_IDLE;
                        end
                    endcase
                end

                ST_WAIT_POP: begin
                    if (rx_pop_i && rx_valid_o) begin
                        rx_valid_o <= 1'b0;
                        if (remaining_r == 0) begin
                            // Keep CS# asserted through the final accepted
                            // byte, then return the bus to the idle levels.
                            cs_n_o <= 1'b1;
                            sclk_o <= 1'b0;
                            mosi_r <= 1'b1;
                            busy_o <= 1'b0;
                            done_o <= 1'b1;
                            state_r <= ST_IDLE;
                        end else begin
                            tx_shift_r <= 8'hff;
                            rx_shift_r <= '0;
                            bit_index_r <= 3'd7;
                            divider_r <= '0;
                            mosi_r <= 1'b1;
                            phase_r <= PH_DATA;
                            state_r <= ST_SHIFT;
                        end
                    end
                end

                default: begin
                    state_r <= ST_IDLE;
                    cs_n_o <= 1'b1;
                    sclk_o <= 1'b0;
                    mosi_r <= 1'b1;
                    busy_o <= 1'b0;
                    rx_valid_o <= 1'b0;
                    error_o <= 1'b1;
                    done_o <= 1'b1;
                end
            endcase
        end
    end

    initial begin
        if (SYS_CLK_HZ == 0 || SPI_CLK_HZ == 0 ||
            SPI_CLK_HZ > SYS_CLK_HZ/2 || HALF_PERIOD < 1)
            $fatal(1, "asic_spi_nor_master: invalid clock parameters");
    end
endmodule

`default_nettype wire

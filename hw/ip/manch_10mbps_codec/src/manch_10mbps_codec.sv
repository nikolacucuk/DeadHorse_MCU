`default_nettype none

module manch_10mbps_codec #(
    parameter int unsigned CLOCKS_PER_BIT = 4
) (
    input  logic clk_i,
    input  logic rst_n_i,

    input  logic tx_valid_i,
    output logic tx_ready_o,
    input  logic tx_bit_i,
    input  logic tx_last_i,
    output logic tx_line_o,
    output logic tx_enable_o,
    output logic tx_abort_o,

    input  logic rx_active_i,
    input  logic rx_line_i,
    output logic rx_bit_valid_o,
    output logic rx_bit_o,
    output logic rx_frame_end_o,
    output logic rx_error_o
);
    localparam int unsigned HALF_BIT_CLKS = CLOCKS_PER_BIT / 2;
    localparam int unsigned TX_COUNT_W =
        (HALF_BIT_CLKS <= 1) ? 1 : $clog2(HALF_BIT_CLKS);
    localparam int unsigned RX_COUNT_W =
        (CLOCKS_PER_BIT <= 1) ? 1 : $clog2(CLOCKS_PER_BIT);
    localparam int unsigned RX_FIRST_SAMPLE = CLOCKS_PER_BIT / 4 - 1;
    localparam int unsigned RX_SECOND_SAMPLE = (3 * CLOCKS_PER_BIT) / 4 - 1;

    typedef enum logic [1:0] {
        TX_IDLE,
        TX_FIRST_HALF,
        TX_SECOND_HALF
    } tx_state_t;

    tx_state_t tx_state_r;
    logic [TX_COUNT_W-1:0] tx_half_count_r;
    logic tx_bit_r;
    logic tx_last_r;

    logic [RX_COUNT_W-1:0] rx_phase_count_r;
    logic rx_active_d_r;
    logic rx_first_half_r;
    logic rx_first_seen_r;

    always_comb begin
        tx_ready_o = rst_n_i &&
            ((tx_state_r == TX_IDLE) ||
             ((tx_state_r == TX_SECOND_HALF) &&
              (tx_half_count_r == TX_COUNT_W'(HALF_BIT_CLKS - 1)) &&
              !tx_last_r));
        tx_enable_o = (tx_state_r != TX_IDLE);
    end

    always_ff @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            tx_state_r      <= TX_IDLE;
            tx_half_count_r <= '0;
            tx_bit_r        <= 1'b0;
            tx_last_r       <= 1'b0;
            tx_line_o       <= 1'b0;
            tx_abort_o      <= 1'b0;
        end else begin
            tx_abort_o <= 1'b0;

            case (tx_state_r)
                TX_IDLE: begin
                    tx_line_o       <= 1'b0;
                    tx_half_count_r <= '0;
                    if (tx_valid_i) begin
                        tx_bit_r        <= tx_bit_i;
                        tx_last_r       <= tx_last_i;
                        tx_line_o       <= ~tx_bit_i;
                        tx_state_r      <= TX_FIRST_HALF;
                    end
                end

                TX_FIRST_HALF: begin
                    if (tx_half_count_r == TX_COUNT_W'(HALF_BIT_CLKS - 1)) begin
                        tx_half_count_r <= '0;
                        tx_line_o       <= tx_bit_r;
                        tx_state_r      <= TX_SECOND_HALF;
                    end else begin
                        tx_half_count_r <= tx_half_count_r + TX_COUNT_W'(1);
                    end
                end

                TX_SECOND_HALF: begin
                    if (tx_half_count_r == TX_COUNT_W'(HALF_BIT_CLKS - 1)) begin
                        tx_half_count_r <= '0;
                        if (tx_last_r) begin
                            tx_line_o  <= 1'b0;
                            tx_state_r <= TX_IDLE;
                        end else if (tx_valid_i) begin
                            tx_bit_r        <= tx_bit_i;
                            tx_last_r       <= tx_last_i;
                            tx_line_o       <= ~tx_bit_i;
                            tx_state_r      <= TX_FIRST_HALF;
                        end else begin
                            tx_line_o  <= 1'b0;
                            tx_state_r <= TX_IDLE;
                            tx_abort_o <= 1'b1;
                        end
                    end else begin
                        tx_half_count_r <= tx_half_count_r + TX_COUNT_W'(1);
                    end
                end

                default: begin
                    tx_state_r      <= TX_IDLE;
                    tx_half_count_r <= '0;
                    tx_line_o       <= 1'b0;
                end
            endcase
        end
    end

    always_ff @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            rx_phase_count_r <= '0;
            rx_active_d_r    <= 1'b0;
            rx_first_half_r  <= 1'b0;
            rx_first_seen_r  <= 1'b0;
            rx_bit_valid_o   <= 1'b0;
            rx_bit_o         <= 1'b0;
            rx_frame_end_o   <= 1'b0;
            rx_error_o       <= 1'b0;
        end else begin
            rx_bit_valid_o <= 1'b0;
            rx_frame_end_o <= 1'b0;
            rx_error_o     <= 1'b0;

            if (!rx_active_i) begin
                if (rx_active_d_r) begin
                    rx_frame_end_o <= 1'b1;
                    if (rx_first_seen_r)
                        rx_error_o <= 1'b1;
                end
                rx_active_d_r   <= 1'b0;
                rx_phase_count_r <= '0;
                rx_first_seen_r <= 1'b0;
            end else if (!rx_active_d_r) begin
                rx_active_d_r    <= 1'b1;
                rx_phase_count_r <= '0;
                rx_first_seen_r  <= 1'b0;
            end else begin
                if (rx_phase_count_r == RX_COUNT_W'(RX_FIRST_SAMPLE)) begin
                    rx_first_half_r <= rx_line_i;
                    rx_first_seen_r <= 1'b1;
                end

                if (rx_phase_count_r == RX_COUNT_W'(RX_SECOND_SAMPLE)) begin
                    if (rx_first_seen_r && (rx_first_half_r != rx_line_i)) begin
                        rx_bit_o       <= ~rx_first_half_r;
                        rx_bit_valid_o <= 1'b1;
                    end else begin
                        rx_error_o <= 1'b1;
                    end
                    rx_first_seen_r <= 1'b0;
                end

                if (rx_phase_count_r == RX_COUNT_W'(CLOCKS_PER_BIT - 1))
                    rx_phase_count_r <= '0;
                else
                    rx_phase_count_r <= rx_phase_count_r + RX_COUNT_W'(1);
            end
        end
    end

    generate
        if ((CLOCKS_PER_BIT < 4) || ((CLOCKS_PER_BIT % 4) != 0)) begin : gen_bad_clock_ratio
            initial $error("CLOCKS_PER_BIT must be a multiple of four and at least four");
        end
    endgenerate
endmodule

`default_nettype wire

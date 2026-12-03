// Depth-3 reference queue tracks accepted operations alongside the DUT:
//   write/read/clear -> model pointers + 3 entries -> count/flags/head checks
// The non-power-of-two depth exercises explicit pointer wrap at DEPTH-1.
`default_nettype none

module soc_sync_fifo_formal;
    localparam int unsigned WIDTH = 8;
    localparam int unsigned DEPTH = 3;
    localparam int unsigned PTR_W = 2;
    localparam int unsigned COUNT_W = 2;

    (* gclk *) logic clk;
    (* anyseq *) logic rst_n;
    (* anyseq *) logic clear;
    (* anyseq *) logic write;
    (* anyseq *) logic [WIDTH-1:0] write_data;
    (* anyseq *) logic read;

    logic full;
    logic [WIDTH-1:0] read_data;
    logic empty;
    logic [COUNT_W-1:0] count;

    soc_sync_fifo #(
        .WIDTH(WIDTH),
        .DEPTH(DEPTH),
        .PTR_W(PTR_W),
        .COUNT_W(COUNT_W)
    ) dut (
        .clk_i(clk),
        .rst_n_i(rst_n),
        .clear_i(clear),
        .write_i(write),
        .write_data_i(write_data),
        .full_o(full),
        .read_i(read),
        .read_data_o(read_data),
        .empty_o(empty),
        .count_o(count)
    );

    logic f_past_valid = 1'b0;
    logic [WIDTH-1:0] model_q0;
    logic [WIDTH-1:0] model_q1;
    logic [WIDTH-1:0] model_q2;
    logic [PTR_W-1:0] model_read_ptr;
    logic [PTR_W-1:0] model_write_ptr;
    logic [COUNT_W-1:0] model_count;

    wire model_full = (model_count == COUNT_W'(DEPTH));
    wire model_empty = (model_count == '0);
    wire model_write_fire = write && !model_full;
    wire model_read_fire = read && !model_empty;

    always_ff @(posedge clk) begin
        f_past_valid <= 1'b1;
        if (!f_past_valid)
            assume(!rst_n);

        if (!rst_n || clear) begin
            model_read_ptr <= '0;
            model_write_ptr <= '0;
            model_count <= '0;
        end else begin
            assert(count == model_count);
            assert(full == model_full);
            assert(empty == model_empty);
            if (!model_empty)
                assert(read_data == model_q0);

            if (model_write_fire) begin
                model_write_ptr <=
                    (model_write_ptr == PTR_W'(DEPTH - 1))
                    ? '0 : model_write_ptr + PTR_W'(1);
            end
            if (model_read_fire)
                model_read_ptr <=
                    (model_read_ptr == PTR_W'(DEPTH - 1))
                    ? '0 : model_read_ptr + PTR_W'(1);

            if (model_write_fire && model_read_fire) begin
                unique case (model_count)
                    COUNT_W'(1): model_q0 <= write_data;
                    COUNT_W'(2): begin
                        model_q0 <= model_q1;
                        model_q1 <= write_data;
                    end
                    default: begin
                        model_q0 <= model_q1;
                        model_q1 <= model_q2;
                    end
                endcase
            end else if (model_write_fire) begin
                unique case (model_count)
                    COUNT_W'(0): model_q0 <= write_data;
                    COUNT_W'(1): model_q1 <= write_data;
                    COUNT_W'(2): model_q2 <= write_data;
                    default: begin
                    end
                endcase
            end else if (model_read_fire) begin
                model_q0 <= model_q1;
                model_q1 <= model_q2;
            end

            unique case ({model_write_fire, model_read_fire})
                2'b10: model_count <= model_count + COUNT_W'(1);
                2'b01: model_count <= model_count - COUNT_W'(1);
                default: model_count <= model_count;
            endcase
        end
    end

    always @(posedge clk) begin
        if (rst_n && model_count == COUNT_W'(DEPTH))
            cover(read && write);
        if (rst_n && model_count == '0)
            cover(write && !read);
        if (rst_n && model_count == COUNT_W'(DEPTH - 1) &&
            model_write_ptr == PTR_W'(DEPTH - 1) && model_write_fire)
            cover(1'b1);
        if (rst_n && model_count != '0 && clear)
            cover(1'b1);
        if (rst_n && model_count == '0 && model_read_ptr != '0)
            cover(1'b1);
    end
endmodule

`default_nettype wire

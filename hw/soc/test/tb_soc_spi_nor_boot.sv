//   flash_miso -> SPI boot loader -> four bank write handshakes
//   bank arrays are flattened as bank N at [N*width +: width] for Cocotb.
`default_nettype none

module tb_soc_spi_nor_boot (
    input  logic clk_i,
    input  logic rst_n_i,
    input  logic flash_miso_i,
    output logic flash_sclk_o,
    output logic flash_cs_n_o,

    output logic [3:0] mem_write_valid_o,
    input  logic [3:0] mem_write_ready_i,
    output logic [39:0] mem_write_address_flat_o,
    output logic [127:0] mem_write_data_flat_o,
    input  logic [3:0] mem_write_done_i,
    input  logic [3:0] mem_write_error_i,

    output logic boot_done_o,
    output logic boot_error_o,
    output logic [2:0] boot_error_code_o
);
    logic [3:0] flash_io_o;
    logic [3:0] flash_io_oe;
    logic [3:0] flash_io_i;
    logic [9:0] mem_write_address [0:3];
    logic [31:0] mem_write_data [0:3];

    assign flash_io_i = {2'b00, flash_miso_i, 1'b0};

    for (genvar bank = 0; bank < 4; bank++) begin : gen_flatten
        assign mem_write_address_flat_o[10*bank +: 10] =
            mem_write_address[bank];
        assign mem_write_data_flat_o[32*bank +: 32] =
            mem_write_data[bank];
    end

    soc_spi_nor_boot u_boot (
        .clk_i(clk_i),
        .rst_n_i(rst_n_i),
        .flash_sclk_o(flash_sclk_o),
        .flash_cs_n_o(flash_cs_n_o),
        .flash_io_o(flash_io_o),
        .flash_io_oe_o(flash_io_oe),
        .flash_io_i(flash_io_i),
        .mem_write_valid_o(mem_write_valid_o),
        .mem_write_ready_i(mem_write_ready_i),
        .mem_write_address_o(mem_write_address),
        .mem_write_data_o(mem_write_data),
        .mem_write_done_i(mem_write_done_i),
        .mem_write_error_i(mem_write_error_i),
        .boot_done_o(boot_done_o),
        .boot_error_o(boot_error_o),
        .boot_error_code_o(boot_error_code_o)
    );
endmodule

`default_nettype wire

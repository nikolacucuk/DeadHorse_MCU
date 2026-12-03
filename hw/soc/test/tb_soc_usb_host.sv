// Test-only digital host connection to the integrated SoC USB pads.
// This models logic-level bus resolution only; it is not an electrical model.
// Two production tops share clock/reset/host stimulus:
//   host drive -> resolved digital D+/D- -> lab-enabled SoC
//                                     `-> default SoC remains unattached
// Resolution follows host OE first, then lab DUT OE, then the lab D+ pull-up.
`default_nettype none

module tb_soc_usb_host (
    input  logic clk_i,
    input  logic usb_clk_48m_i,
    input  logic rst_n_i,
    input  logic vbus_present_i,
    input  logic host_uart_rx_i,
    input  logic host_drive_oe_i,
    input  logic host_dp_i,
    input  logic host_dn_i,
    output logic [39:0] lab_pad_o,
    output logic [39:0] lab_pad_oe_o,
    output logic [39:0] default_pad_o,
    output logic [39:0] default_pad_oe_o,
    output logic lab_usb_configured_o,
    output logic default_usb_configured_o,
    output logic usb_dp_pullup_o,
    output logic host_uart_tx_o
);
    logic [11:0] input_pad;
    logic [39:0] bus_pad_i;
    logic [39:0] lab_pad_cs;
    logic [39:0] lab_pad_sl;
    logic [39:0] lab_pad_ie;
    logic [39:0] lab_pad_pu;
    logic [39:0] lab_pad_pd;
    logic [39:0] default_pad_cs;
    logic [39:0] default_pad_sl;
    logic [39:0] default_pad_ie;
    logic [39:0] default_pad_pu;
    logic [39:0] default_pad_pd;
    logic [2:0] unused_lab_boot_error_code;
    logic [2:0] unused_default_boot_error_code;
    logic unused_lab_boot_done;
    logic unused_lab_boot_error;
    logic unused_default_boot_done;
    logic unused_default_boot_error;
    logic usb_dp_bus;
    logic usb_dn_bus;

    always_comb begin
        input_pad = '0;
        input_pad[0] = usb_clk_48m_i;
        input_pad[1] = vbus_present_i;
        input_pad[2] = host_uart_rx_i;

        bus_pad_i = '0;
        bus_pad_i[6] = usb_dp_bus;
        bus_pad_i[7] = usb_dn_bus;

        // The lab-enabled SoC is the USB device on this digital test bus.
        // Host drive has priority; otherwise the DUT output-enable controls
        // the resolved line, with the D+ pull-up representing idle J.
        if (host_drive_oe_i) begin
            usb_dp_bus = host_dp_i;
            usb_dn_bus = host_dn_i;
        end else if (lab_pad_oe_o[6] && lab_pad_oe_o[7]) begin
            usb_dp_bus = lab_pad_o[6];
            usb_dn_bus = lab_pad_o[7];
        end else if (lab_pad_o[8]) begin
            usb_dp_bus = 1'b1;
            usb_dn_bus = 1'b0;
        end else begin
            usb_dp_bus = 1'b0;
            usb_dn_bus = 1'b0;
        end
    end

    soc_top #(.USB_LAB_DEVELOPMENT_ENABLE(1'b1)) u_lab_usb_soc (
        .clk_i(clk_i),
        .rst_n_i(rst_n_i),
        .input_pad_i(input_pad),
        .bidir_pad_i(bus_pad_i),
        .bidir_pad_o(lab_pad_o),
        .bidir_pad_oe_o(lab_pad_oe_o),
        .bidir_pad_cs_o(lab_pad_cs),
        .bidir_pad_sl_o(lab_pad_sl),
        .bidir_pad_ie_o(lab_pad_ie),
        .bidir_pad_pu_o(lab_pad_pu),
        .bidir_pad_pd_o(lab_pad_pd),
        .boot_done_o(unused_lab_boot_done),
        .boot_error_o(unused_lab_boot_error),
        .boot_error_code_o(unused_lab_boot_error_code)
    );

    // A second real top exercises the production default-off parameter under
    // the same clock, VBUS, and host activity as the enumerating DUT.
    soc_top u_default_usb_soc (
        .clk_i(clk_i),
        .rst_n_i(rst_n_i),
        .input_pad_i(input_pad),
        .bidir_pad_i(bus_pad_i),
        .bidir_pad_o(default_pad_o),
        .bidir_pad_oe_o(default_pad_oe_o),
        .bidir_pad_cs_o(default_pad_cs),
        .bidir_pad_sl_o(default_pad_sl),
        .bidir_pad_ie_o(default_pad_ie),
        .bidir_pad_pu_o(default_pad_pu),
        .bidir_pad_pd_o(default_pad_pd),
        .boot_done_o(unused_default_boot_done),
        .boot_error_o(unused_default_boot_error),
        .boot_error_code_o(unused_default_boot_error_code)
    );

    assign lab_usb_configured_o = u_lab_usb_soc.usb_configured;
    assign default_usb_configured_o = u_default_usb_soc.usb_configured;
    assign usb_dp_pullup_o = lab_pad_o[8];
    assign host_uart_tx_o = lab_pad_o[0];
endmodule

`default_nettype wire

// Directed pad-map and bidirectional enable check; not a peripheral test.
`timescale 1ns/1ps
`default_nettype none
module tb_soc_pad_adapter;
    logic [11:0] input_in = 0;
    wire [11:0] input_pu, input_pd;
    logic [39:0] bidir_in = 0;
    wire [39:0] bidir_out, bidir_oe, bidir_ie, bidir_cs, bidir_sl, bidir_pu, bidir_pd;
    wire [2:0] uart_rx;
    logic [2:0] uart_tx = 0, uart_tx_enable = 0;
    wire spi_miso;
    logic spi_sclk = 0, spi_mosi = 0;
    logic [1:0] spi_cs_n = 0;
    logic spi_enable = 0;
    wire host_scl_in, host_sda_in, recovery_scl, recovery_sda;
    logic host_scl_low = 0, host_sda_low = 0, host_enable = 0, recovery_sda_low = 0;
    wire [3:0] qspi_dq_in;
    logic [3:0] qspi_dq_out = 0, qspi_dq_enable = 0;
    logic qspi_sclk = 0, qspi_sclk_enable = 0;
    logic [1:0] qspi_cs_n = 0, qspi_cs_enable = 0;
    logic [8:0] actuator_out = 0, actuator_enable = 0;
    wire [2:0] gpio_in;
    logic [2:0] gpio_out = 0, gpio_enable = 0;
    wire [3:0] timer_in;
    logic [3:0] timer_out = 0, timer_enable = 0;
    wire usb_vbus, usb_dp_rx, usb_dn_rx;
    logic usb_dp_tx = 0, usb_dn_tx = 0, usb_tx_enable = 0, usb_pullup = 0;
    wire imu_drdy, aon_clock, usb_clock;
    wire warm_reset_n, main_core_reset_n, main_service_reset_n;
    wire aon_service_reset_n, usb_service_reset_n;
    logic [39:0] expected;
    soc_pad_adapter dut (.*);

    initial begin
        #1;
        if (bidir_oe !== 40'h0800000000) $fatal(1, "reset OEs %h", bidir_oe);
        if (bidir_out !== 0 || input_pu !== 0 || input_pd !== 0 ||
            bidir_cs !== 0 || bidir_sl !== 0 || bidir_pu !== 0 || bidir_pd !== 0)
            $fatal(1, "unsafe default output or pad control");
        expected = 0; expected[13:7] = 7'h7f;
        expected[34:26] = 9'h1ff; expected[37:36] = 2'b11;
        if (bidir_ie !== expected) $fatal(1, "input enable %h expected %h", bidir_ie, expected);

        uart_tx = '1; uart_tx_enable = '1; spi_sclk = 1; spi_mosi = 1;
        spi_cs_n = '1; spi_enable = 1;
        host_scl_low = 1; host_sda_low = 1; host_enable = 1; recovery_sda_low = 1;
        qspi_dq_out = '1; qspi_dq_enable = '1; qspi_sclk = 1; qspi_sclk_enable = 1;
        qspi_cs_n = '1; qspi_cs_enable = '1;
        actuator_out = '1; actuator_enable = '1; gpio_out = '1; gpio_enable = '1;
        timer_out = '1; timer_enable = '1; usb_dp_tx = 1; usb_dn_tx = 1;
        usb_tx_enable = 1; usb_pullup = 1;
        #1;
        expected = 0; expected[6:0] = 7'h7f; expected[35:10] = {26{1'b1}};
        if (bidir_out !== expected) $fatal(1, "output map %h expected %h", bidir_out, expected);
        expected = 0; expected[35:0] = {36{1'b1}};
        if (bidir_oe !== expected) $fatal(1, "output enables %h expected %h", bidir_oe, expected);
        if (bidir_ie[34:33] !== 2'b00)
            $fatal(1, "USB pad receivers must be off while the SIE transmits (IE=%b)", bidir_ie[34:33]);
        usb_dp_tx = 1; usb_dn_tx = 0; bidir_in[34:33] = 2'b00; #1;
        if ({usb_dn_rx, usb_dp_rx} !== 2'b01)
            $fatal(1, "SIE must see its own TX levels (not the disabled pad receivers) while transmitting");
        usb_dn_tx = 1; #1; bidir_in = 0;
        host_enable = 0; qspi_dq_enable = 4'b0101; usb_tx_enable = 0;
        #1;
        if (bidir_ie[34:33] !== 2'b11)
            $fatal(1, "USB pad receivers must be on after turnaround (IE=%b)", bidir_ie[34:33]);
        if (bidir_oe[8:7] !== 0 || bidir_oe[9] !== 1 ||
            bidir_out[9:7] !== 0 || bidir_oe[13:10] !== 4'b0101 ||
            bidir_oe[34:33] !== 0 || bidir_oe[37:36] !== 0)
            $fatal(1, "open-drain or turnaround enable failure");

        // Walk each input independently, checking ordering and no crosstalk.
        for (int n = 0; n < 12; n++) begin
            input_in = 12'b1 << n; #1;
            if ({main_service_reset_n, main_core_reset_n, warm_reset_n,
                 usb_clock, aon_clock, usb_vbus, imu_drdy, recovery_scl,
                 spi_miso, uart_rx} !== input_in) $fatal(1, "input-only mapping bit %0d", n);
        end
        for (int n = 0; n < 40; n++) begin
            bidir_in = 40'b1 << n; #1;
            if ({usb_service_reset_n, aon_service_reset_n, usb_dn_rx, usb_dp_rx,
                 timer_in, gpio_in, qspi_dq_in, recovery_sda, host_sda_in, host_scl_in} !==
                {bidir_in[37:36], bidir_in[34:33], bidir_in[32:29], bidir_in[28:26],
                 bidir_in[13:10], bidir_in[9:7]})
                $fatal(1, "bidirectional input mapping bit %0d", n);
        end
        $display("PASS dedicated pad mapping, open-drain, RX, enables and turnaround");
        $finish;
    end
endmodule
`default_nettype wire

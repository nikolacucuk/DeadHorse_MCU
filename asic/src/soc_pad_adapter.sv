// Dedicated Deadhorse native-peripheral to physical pad adapter.
//
// input pads -> UART/SPI/recovery/USB inputs, clocks and reset controls
// bidir pads <-> I2C, QSPI, GPIO, timer and USB; other outputs are dedicated
//
// Reset/clock sideband: input[7:8] -> AON/USB clocks; input[9:11] ->
// warm/main-core/main-service reset; bidir[36:37] -> AON/USB service reset.
// Output and input enables are active high. I2C drives only zero or releases;
// pad pulls, drive-strength selection and slew controls remain disabled.
// This adapter is not a SoC and supplies no peripheral or clock/reset logic.
`default_nettype none

module soc_pad_adapter (
    input wire [11:0] input_in,
    output wire [11:0] input_pu, input_pd,
    input wire [39:0] bidir_in,
    output logic [39:0] bidir_out, bidir_oe, bidir_ie,
    output wire [39:0] bidir_cs, bidir_sl, bidir_pu, bidir_pd,

    output wire [2:0] uart_rx,
    input wire [2:0] uart_tx, uart_tx_enable,
    output wire spi_miso,
    input wire spi_sclk, spi_mosi, input wire [1:0] spi_cs_n,
    input wire spi_enable,
    output wire host_scl_in, host_sda_in, recovery_scl, recovery_sda,
    input wire host_scl_low, host_sda_low, host_enable, recovery_sda_low,
    output wire [3:0] qspi_dq_in,
    input wire [3:0] qspi_dq_out, qspi_dq_enable,
    input wire qspi_sclk, qspi_sclk_enable,
    input wire [1:0] qspi_cs_n, qspi_cs_enable,
    input wire [8:0] actuator_out, actuator_enable,
    output wire [2:0] gpio_in,
    input wire [2:0] gpio_out, gpio_enable,
    output wire [3:0] timer_in,
    input wire [3:0] timer_out, timer_enable,
    output wire usb_vbus, usb_dp_rx, usb_dn_rx,
    input wire usb_dp_tx, usb_dn_tx, usb_tx_enable, usb_pullup,
    output wire imu_drdy, aon_clock, usb_clock,
    output wire warm_reset_n, main_core_reset_n, main_service_reset_n,
    output wire aon_service_reset_n, usb_service_reset_n
);
    // Input-only pads and native receive signals.
    assign uart_rx = input_in[2:0];
    assign spi_miso = input_in[3];
    assign recovery_scl = input_in[4];
    assign imu_drdy = input_in[5];
    assign usb_vbus = input_in[6];
    assign aon_clock = input_in[7];
    assign usb_clock = input_in[8];
    assign warm_reset_n = input_in[9];
    assign main_core_reset_n = input_in[10];
    assign main_service_reset_n = input_in[11];
    assign host_scl_in = bidir_in[7];
    assign host_sda_in = bidir_in[8];
    assign recovery_sda = bidir_in[9];
    assign qspi_dq_in = bidir_in[13:10];
    assign gpio_in = bidir_in[28:26];
    assign timer_in = bidir_in[32:29];
    // While the SIE transmits the pad receivers are off (IE low, Y = 0). The SIE still samples
    // D+/D- for bus-reset (SE0) detection, so it sees its own transmit levels, exactly as in
    // the verification benches, instead of a false SE0 from the disabled receivers.
    assign usb_dp_rx = usb_tx_enable ? usb_dp_tx : bidir_in[33];
    assign usb_dn_rx = usb_tx_enable ? usb_dn_tx : bidir_in[34];
    assign aon_service_reset_n = bidir_in[36];
    assign usb_service_reset_n = bidir_in[37];

    // No implicit electrical pull/strength/slew configuration is selected.
    assign input_pu = '0;
    assign input_pd = '0;
    assign bidir_cs = '0;
    assign bidir_sl = '0;
    assign bidir_pu = '0;
    assign bidir_pd = '0;

    // Individual output enables preserve native reset and bus-turnaround rules.
    always_comb begin
        bidir_out = '0;
        bidir_oe = '0;
        bidir_ie = '0;
        bidir_out[2:0] = uart_tx;
        bidir_oe[2:0] = uart_tx_enable;
        bidir_out[3] = spi_sclk;
        bidir_out[4] = spi_mosi;
        bidir_out[6:5] = spi_cs_n;
        bidir_oe[6:3] = {4{spi_enable}};
        bidir_oe[7] = host_enable && host_scl_low;
        bidir_oe[8] = host_enable && host_sda_low;
        bidir_oe[9] = recovery_sda_low;
        bidir_ie[9:7] = 3'b111;
        bidir_out[13:10] = qspi_dq_out;
        bidir_oe[13:10] = qspi_dq_enable;
        bidir_ie[13:10] = 4'hf;
        bidir_out[14] = qspi_sclk;
        bidir_oe[14] = qspi_sclk_enable;
        bidir_out[16:15] = qspi_cs_n;
        bidir_oe[16:15] = qspi_cs_enable;
        bidir_out[25:17] = actuator_out;
        bidir_oe[25:17] = actuator_enable;
        bidir_out[28:26] = gpio_out;
        bidir_oe[28:26] = gpio_enable;
        bidir_ie[28:26] = 3'b111;
        bidir_out[32:29] = timer_out;
        bidir_oe[32:29] = timer_enable;
        bidir_ie[32:29] = 4'hf;
        bidir_out[33] = usb_dp_tx;
        bidir_out[34] = usb_dn_tx;
        bidir_oe[34:33] = {2{usb_tx_enable}};
        // The SIE disables its receiver while transmitting, so the pad receiver is off
        // then. This also matches the pad Liberty: the A->PAD and OE->PAD arcs of
        // gf180mcu_fd_io__bi_24t are characterized only with IE low, so a constant IE
        // would leave the transmit endpoints untimed.
        bidir_ie[34:33] = {2{~usb_tx_enable}};
        bidir_out[35] = usb_pullup;
        bidir_oe[35] = 1'b1;
        bidir_ie[37:36] = 2'b11;
        // [38:39] remain inactive spares.
    end
endmodule
`default_nettype wire

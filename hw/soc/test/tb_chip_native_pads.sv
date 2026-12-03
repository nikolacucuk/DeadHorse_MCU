// Real chip_core + real Ibex software, serial-flash and native peripheral pads.
// UART loopback, independent SPI peer, GPIO, PWM, timer and I2C pads.
// USB uses an independent full-speed digital host peer.
// Native boot -> software pin transactions -> independent pad/DMEM oracles;
// then reset each service cohort and check isolation/release at the pins.
// The USB peer is digital protocol stimulus, not analog/electrical signoff.
`timescale 1ns/1ps
`default_nettype none
module tb_chip_native_pads;
    logic clk=0, aon=0, usb=0, reset_n=1;
    always #62.5 clk=~clk;
    always #1000 aon=~aon;
    always #10.4165 usb=~usb;
    logic [11:0] inputs;
    logic [39:0] bidir_in;
    wire [39:0] bidir_out, bidir_oe;
    tri [1:0] analog;
    logic flash_miso=1, spi_miso=1;
    logic recovery_scl=1, recovery_host_low=0;
    logic host_peer_low=0;
    logic warm_n=1, main_core_n=1, main_service_n=1, aon_service_n=1;
    wire usb_drive, usb_dp, usb_dn, usb_vbus, usb_reset_n, usb_done;
    logic [2:0] gpio_input=3;
    logic [3:0] timer_input=4'b1010;
    logic [7:0] image [0:65535];
    string image_path;
    int file_handle, bytes_read, flash_bits=0, spi_bits=0;
    int spi_transactions=0;
    int qspi_frames=0, qspi_bits=0;
    bit qspi_armed=0, qspi_active=0, qspi0_rx=0, qspi1_rx=0;
    logic [7:0] qspi_opcode=0;
    logic [15:0] qspi_tx=0, qspi_reply=0;
    logic [3:0] qspi_peer_dq=4'hf;
    logic [7:0] opcode=0, spi_tx=0, spi_reply=0;
    logic [23:0] flash_address=0;
    logic [8:0] pwm_high=0, pwm_low=0;
    logic [3:0] timer_high=0;
    logic [31:0] capture_before=0, capture_after=0;
    logic [31:0] captured [0:3];
    logic [3:0] capture_seen=0;
    bit capture_triggered=0;
    bit gpio_a=0, gpio_b=0, uart0=0, uart1=0, uart2=0, spi0=0, spi1=0, finished=0;
    bit i2c_scl_low=0, i2c_sda_low=0;
    bit host_active=0, host_done=0, host_ack_seen=0, host_rx_seen=0;
    int host_bits=0;
    logic [7:0] host_tx=0;
    bit recovery_done=0;
    logic [31:0] pwm_running=0, pwm_events=0, pwm_period=0, pwm_high_setting=0;
    wire flash_cs = !bidir_oe[15] || bidir_out[15];
    wire flash_cs1 = !bidir_oe[16] || bidir_out[16];
    wire spi_cs0 = !bidir_oe[5] || bidir_out[5];
    wire spi_cs1 = !bidir_oe[6] || bidir_out[6];
    wire host_scl = !bidir_oe[7];
    wire host_sda = !(bidir_oe[8] || host_peer_low);
    always_comb begin
        inputs='1;
        inputs[2:0]=bidir_out[2:0] | ~bidir_oe[2:0];
        inputs[3]=spi_miso;
        inputs[4]=recovery_scl;
        inputs[6]=usb_vbus; inputs[7]=aon; inputs[8]=usb;
        inputs[9]=warm_n; inputs[10]=main_core_n; inputs[11]=main_service_n;
        bidir_in='1;
        bidir_in[7]=!bidir_oe[7];
        bidir_in[8]=host_sda;
        bidir_in[9]=!(recovery_host_low || bidir_oe[9]);
        bidir_in[11]=flash_miso;
        if (qspi_active && qspi_frames%2==1)
            bidir_in[13:10]=qspi_peer_dq;
        bidir_in[28:26]=gpio_input;
        bidir_in[32:29]=timer_input;
        bidir_in[33]=bidir_oe[33] ? bidir_out[33] : (usb_drive ? usb_dp : bidir_out[35]);
        bidir_in[34]=bidir_oe[34] ? bidir_out[34] : (usb_drive ? usb_dn : 1'b0);
        bidir_in[37]=usb_reset_n;
        bidir_in[36]=aon_service_n;
    end
    chip_core dut (
        .clk, .rst_n(reset_n), .input_in(inputs), .input_pu(), .input_pd(),
        .bidir_in, .bidir_out, .bidir_oe, .bidir_cs(), .bidir_sl(),
        .bidir_ie(), .bidir_pu(), .bidir_pd(), .analog
    );
    usb_pad_peer usb_host (
        .clk(usb), .reset_n, .dp_out(bidir_out[33]), .dn_out(bidir_out[34]),
        .tx_enable(bidir_oe[33]), .pullup_en(bidir_out[35]), .host_drive(usb_drive),
        .host_dp(usb_dp), .host_dn(usb_dn), .vbus(usb_vbus),
        .usb_service_reset_n(usb_reset_n), .done(usb_done)
    );
    always @(negedge flash_cs) begin
        flash_bits=0; opcode=0; flash_address=0; flash_miso=1;
    end
    always @(posedge bidir_out[14]) if (!flash_cs) begin
        if (flash_bits<8) opcode={opcode[6:0],bidir_out[10]};
        else if (opcode==8'h03 && flash_bits<32) flash_address={flash_address[22:0],bidir_out[10]};
        flash_bits=flash_bits+1;
    end
    always @(negedge bidir_out[14]) if (!flash_cs) begin : flash_read
        integer addr;
        if (opcode==8'h05 && flash_bits>=8) flash_miso=0;
        else if (opcode==8'h03 && flash_bits>=32) begin
            addr=flash_address+((flash_bits-32)/8);
            flash_miso=(addr>=24'h010000 && addr<24'h020000) ?
                image[addr-24'h010000][7-((flash_bits-32)%8)] : 1'b1;
        end
    end
        // Independent quad peer observes all four output enables and payload
        // nibbles, then drives distinct data on all four released input lanes.
        always @(negedge flash_cs or negedge flash_cs1) if (qspi_armed) begin
            if ((!flash_cs && !flash_cs1) ||
                (qspi_frames<2 && flash_cs) || (qspi_frames>=2 && flash_cs1))
                $fatal(1,"QSPI wrong or simultaneous select, frame %0d",qspi_frames);
            qspi_active=1; qspi_bits=0; qspi_opcode=0; qspi_tx=0;
            qspi_reply=qspi_frames==1 ? 16'hbeef : 16'hc36a;
            qspi_peer_dq=4'hf;
        end
        always @(posedge bidir_out[14]) if (qspi_active) begin
            if (qspi_bits<8) begin
                if (bidir_oe[13:10]!=4'hd) $fatal(1,"QSPI serial direction");
                qspi_opcode={qspi_opcode[6:0],bidir_out[10]};
            end else if (qspi_bits<12) begin
                if (qspi_frames%2==0) begin
                    if (bidir_oe[13:10]!=4'hf) $fatal(1,"QSPI quad TX direction");
                    qspi_tx={qspi_tx[11:0],bidir_out[13:10]};
                end else if (bidir_oe[13:10]!=0) $fatal(1,"QSPI quad RX direction");
            end else $fatal(1,"QSPI extra symbol");
            qspi_bits=qspi_bits+1;
        end
        always @(negedge bidir_out[14]) if (qspi_active && qspi_frames%2==1 &&
                                             qspi_bits>=8 && qspi_bits<12)
            qspi_peer_dq=(qspi_reply >> (4*(11-qspi_bits))) & 4'hf;
        always @(posedge flash_cs or posedge flash_cs1) if (qspi_active) begin
            if (qspi_bits!=12 || qspi_opcode!=(qspi_frames%2 ? 8'h6b : 8'h32) ||
                (qspi_frames==0 && qspi_tx!=16'h1234) ||
                (qspi_frames==2 && qspi_tx!=16'h69a5))
                $fatal(1,"QSPI frame=%0d bits=%0d opcode=%h data=%h",
                    qspi_frames,qspi_bits,qspi_opcode,qspi_tx);
            qspi_active=0; qspi_frames=qspi_frames+1;
        end
    // Independent SPI peripheral supplies different RX bytes for each CS.
    always @(negedge spi_cs0 or negedge spi_cs1) begin
        if (!spi_cs0 && !spi_cs1) $fatal(1,"SPI selected both slaves");
        spi_reply=!spi_cs0 ? 8'h3c : 8'ha5;
        spi_bits=0; spi_tx=0; spi_miso=spi_reply[7];
    end
    always @(posedge bidir_out[3]) if (!spi_cs0 || !spi_cs1) begin
        spi_tx={spi_tx[6:0],bidir_out[4]};
        spi_bits=spi_bits+1;
    end
    always @(negedge bidir_out[3]) if (!spi_cs0 || !spi_cs1)
        if (spi_bits<8) spi_miso=spi_reply[7-spi_bits];
    always @(posedge spi_cs0 or posedge spi_cs1) begin
        if (spi_bits==8) begin
            if (spi_transactions==0 && spi_tx!=8'h96) $fatal(1,"SPI CS0 TX %h",spi_tx);
            if (spi_transactions==1 && spi_tx!=8'h69) $fatal(1,"SPI CS1 TX %h",spi_tx);
            spi_transactions=spi_transactions+1;
        end
    end
    // Independent target ACKs the transmitted byte and returns 0xc9.
    // The DUT must release SDA for the received final-byte NACK.
    always @(negedge host_sda)
        if (host_scl && !host_active && !host_done) begin
            host_active=1; host_bits=0; host_tx=0;
        end
    always @(posedge host_scl) if (host_active && host_bits<18) begin
        host_bits=host_bits+1;
        if (host_bits<=8) host_tx={host_tx[6:0],host_sda};
        if (host_bits==9 && host_sda) $fatal(1,"host target ACK missing");
        if (host_bits==18 && !host_sda) $fatal(1,"host final NACK missing");
    end
    always @(negedge host_scl) if (host_active) begin
        if (host_bits==8) host_peer_low=1;
        else if (host_bits>=9 && host_bits<17)
            host_peer_low=!((8'hc9 >> (16-host_bits)) & 1);
        else if (host_bits>=17) host_peer_low=0;
    end
    always @(posedge host_sda) if (host_scl && host_active && host_bits==18) begin
        if (host_tx!=8'ha6) $fatal(1,"I2C host TX was %h",host_tx);
        host_active=0; host_done=1;
    end
    always @(posedge clk) begin
        pwm_high=pwm_high | (bidir_oe[25:17] & bidir_out[25:17]);
        pwm_low=pwm_low | (bidir_oe[25:17] & ~bidir_out[25:17]);
        timer_high=timer_high | (bidir_oe[32:29] & bidir_out[32:29]);
        if ((bidir_oe[7] && bidir_out[7]) || (bidir_oe[8] && bidir_out[8]))
            $fatal(1,"I2C host drove high");
        if (bidir_oe[7]) i2c_scl_low=1;
        if (bidir_oe[8]) i2c_sda_low=1;
        if (dut.u_soc.boot_done_o && dut.u_soc.u_ibex_platform.d_req && dut.u_soc.u_ibex_platform.d_gnt &&
            dut.u_soc.u_ibex_platform.d_we) begin
            case (dut.u_soc.u_ibex_platform.d_addr)
                32'h20004000: begin
                    if (dut.u_soc.u_ibex_platform.d_wdata!=3) $fatal(1,"GPIO input A");
                    gpio_a=1; gpio_input=6;
                end
                32'h2000400c: begin
                    if (dut.u_soc.u_ibex_platform.d_wdata!=6) $fatal(1,"GPIO input B");
                    gpio_b=1;
                end
                32'h20004010: uart0=dut.u_soc.u_ibex_platform.d_wdata==8'h51;
                32'h20004014: uart1=dut.u_soc.u_ibex_platform.d_wdata==8'h52;
                32'h20004018: uart2=dut.u_soc.u_ibex_platform.d_wdata==8'h53;
                32'h20004004: spi0=dut.u_soc.u_ibex_platform.d_wdata==8'h3c;
                32'h20004008: spi1=dut.u_soc.u_ibex_platform.d_wdata==8'ha5;
                32'h20004020: pwm_running=dut.u_soc.u_ibex_platform.d_wdata;
                32'h20004024: pwm_events=dut.u_soc.u_ibex_platform.d_wdata;
                32'h20004028: pwm_period=dut.u_soc.u_ibex_platform.d_wdata;
                32'h2000402c: pwm_high_setting=dut.u_soc.u_ibex_platform.d_wdata;
                32'h20004030: host_ack_seen=dut.u_soc.u_ibex_platform.d_wdata[3];
                32'h20004034: host_rx_seen=dut.u_soc.u_ibex_platform.d_wdata==8'hc9;
                32'h20004038: qspi_armed=dut.u_soc.u_ibex_platform.d_wdata==32'h51535049;
                32'h20004040: qspi0_rx=dut.u_soc.u_ibex_platform.d_wdata==16'hbeef;
                32'h20004044: qspi1_rx=dut.u_soc.u_ibex_platform.d_wdata==16'hc36a;
                32'h20004060: capture_before=dut.u_soc.u_ibex_platform.d_wdata;
                32'h20004064: capture_after=dut.u_soc.u_ibex_platform.d_wdata;
                32'h2000404c: begin
                    if (dut.u_soc.u_ibex_platform.d_wdata!=32'h43415054 ||
                        bidir_oe[32:29]!=0)
                        $fatal(1,"capture marker or pad direction");
                    capture_triggered=1;
                    timer_input=4'b0101;
                end
                32'h20004050,32'h20004054,32'h20004058,32'h2000405c: begin
                    captured[(dut.u_soc.u_ibex_platform.d_addr-32'h20004050)>>2] =
                        dut.u_soc.u_ibex_platform.d_wdata;
                    capture_seen[(dut.u_soc.u_ibex_platform.d_addr-32'h20004050)>>2] = 1;
                end
                32'h2000403c: finished=dut.u_soc.u_ibex_platform.d_wdata==32'h600dface;
                default: begin end
            endcase
        end
    end
    // Independent recovery programmer reads the documented device ABI.
    // Five AON edges per phase exceed the endpoint's eight-edge bit minimum.
    task automatic recovery_drive(input bit scl_high, input bit host_low);
        recovery_scl=scl_high;
        recovery_host_low=host_low;
        repeat (5) @(negedge aon);
    endtask
    task automatic recovery_start;
        recovery_drive(1,0); recovery_drive(1,1); recovery_drive(0,1);
    endtask
    task automatic recovery_stop;
        recovery_drive(0,1); recovery_drive(1,1); recovery_drive(1,0);
    endtask
    task automatic recovery_bit(input bit low);
        recovery_drive(0,low); recovery_drive(1,low); recovery_drive(0,low);
    endtask
    task automatic recovery_send(input logic [7:0] value);
        for (int i=7;i>=0;i--) recovery_bit(!value[i]);
        recovery_drive(0,0); recovery_drive(1,0);
        if (bidir_in[9]) $fatal(1,"recovery I2C NACK byte %h",value);
        recovery_drive(0,0);
    endtask
    task automatic recovery_read(output logic [7:0] value, input bit last);
        value=0;
        for (int i=0;i<8;i++) begin
            recovery_drive(0,0); recovery_drive(1,0);
            value={value[6:0],bidir_in[9]};
            recovery_drive(0,0);
        end
        recovery_bit(!last);
        recovery_drive(0,0);
    endtask
    initial begin : recovery_programmer
        logic [7:0] b0,b1,b2,b3;
        wait (dut.u_soc.boot_done_o);
        recovery_start();
        recovery_send(8'h6a); // write address
        recovery_send(0); recovery_send(0); recovery_send(0); recovery_send(0);
        recovery_start();
        recovery_send(8'h6b); // read address
        recovery_read(b0,0); recovery_read(b1,0);
        recovery_read(b2,0); recovery_read(b3,1);
        recovery_stop();
        if ({b3,b2,b1,b0} !== 32'h00010000)
            $fatal(1,"recovery ABI over pads was %h",{b3,b2,b1,b0});
        recovery_done=1;
    end
    always @(posedge aon)
        if (bidir_oe[9] && bidir_out[9]) $fatal(1,"recovery I2C drove high");
    initial begin
        for (int n=0;n<65536;n++) image[n]=8'hff;
        if (!$value$plusargs("IMAGE=%s",image_path)) $fatal(1,"missing IMAGE");
        file_handle=$fopen(image_path,"rb");
        if (!file_handle) $fatal(1,"missing image file");
        bytes_read=$fread(image,file_handle); $fclose(file_handle);
        if (bytes_read<64) $fatal(1,"bad image");
`ifdef VERILATOR
        force dut.u_soc.u_ibex_platform.core_reset_n=1;
`endif
        #1 reset_n=0;
`ifdef VERILATOR
        release dut.u_soc.u_ibex_platform.core_reset_n;
        force dut.u_soc.u_ibex_platform.u_platform.u_retained.u_retained.lane0.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_retained.u_retained.lane1.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_retained.u_retained.lane2.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_retained.u_retained.lane3.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank0.lane0.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank1.lane0.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank2.lane0.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank3.lane0.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank0.lane1.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank1.lane1.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank2.lane1.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank3.lane1.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank0.lane2.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank1.lane2.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank2.lane2.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank3.lane2.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank0.lane3.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank1.lane3.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank2.lane3.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank3.lane3.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank0.lane0.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank1.lane0.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank2.lane0.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank3.lane0.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank0.lane1.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank1.lane1.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank2.lane1.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank3.lane1.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank0.lane2.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank1.lane2.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank2.lane2.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank3.lane2.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank0.lane3.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank1.lane3.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank2.lane3.CEN=0;
        force dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank3.lane3.CEN=0;
        #1;
        release dut.u_soc.u_ibex_platform.u_platform.u_retained.u_retained.lane0.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_retained.u_retained.lane1.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_retained.u_retained.lane2.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_retained.u_retained.lane3.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank0.lane0.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank1.lane0.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank2.lane0.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank3.lane0.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank0.lane1.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank1.lane1.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank2.lane1.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank3.lane1.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank0.lane2.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank1.lane2.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank2.lane2.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank3.lane2.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank0.lane3.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank1.lane3.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank2.lane3.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_imem.bank3.lane3.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank0.lane0.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank1.lane0.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank2.lane0.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank3.lane0.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank0.lane1.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank1.lane1.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank2.lane1.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank3.lane1.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank0.lane2.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank1.lane2.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank2.lane2.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank3.lane2.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank0.lane3.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank1.lane3.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank2.lane3.CEN;
        release dut.u_soc.u_ibex_platform.u_platform.u_memory.u_dmem.bank3.lane3.CEN;
`endif
        repeat (8) @(negedge clk); reset_n=1;
        begin : wait_for_firmware
            // Budget covers the ROM's byte-wise zero-fill of both 16-KiB banks.
            for (int n=0;n<8000000;n++) begin
                @(negedge clk);
                if (dut.u_soc.boot_error_o) $fatal(1,"flash boot failed");
                if (finished && recovery_done && host_done && usb_done && qspi_frames==4 && pwm_high==9'h1ff &&
                    pwm_low==9'h1ff && timer_high==4'hf)
                    disable wait_for_firmware;
            end
        end
        if (!(finished && recovery_done && host_done && usb_done && host_ack_seen && host_rx_seen &&
              qspi_frames==4 && qspi0_rx && qspi1_rx &&
              gpio_a && gpio_b && uart0 && uart1 && uart2 && spi0 && spi1 &&
              spi_transactions==2 && pwm_high==9'h1ff && pwm_low==9'h1ff &&
              timer_high==4'hf && capture_triggered && capture_seen==4'hf &&
              i2c_scl_low && i2c_sda_low &&
              bidir_oe[28:26]==3'b111 && bidir_out[28:26]==3'b101))
            $fatal(1,"pad timeout done=%b usb=%b vbus=%b pullup=%b reset=%b recovery=%b host=%b qspi=%0d/%b%b gpio=%b%b uart=%b%b%b spi=%b%b/%0d pwm=%h/%h run=%h events=%h period=%h high=%h timer=%h i2c=%b%b gpio_oe=%b gpio_out=%b pc=%h",
                finished,usb_done,usb_vbus,bidir_out[35],usb_reset_n,recovery_done,host_done,qspi_frames,qspi0_rx,qspi1_rx,gpio_a,gpio_b,uart0,uart1,uart2,spi0,spi1,spi_transactions,
                pwm_high,pwm_low,pwm_running,pwm_events,pwm_period,pwm_high_setting,timer_high,i2c_scl_low,i2c_sda_low,
                bidir_oe[28:26],bidir_out[28:26],dut.u_soc.u_ibex_platform.u_ibex.rvfi_pc_rdata);
        for (int i=0;i<4;i++) begin
            if (captured[i]<capture_before || captured[i]>capture_after)
                $fatal(1,"timer%0d capture %0d outside %0d..%0d",
                    i,captured[i],capture_before,capture_after);
        end
        // Check real pad-to-domain reset assertion and isolation. These checks
        // do not claim warm/AON reboot: the locked loader invalidates metadata.
        if (!dut.u_soc.u_ibex_platform.core_reset_n) $fatal(1,"core unexpectedly held");
        main_core_n=0; repeat (8) @(negedge clk);
        if (dut.u_soc.u_ibex_platform.core_reset_n ||
            !dut.u_soc.u_ibex_platform.u_platform.main_service_up)
            $fatal(1,"main-core pad reset isolation");
        main_core_n=1; repeat (8) @(negedge clk);
        main_service_n=0; repeat (8) @(negedge clk);
        if (dut.u_soc.u_ibex_platform.u_platform.main_service_up ||
            !dut.u_soc.u_ibex_platform.u_platform.aon_service_up)
            $fatal(1,"main-service pad reset isolation");
        main_service_n=1; repeat (8) @(negedge clk);
        aon_service_n=0; repeat (5) @(negedge aon);
        if (dut.u_soc.u_ibex_platform.u_platform.aon_service_up ||
            !dut.u_soc.u_ibex_platform.u_platform.main_service_up)
            $fatal(1,"AON-service pad reset isolation");
        aon_service_n=1; repeat (5) @(negedge aon);
        if (!dut.u_soc.u_ibex_platform.u_platform.aon_service_up)
            $fatal(1,"AON-service pad reset release");
        warm_n=0; repeat (5) @(negedge aon);
        if (dut.u_soc.u_ibex_platform.u_platform.aon_service_up ||
            dut.u_soc.u_ibex_platform.u_platform.main_service_up)
            $fatal(1,"warm pad reset assertion");
        warm_n=1; repeat (5) @(negedge aon);
        reset_n=0; repeat (5) @(negedge aon);
        if (dut.u_soc.u_ibex_platform.u_platform.aon_service_up ||
            dut.u_soc.u_ibex_platform.u_platform.main_service_up)
            $fatal(1,"cold pad reset assertion");
        $display("PASS chip_core UART0..2 RX/TX, SPI/QSPI CS0/1 RX/TX, GPIO, PWM, compare and four bounded pad captures, I2C, USB SETUP/ACK/VBUS, six pad reset assertions");
        $finish;
    end
endmodule
`default_nettype wire

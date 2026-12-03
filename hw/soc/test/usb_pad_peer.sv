// Digital USB full-speed host for the real chip-core pad fixture.
// Generates a SETUP transaction and checks the returned ACK packet at pins.
// Bus reset -> SETUP token/data + CRC -> ACK turnaround -> VBUS/service-reset
// release checks. This peer validates digital signaling only, not PHY margins.
`timescale 1ns/1ps
`default_nettype none
module usb_pad_peer (
    input wire clk, reset_n,
    input wire dp_out, dn_out, tx_enable, pullup_en,
    output logic host_drive=0, host_dp=1, host_dn=0, vbus=0,
    output logic usb_service_reset_n=1,
    output logic done=0
);
    logic line_j;
    integer ones;
    logic [7:0] packet_bytes [0:10];

    function automatic [4:0] crc5(input logic [10:0] value);
        logic [4:0] c;
        logic mix;
        c=5'h1f;
        for (int i=0;i<11;i++) begin
            mix=c[0]^value[i];
            c=c>>1;
            if (mix) c=c^5'h14;
        end
        crc5=~c;
    endfunction

    function automatic [15:0] setup_crc;
        logic [15:0] c;
        logic mix;
        c=16'hffff;
        for (int n=1;n<=8;n++)
            for (int i=0;i<8;i++) begin
                mix=c[0]^packet_bytes[n][i];
                c=c>>1;
                if (mix) c=c^16'ha001;
            end
        setup_crc=~c;
    endfunction

    task automatic send_bit(input bit value);
        if (!value) line_j=!line_j;
        host_dp=line_j; host_dn=!line_j;
        repeat (4) @(negedge clk);
    endtask

    task automatic send_packet(input integer count);
        host_drive=1; line_j=1; ones=0;
        repeat (7) send_bit(0);
        send_bit(1);
        for (int n=0;n<count;n++)
            for (int i=0;i<8;i++) begin
                send_bit(packet_bytes[n][i]);
                if (packet_bytes[n][i]) begin
                    ones=ones+1;
                    if (ones==6) begin send_bit(0); ones=0; end
                end else ones=0;
            end
        host_dp=0; host_dn=0; repeat (8) @(negedge clk);
        host_dp=1; host_dn=0; repeat (4) @(negedge clk);
        host_drive=0;
    endtask

    task automatic receive_ack;
        bit previous, decoded;
        logic [7:0] sync, pid;
        integer limit;
        limit=0;
        while (!tx_enable && limit<4000) begin @(negedge clk); limit++; end
        if (!tx_enable) $fatal(1,"USB SETUP response timeout");
        repeat (2) @(negedge clk);
        previous=1; sync=0; pid=0;
        for (int i=0;i<16;i++) begin
            if (!tx_enable || dp_out==dn_out) $fatal(1,"USB invalid ACK wire");
            decoded=(dp_out==previous);
            previous=dp_out;
            if (i<8) sync[i]=decoded; else pid[i-8]=decoded;
            repeat (4) @(negedge clk);
        end
        if (sync!==8'h80 || pid!==8'hd2)
            $fatal(1,"USB ACK mismatch sync=%h pid=%h",sync,pid);
        limit=0;
        while (tx_enable && limit<40) begin @(negedge clk); limit++; end
        if (tx_enable) $fatal(1,"USB turnaround did not release pads");
    endtask

    initial begin : host
        logic [15:0] crc;
        wait (!reset_n); wait (reset_n);
        vbus=1;
        wait (pullup_en);
        $display("USB pad peer: attached");
        // The native PHY asserts pull-up before its 64 us receive-enable
        // guard expires. Do not start the reset while still ST_ATTACHED.
        repeat (4000) @(negedge clk);
        // Force bus reset, then send SETUP endpoint zero at address zero.
        host_drive=1; host_dp=0; host_dn=0;
        repeat (1000) @(negedge clk);
        host_drive=0; repeat (400) @(negedge clk);
        packet_bytes[0]=8'h2d;
        packet_bytes[1]=0;
        packet_bytes[2]={crc5(0),3'b000};
        send_packet(3);
        repeat (8) @(negedge clk);
        packet_bytes[0]=8'hc3;
        packet_bytes[1]=0; packet_bytes[2]=5;
        packet_bytes[3]=1; packet_bytes[4]=0;
        packet_bytes[5]=0; packet_bytes[6]=0;
        packet_bytes[7]=0; packet_bytes[8]=0;
        crc=setup_crc();
        packet_bytes[9]=crc[7:0]; packet_bytes[10]=crc[15:8];
        send_packet(11);
        receive_ack();
        $display("USB pad peer: SETUP ACK received");
        vbus=0;
        repeat (12) @(negedge clk);
        if (tx_enable || pullup_en) $fatal(1,"USB VBUS loss did not release pads");
        vbus=1;
        wait (pullup_en);
        usb_service_reset_n=0;
        repeat (12) @(negedge clk);
        if (tx_enable || pullup_en) $fatal(1,"USB service reset did not release pads");
        usb_service_reset_n=1;
        repeat (40) @(negedge clk);
        if (pullup_en) $fatal(1,"USB service reset retained application enable");
        done=1;
    end
endmodule
`default_nettype wire

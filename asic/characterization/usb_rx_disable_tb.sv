`timescale 1ps/1ps

// Isolated native USB receiver characterization, not an electrical model.
// Two attached receivers share clock/reset/disable; only the SE0 input differs.
module usb_rx_disable_tb;
  localparam integer BIT_SAMPLES = 4;
  // SYNC + PID + 64 payload bytes + CRC16 + 3 EOP bit times; no stuffing.
  localparam integer PACKET_BITS = 8 + 8 + 64*8 + 16 + 3;
  localparam integer PACKET_CYCLES = PACKET_BITS * BIT_SAMPLES;
  localparam integer RECOVERY_CYCLES = 256;

  reg clk = 0;
  reg rstn = 0;
  reg [1:0] phase = 0;
  reg dp_forced = 1;
  wire clk_gate = (phase == 0);
  wire [7:0] data_se0, data_j;
  wire valid_se0, err_se0, ready_se0, reset_se0, pu_se0;
  wire valid_j, err_j, ready_j, reset_j, pu_j;
  integer n, attach_cycles, low_reset_cycles, j_reset_cycles, first_reset_cycle;
  integer first_clear_cycle;
  time low_start, low_end, first_reset_time, first_clear_time;

  // 20,833 ps per period approximates the required 48 MHz (20,833.333 ps).
  always begin
    #10416 clk = 1;
    #10417 clk = 0;
  end
  always @(negedge clk) phase <= phase + 1'b1;

  phy_rx #(.BIT_SAMPLES(BIT_SAMPLES)) forced (
    .clk_i(clk), .rstn_i(rstn), .clk_gate_i(clk_gate),
    .rx_en_i(1'b0), .usb_detach_i(1'b0), .dp_rx_i(dp_forced), .dn_rx_i(1'b0),
    .rx_data_o(data_se0), .rx_valid_o(valid_se0), .rx_err_o(err_se0),
    .rx_ready_o(ready_se0), .bus_reset_o(reset_se0), .dp_pu_o(pu_se0)
  );
  phy_rx #(.BIT_SAMPLES(BIT_SAMPLES)) control (
    .clk_i(clk), .rstn_i(rstn), .clk_gate_i(clk_gate),
    .rx_en_i(1'b0), .usb_detach_i(1'b0), .dp_rx_i(1'b1), .dn_rx_i(1'b0),
    .rx_data_o(data_j), .rx_valid_o(valid_j), .rx_err_o(err_j),
    .rx_ready_o(ready_j), .bus_reset_o(reset_j), .dp_pu_o(pu_j)
  );

  // Sample after nonblocking assignments. Reject X as well as a packet event.
  task check_disabled;
    begin
      if ({valid_se0, err_se0, ready_se0, valid_j, err_j, ready_j} !== 6'b0)
        $fatal(1, "packet output active or unknown while rx_en_i=0 at %0t ps", $time);
    end
  endtask

  initial begin
    repeat (8) @(negedge clk);
    #2 rstn = 1;
    attach_cycles = 0;
    // dp_pu alone precedes the internal reset detector's enabled state.
    while ((forced.state_q !== 3'd3 || control.state_q !== 3'd3) &&
           attach_cycles < 850000) begin
      @(posedge clk); #2;
      attach_cycles = attach_cycles + 1;
      check_disabled();
    end
    if (attach_cycles == 850000 || {pu_se0, pu_j} !== 2'b11 ||
        {reset_se0, reset_j} !== 2'b00)
      $fatal(1, "attachment/initial J-line failed at cycle %0d", attach_cycles);
    $display("ATTACHED enabled_cycle=%0d time_ps=%0t", attach_cycles, $time);

    @(negedge clk); #2;
    dp_forced = 0;
    low_start = $time;
    low_reset_cycles = 0;
    j_reset_cycles = 0;
    first_reset_cycle = 0;
    first_reset_time = 0;
    for (n = 1; n <= PACKET_CYCLES; n = n + 1) begin
      @(posedge clk); #2;
      check_disabled();
      if (reset_se0 === 1'b1) begin
        low_reset_cycles = low_reset_cycles + 1;
        if (first_reset_cycle == 0) begin
          first_reset_cycle = n;
          first_reset_time = $time;
        end
      end else if (reset_se0 !== 1'b0) $fatal(1, "unknown forced reset");
      if (reset_j === 1'b1) j_reset_cycles = j_reset_cycles + 1;
      else if (reset_j !== 1'b0) $fatal(1, "unknown control reset");
      if ({pu_se0, pu_j} !== 2'b11) $fatal(1, "unexpected detach");
    end
    @(negedge clk); #2;
    dp_forced = 1;
    low_end = $time;
    $display("SE0 bits=%0d cycles=%0d duration_ps=%0t reset_high_cycles=%0d first_cycle=%0d first_delay_ps=%0t",
             PACKET_BITS, PACKET_CYCLES, low_end-low_start, low_reset_cycles,
             first_reset_cycle, first_reset_time-low_start);
    $display("J_CONTROL cycles=%0d reset_high_cycles=%0d", PACKET_CYCLES, j_reset_cycles);
    if (low_reset_cycles == 0 || j_reset_cycles != 0)
      $fatal(1, "forced-low/control comparison failed");

    first_clear_cycle = 0;
    first_clear_time = 0;
    for (n = 1; n <= RECOVERY_CYCLES; n = n + 1) begin
      @(posedge clk); #2;
      check_disabled();
      if (reset_j !== 1'b0) $fatal(1, "control reset during recovery");
      if (reset_se0 === 1'b0 && first_clear_cycle == 0) begin
        first_clear_cycle = n;
        first_clear_time = $time;
      end else if (reset_se0 !== 1'b0 && reset_se0 !== 1'b1)
        $fatal(1, "unknown reset during recovery");
    end
    $display("RECOVERY cycles=%0d first_clear_cycle=%0d clear_delay_ps=%0t",
             RECOVERY_CYCLES, first_clear_cycle, first_clear_time-low_end);
    if (first_clear_cycle == 0 || reset_se0 !== 1'b0)
      $fatal(1, "forced reset did not clear on J");
    $display("PASS: packet receive disabled; SE0 asserts reset; J control does not");
    $finish;
  end
endmodule

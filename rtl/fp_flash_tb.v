/*
 * Bench top for the flash reader alone: fp_flash, the flash model, and between them a delay of
 * 0 to 3 fast clocks on the way back, standing in for the round trip through the Tiny Tapeout
 * mux.  tb_flash.cpp plays the picture.
 */
`default_nettype none

module fp_flash_tb (
    input  wire        clk,                 // the fast clock
    input  wire        reset_n,
    input  wire [1:0]  delay,               // fast clocks the flash's answer is late by
    input  wire        blank,               // the flash is erased
    input  wire        start,
    input  wire [23:0] address,
    input  wire        take,
    output wire        phase_out,           // 1: the next clock edge is a pixel edge
    output wire        present,
    output wire        valid,
    output wire [3:0]  nibble
);
    reg phase;
    always @(posedge clk)
        phase <= reset_n ? !phase : 1'b0;
    assign phase_out = phase;

    wire       cs_n;
    wire       sck;
    wire [3:0] sd_out;
    wire [3:0] sd_oe;
    wire [3:0] sd_seen;

    reg  [3:0] late_1, late_2, late_3;
    always @(posedge clk) begin
        late_1 <= sd_seen;
        late_2 <= late_1;
        late_3 <= late_2;
    end
    wire [3:0] sd_back = (delay == 2'd0) ? sd_seen : (delay == 2'd1) ? late_1 : (delay == 2'd2) ? late_2 : late_3;

    fp_flash #(.POWERUP_CYCLES(16'd20)) reader (
        .clk     (clk),
        .reset_n (reset_n),
        .phase   (phase),
        .start   (start),
        .address (address),
        .take    (take),
        .present (present),
        .valid   (valid),
        .nibble  (nibble),
        .cs_n    (cs_n),
        .sck     (sck),
        .sd_out  (sd_out),
        .sd_oe   (sd_oe),
        .sd_in   (sd_back)
    );

    flash_model flash (
        .cs_n       (cs_n),
        .sck        (sck),
        .sd_host    (sd_out),
        .sd_host_oe (sd_oe),
        .blank      (blank),
        .sd_seen    (sd_seen)
    );

endmodule

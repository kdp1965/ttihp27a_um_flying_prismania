/*
 * Bench top for the player: the Tiny Tapeout wrapper with a model of the flash on its
 * bidirectional pins, the way the QSPI Pmod sits there, and a delay of 0 to 3 fast clocks on
 * the way back from the flash.  It has the wrapper's own ports, so tb_top.cpp drives it as it
 * drives the wrapper.
 */
`default_nettype none

module fp_player_tb #(
    parameter CYCLE_BITS = 11               // the chip's own: a program's turn is 2 ** CYCLE_BITS frames
) (
    input  wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,               // not used: the flash model is on these pins
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n,
    input  wire [1:0] delay                 // fast clocks the flash's answer is late by
);
    wire [7:0] uio_out;
    wire [7:0] uio_oe;
    wire [3:0] sd_seen;

    reg  [3:0] late_1, late_2, late_3;
    always @(posedge clk) begin
        late_1 <= sd_seen;
        late_2 <= late_1;
        late_3 <= late_2;
    end
    wire [3:0] sd_back = (delay == 2'd0) ? sd_seen : (delay == 2'd1) ? late_1 : (delay == 2'd2) ? late_2 : late_3;

    // A hardened netlist has no parameters left to set: its turn is the chip's own 2,048 frames.
`ifdef FP_GATES
    tt_um_pettit_flying_prisms_fancy chip (
`else
    tt_um_pettit_flying_prisms_fancy #(.CYCLE_BITS(CYCLE_BITS)) chip (
`endif
        .ui_in   (ui_in),
        .uo_out  (uo_out),
        .uio_in  ({2'b11, sd_back[3], sd_back[2], 1'b0, sd_back[1], sd_back[0], 1'b1}),
        .uio_out (uio_out),
        .uio_oe  (uio_oe),
        .ena     (ena),
        .clk     (clk),
        .rst_n   (rst_n)
    );

    flash_model #(.SIZE_BITS(23)) flash (
        .cs_n       (uio_oe[0] ? uio_out[0] : 1'b1),
        .sck        (uio_oe[3] ? uio_out[3] : 1'b0),
        .sd_host    ({uio_out[5], uio_out[4], uio_out[2], uio_out[1]}),
        .sd_host_oe ({uio_oe[5],  uio_oe[4],  uio_oe[2],  uio_oe[1]}),
        .blank      (1'b0),
        .sd_seen    (sd_seen)
    );

    wire _unused = &{uio_in, 1'b0};

endmodule

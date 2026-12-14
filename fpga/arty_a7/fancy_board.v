/*
 * The chip and its frame checker, as both the board and the simulation have them: everything of
 * the FPGA build that runs on the pixel clock and can be simulated as it is.
 *
 * The chip is the Verilog in src/, unchanged.
 */
`default_nettype none

module fancy_board (
    input  wire        clk,                 // 25.175 MHz
    input  wire        rst_n,
    input  wire [7:0]  ui_in,
    output wire [7:0]  uo_out,              // the Tiny VGA Pmod
    output wire        frame_done,          // see frame_check.v
    output wire [15:0] frame_number,
    output wire [15:0] signature,
    output wire [11:0] lines,
    output wire [11:0] shortest_line,
    output wire [11:0] longest_line
);
    wire [7:0] uio_out, uio_oe;

    tt_um_pettit_flying_prisms_fancy chip (
        .ui_in   (ui_in),
        .uo_out  (uo_out),
        .uio_in  (8'd0),
        .uio_out (uio_out),
        .uio_oe  (uio_oe),
        .ena     (1'b1),
        .clk     (clk),
        .rst_n   (rst_n)
    );

    frame_check check (
        .clk           (clk),
        .rst_n         (rst_n),
        .pins          (uo_out),
        .frame_done    (frame_done),
        .frame_number  (frame_number),
        .signature     (signature),
        .lines         (lines),
        .shortest_line (shortest_line),
        .longest_line  (longest_line)
    );

    wire _unused = &{uio_out, uio_oe, 1'b0};

endmodule

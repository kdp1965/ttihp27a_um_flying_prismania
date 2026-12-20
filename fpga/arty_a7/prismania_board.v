/*
 * The chip and its frame checker, as both the board and the simulation have them: everything of
 * the FPGA build that runs on the chip's clock and can be simulated as it is.
 *
 * The chip is the Verilog in src/, unchanged, with one parameter set.  The chip tells its
 * clock's rate from its pins: 25.175 MHz for program 0 alone, 50.35 MHz for anything else.  The
 * board has the one clock, 50.35 MHz, so the chip is built with ALWAYS_FAST: it takes the clock
 * for the fast one and plays program 0 from it too.
 *
 * The checker runs on that clock, twice the pixel clock: it sees every pixel twice, in the
 * simulation as on the board, so the two report the same numbers (and 1,600 clocks to a line).
 */
`default_nettype none

module prismania_board #(
    parameter [23:0] FLASH_BASE = 24'h000000        // where in the flash the chip's image begins
) (
    input  wire        clk,                 // 50.35 MHz
    input  wire        rst_n,
    input  wire [7:0]  ui_in,
    output wire [7:0]  uo_out,              // the Tiny VGA Pmod
    input  wire [7:0]  uio_in,              // the QSPI Pmod
    output wire [7:0]  uio_out,
    output wire [7:0]  uio_oe,
    output wire        frame_done,          // see frame_check.v
    output wire [15:0] frame_number,
    output wire [15:0] signature,
    output wire [11:0] lines,
    output wire [11:0] shortest_line,
    output wire [11:0] longest_line
);
    tt_um_flying_prismania #(.FLASH_BASE(FLASH_BASE), .ALWAYS_FAST(1)) chip (
        .ui_in   (ui_in),
        .uo_out  (uo_out),
        .uio_in  (uio_in),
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

endmodule

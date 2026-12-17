/*
 * For the simulation that says what a good board reports: prismania_board with a model of the QSPI
 * Pmod's flash on its bidirectional pins, the flash's answers one fast clock late.  (How late
 * they really are on the board does not change what is drawn: the chip finds the delay itself,
 * and a program starts with the first whole frame after it has loaded.)
 */
`default_nettype none

module prismania_board_sim (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [7:0]  ui_in,
    output wire [7:0]  uo_out,
    output wire        frame_done,
    output wire [15:0] frame_number,
    output wire [15:0] signature,
    output wire [11:0] lines,
    output wire [11:0] shortest_line,
    output wire [11:0] longest_line
);
    wire [7:0] uio_out;
    wire [7:0] uio_oe;
    wire [3:0] sd_seen;
    reg  [3:0] sd_late;

    always @(posedge clk)
        sd_late <= sd_seen;

    prismania_board board (
        .clk           (clk),
        .rst_n         (rst_n),
        .ui_in         (ui_in),
        .uo_out        (uo_out),
        .uio_in        ({2'b11, sd_late[3], sd_late[2], 1'b0, sd_late[1], sd_late[0], 1'b1}),
        .uio_out       (uio_out),
        .uio_oe        (uio_oe),
        .frame_done    (frame_done),
        .frame_number  (frame_number),
        .signature     (signature),
        .lines         (lines),
        .shortest_line (shortest_line),
        .longest_line  (longest_line)
    );

    flash_model #(.SIZE_BITS(23)) flash (
        .cs_n       (uio_oe[0] ? uio_out[0] : 1'b1),
        .sck        (uio_oe[3] ? uio_out[3] : 1'b0),
        .sd_host    ({uio_out[5], uio_out[4], uio_out[2], uio_out[1]}),
        .sd_host_oe ({uio_oe[5],  uio_oe[4],  uio_oe[2],  uio_oe[1]}),
        .blank      (1'b0),
        .sd_seen    (sd_seen)
    );

endmodule

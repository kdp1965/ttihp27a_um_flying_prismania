/*
 * Measures the VGA signal on the chip's eight output pins, one frame at a time, so a host can
 * tell whether the board is drawing what the simulation draws without looking at the monitor.
 *
 * A frame here runs from one fall of vsync to the next.  When a frame ends, 'frame_done' is
 * high for one clock and these describe it:
 *
 *   frame_number    frames since reset (the first one, which holds picture 0, is number 0)
 *   signature       a 16-bit CRC over the color on the pins at every clock of the frame
 *   lines           falls of hsync in the frame                       (525 when all is well)
 *   shortest_line   the fewest clocks between two falls of hsync      (800)
 *   longest_line    the most                                          (800)
 *
 * The same module runs in the simulation (tb_board.cpp) from the same reset, so the numbers a
 * good board reports are the simulation's, frame for frame.
 */
`default_nettype none

module frame_check (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [7:0]  pins,                // the Tiny VGA Pmod: {hsync, B0, G0, R0, vsync, B1, G1, R1}
    output reg         frame_done,
    output reg  [15:0] frame_number,
    output reg  [15:0] signature,
    output reg  [11:0] lines,
    output reg  [11:0] shortest_line,
    output reg  [11:0] longest_line
);
    // The pins, and the pins one clock earlier to see the sync pulses begin.
    reg  [7:0]  pins_now, pins_before;
    wire [5:0]  color      = {pins_now[0], pins_now[4], pins_now[1], pins_now[5], pins_now[2], pins_now[6]};     // {R1, R0, G1, G0, B1, B0}
    wire        hsync_fall = pins_before[7] && !pins_now[7];
    wire        vsync_fall = pins_before[3] && !pins_now[3];

    // The running values of the frame in progress.
    reg  [15:0] crc;
    reg  [11:0] line_count;
    reg  [11:0] line_clocks;                // clocks since hsync last fell
    reg         line_timed;                 // hsync has fallen once, so line_clocks is a whole line
    reg  [11:0] shortest, longest;
    reg  [15:0] frames;

    wire [11:0] line_period = line_clocks + 12'd1;

    // One step of the CRC (polynomial 0x1021), with the color folded into the low bits.
    wire [15:0] crc_next    = {crc[14:0], crc[15]} ^ (crc[15] ? 16'h1021 : 16'h0000) ^ {10'd0, color};

    always @(posedge clk) begin
        if (!rst_n) begin
            pins_now      <= 8'hFF;
            pins_before   <= 8'hFF;
            crc           <= 16'hFFFF;
            line_count    <= 12'd0;
            line_clocks   <= 12'd0;
            line_timed    <= 1'b0;
            shortest      <= 12'hFFF;
            longest       <= 12'd0;
            frames        <= 16'd0;
            frame_done    <= 1'b0;
            frame_number  <= 16'd0;
            signature     <= 16'd0;
            lines         <= 12'd0;
            shortest_line <= 12'd0;
            longest_line  <= 12'd0;
        end else begin
            pins_now    <= pins;
            pins_before <= pins_now;
            frame_done  <= vsync_fall;

            // The length of each line.  The first fall of hsync after reset only starts the count.
            if (hsync_fall) begin
                line_clocks <= 12'd0;
                line_timed  <= 1'b1;
            end else if (line_clocks != 12'hFFE)
                line_clocks <= line_period;

            if (vsync_fall) begin
                // Hand the finished frame over and start the next.
                frame_number  <= frames;
                signature     <= crc;
                lines         <= line_count;
                shortest_line <= shortest;
                longest_line  <= longest;
                frames        <= frames + 16'd1;
                crc           <= 16'hFFFF;
                line_count    <= 12'd0;
                shortest      <= 12'hFFF;
                longest       <= 12'd0;
            end else begin
                crc <= crc_next;
                if (hsync_fall) begin
                    line_count <= line_count + 12'd1;
                    if (line_timed && line_period < shortest)
                        shortest <= line_period;
                    if (line_timed && line_period > longest)
                        longest  <= line_period;
                end
            end
        end
    end

endmodule

/*
 * A serial receiver, for the one thing the host tells the board: which program to run.
 *
 * 8 data bits, no parity, one stop bit.  'received' is high for one clock when a byte has come
 * in whole, with its stop bit: a break (the line held low, which the host uses for "hands
 * off") has no stop bit and gives nothing.
 */
`default_nettype none

module host_byte #(
    parameter CLOCKS_PER_BIT = 437          // 50.35 MHz / 115200 baud
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       line,                 // already synchronized to clk; idles high
    output reg        received,
    output reg  [7:0] value
);
    reg [9:0] bit_clocks;                   // clocks to the next sample
    reg [3:0] bits_left;                    // 0: waiting for a start bit; 10..1: start, eight data, stop
    reg [7:0] shifter;

    always @(posedge clk) begin
        received <= 1'b0;
        if (!rst_n) begin
            bit_clocks <= 10'd0;
            bits_left  <= 4'd0;
            shifter    <= 8'd0;
            value      <= 8'd0;
        end else if (bits_left == 4'd0) begin
            // A falling line starts a character: the first sample is half a bit in.
            if (!line) begin
                bits_left  <= 4'd10;
                bit_clocks <= CLOCKS_PER_BIT / 2;
            end
        end else if (bit_clocks != 10'd0)
            bit_clocks <= bit_clocks - 10'd1;
        else begin
            bit_clocks <= CLOCKS_PER_BIT - 1;
            bits_left  <= bits_left - 4'd1;
            if (bits_left == 4'd10) begin
                // The middle of the start bit: it must still be low.
                if (line)
                    bits_left <= 4'd0;
            end else if (bits_left == 4'd1) begin
                // The stop bit: high, or the character is thrown away.
                if (line) begin
                    received <= 1'b1;
                    value    <= shifter;
                end
            end else
                shifter <= {line, shifter[7:1]};
        end
    end

endmodule

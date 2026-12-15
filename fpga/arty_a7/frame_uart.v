/*
 * Prints one line per frame on a serial port (8 data bits, no parity, one stop bit):
 *
 *   FFFF SSSS LLL NNN XXX II
 *
 * all in hexadecimal: frame number, signature, lines, shortest and longest line in clocks (see
 * frame_check.v), and eight bits about the board's inputs (the top level says which).
 * A line is 26 characters with its carriage return and line feed: about 2 ms at 115200 baud,
 * and a frame lasts 16.7 ms.  The clock is the chip's fast one, 50.35 MHz.
 */
`default_nettype none

module frame_uart #(
    parameter CLOCKS_PER_BIT = 437          // 50.35 MHz / 115200 baud
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        frame_done,          // one clock: the values are of the frame that just ended
    input  wire [15:0] frame_number,
    input  wire [15:0] signature,
    input  wire [11:0] lines,
    input  wire [11:0] shortest_line,
    input  wire [11:0] longest_line,
    input  wire [7:0]  inputs,
    output reg         serial               // idle high
);
    localparam [4:0] LAST_CHARACTER = 5'd25;

    // The values of the line being printed, most significant digit first: 19 hex digits
    // (4 + 4 + 3 + 3 + 3 + 2).
    reg  [75:0] digits;
    reg  [4:0]  position;                   // which character of the line
    reg         printing;

    // The character at 'position': a digit (taken from the top of 'digits'), a space or the line end.
    function [7:0] hex_digit(input [3:0] value);
        hex_digit = (value < 4'd10) ? 8'h30 + {4'd0, value} : 8'h57 + {4'd0, value};      // '0'..'9', 'a'..'f'
    endfunction

    reg         is_digit;
    reg  [7:0]  literal;
    always @* begin
        is_digit = 1'b0;
        literal  = 8'h20;                   // a space between the fields
        case (position)
            5'd4, 5'd9, 5'd13, 5'd17, 5'd21: literal  = 8'h20;
            5'd24:                           literal  = 8'h0D;
            5'd25:                           literal  = 8'h0A;
            default:                         is_digit = 1'b1;
        endcase
    end
    wire [7:0]  character = is_digit ? hex_digit(digits[75:72]) : literal;

    // The sender: start bit, eight data bits (least significant first), stop bit.
    reg  [9:0]  shifter;
    reg  [3:0]  bits_left;
    reg  [9:0]  bit_clocks;
    wire        sender_idle = bits_left == 4'd0;

    always @(posedge clk) begin
        if (!rst_n) begin
            digits     <= 76'd0;
            position   <= 5'd0;
            printing   <= 1'b0;
            shifter    <= 10'h3FF;
            bits_left  <= 4'd0;
            bit_clocks <= 10'd0;
            serial     <= 1'b1;
        end else begin
            if (frame_done && !printing) begin
                digits   <= {frame_number, signature, lines, shortest_line, longest_line, inputs};
                position <= 5'd0;
                printing <= 1'b1;
            end else if (printing && sender_idle) begin
                // Hand the next character to the sender.
                shifter    <= {1'b1, character, 1'b0};
                bits_left  <= 4'd10;
                bit_clocks <= CLOCKS_PER_BIT - 1;
                if (is_digit)
                    digits <= {digits[71:0], 4'd0};
                if (position == LAST_CHARACTER)
                    printing <= 1'b0;
                position <= position + 5'd1;
            end else if (!sender_idle) begin
                if (bit_clocks == 10'd0) begin
                    shifter    <= {1'b1, shifter[9:1]};
                    bits_left  <= bits_left - 4'd1;
                    bit_clocks <= CLOCKS_PER_BIT - 1;
                end else
                    bit_clocks <= bit_clocks - 10'd1;
            end
            serial <= sender_idle ? 1'b1 : shifter[0];
        end
    end

endmodule

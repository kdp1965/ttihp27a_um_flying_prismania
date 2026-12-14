/*
 * A passing shooting star, drawn in two coordinates measured from its head:
 *
 *   along  : pixels along its path, positive ahead of the head (14 bits of two's complement)
 *   across : quarter pixels to either side of the path
 *
 * Both are linear in x and y, so fp_frame keeps them as running sums and hands them in.
 * Output: the light to add, saturated at 63.  Purely combinational.
 * Signed values are 32 bits wide (see fp_signed.vh).
 * Matches streak_pixels() in model/fancy.py bit for bit.
 */
`default_nettype none

module fp_streak (
    input  wire        on,
    input  wire [13:0] along,               // two's complement
    input  wire [15:0] across,
    input  wire [9:0]  length,
    output wire [17:0] light
);
`include "fp_signed.vh"
`include "fp_levels.vh"
`include "fp_colors.vh"
`include "fp_streak_tables.vh"

    wire signed [31:0] ahead     = sx14(along);
    wire signed [31:0] behind    = -ahead;
    wire signed [31:0] to_side   = s32({16'd0, across});
    wire signed [31:0] quarter_1 = s32({24'd0, length[9:2]});
    wire signed [31:0] quarter_2 = s32({23'd0, length[9:1]});
    wire signed [31:0] quarter_3 = quarter_1 + quarter_2;
    wire signed [31:0] quarter_4 = s32({22'd0, length});
    wire [1:0] quarter = {1'b0, behind >= quarter_1} + {1'b0, behind >= quarter_2} + {1'b0, behind >= quarter_3};

    // The tail: a white core that narrows toward its end, a paler sheath, a blue glow near the head.
    wire tail = on && behind >= 32'sd0 && behind < quarter_4;
    wire core = tail && across <= {12'b0, streak_core(quarter)};
    wire mid  = tail && across <= {12'b0, streak_mid(quarter)};
    wire glow = on && behind > -32'sd8 && behind < 32'sd90 && across < 16'd24;

    // The head: a small diamond of glow and a four-point glint lying along the path.
    wire signed [31:0] along_size = ahead[31] ? behind : ahead;
    wire signed [31:0] left_over  = 32'sd14 - along_size - s32({18'd0, across[15:2]});
    wire [3:0]         nearness   = left_over[31] ? 4'd0 : (left_over > 32'sd15) ? 4'd15 : left_over[3:0];
    wire glint = on && ((along_size <= 32'sd4 && across < 16'd4) || (along == 14'd0 && across < 16'd24));

    wire [3:0]  white_level = (core || glint) ? 4'd0 : OFF;
    wire [17:0] tail_color  = mid ? C_88BDFF : C_367EFF;
    wire [3:0]  tail_level  = mid ? 4'd2 : glow ? streak_glow_level((across[15:2] > 14'd7) ? 3'd7 : across[4:2]) : OFF;
    wire [3:0]  head_level  = on ? streak_head_level(nearness) : OFF;

    wire [17:0] white_term = at_level(C_FFFFFF, white_level);
    wire [17:0] tail_term  = at_level(tail_color, tail_level);
    wire [17:0] head_term  = at_level(C_8ECFFF, head_level);

    function automatic [5:0] saturate(input [7:0] sum);
        saturate = (sum > 8'd63) ? 6'd63 : sum[5:0];
    endfunction
    assign light = {saturate({2'b0, white_term[17:12]} + {2'b0, tail_term[17:12]} + {2'b0, head_term[17:12]}),
                    saturate({2'b0, white_term[11:6]}  + {2'b0, tail_term[11:6]}  + {2'b0, head_term[11:6]}),
                    saturate({2'b0, white_term[5:0]}   + {2'b0, tail_term[5:0]}   + {2'b0, head_term[5:0]})};

endmodule

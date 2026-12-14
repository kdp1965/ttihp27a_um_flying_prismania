/*
 * A passing shooting star, drawn in two coordinates measured from its head:
 *
 *   along  : pixels along its path, positive ahead of the head
 *   across : quarter pixels to either side of the path
 *
 * Both are linear in x and y, so fp_frame keeps them as running sums and hands them in.
 * Output: the light to add, saturated at 63.  Purely combinational.
 * Matches streak_pixels() in model/fancy.py bit for bit.
 */
`default_nettype none

module fp_streak (
    input  wire               on,
    input  wire signed [13:0] along,
    input  wire        [15:0] across,
    input  wire        [9:0]  length,
    output wire        [17:0] light
);
`include "fp_tables.vh"

    wire signed [14:0] behind    = -$signed({along[13], along});
    wire signed [14:0] quarter_1 = {7'b0, length[9:2]};
    wire signed [14:0] quarter_2 = {6'b0, length[9:1]};
    wire signed [14:0] quarter_3 = quarter_1 + quarter_2;
    wire signed [14:0] quarter_4 = {5'b0, length};
    wire [1:0] quarter = (behind >= quarter_1) + (behind >= quarter_2) + (behind >= quarter_3);

    // The tail: a white core that narrows toward its end, a paler sheath, a blue glow near the head.
    wire tail = on && behind >= 15'sd0 && behind < quarter_4;
    wire core = tail && across <= {12'b0, streak_core(quarter)};
    wire mid  = tail && across <= {12'b0, streak_mid(quarter)};
    wire glow = on && behind > -15'sd8 && behind < 15'sd90 && across < 16'd24;

    // The head: a small diamond of glow and a four-point glint lying along the path.
    wire [14:0]        along_size = along[13] ? behind : {along[13], along};
    wire signed [16:0] left_over  = 17'sd14 - $signed({2'b0, along_size}) - $signed({3'b0, across[15:2]});
    wire [3:0]         nearness   = left_over[16] ? 4'd0 : (left_over > 17'sd15) ? 4'd15 : left_over[3:0];
    wire glint = on && ((along_size <= 15'd4 && across < 16'd4) || (along == 14'sd0 && across < 16'd24));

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
    assign light = {saturate(white_term[17:12] + tail_term[17:12] + head_term[17:12]),
                    saturate(white_term[11:6]  + tail_term[11:6]  + head_term[11:6]),
                    saturate(white_term[5:0]   + tail_term[5:0]   + head_term[5:0])};

endmodule

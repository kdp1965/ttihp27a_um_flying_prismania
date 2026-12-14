/*
 * The star field: one lattice of 16-pixel cells drifting slowly left and down.  A hash of the
 * cell decides whether it holds a faint star, a brighter one with a small halo, or a rare
 * glinting one whose arms pulse.  Purely combinational.
 * Matches stars() in model/fancy.py bit for bit.
 */
`default_nettype none

module fp_stars (
    input  wire [9:0]  pixel_x,
    input  wire [8:0]  pixel_y,
    input  wire [10:0] frame,
    output wire [17:0] light
);
`include "fp_signed.vh"
`include "fp_levels.vh"
`include "fp_hash.vh"
`include "fp_stars_tables.vh"

    wire [9:0]  world_x = pixel_x + {3'b0, frame[10:4]};
    wire [9:0]  world_y = {1'b0, pixel_y} - {4'b0, frame[10:5]};
    wire [15:0] hash    = hash16({4'd0, world_x[9:4], world_y[9:4]}, 16'h3A71);

    wire [7:0] kind     = hash[15:8];
    wire       faint    = kind < 8'd150;
    wire       haloed   = kind >= 8'd150 && kind < 8'd158;
    wire       glinting = kind >= 8'd158 && kind < 8'd160;

    // The brighter kinds stay four pixels inside their cell so their halo and arms fit in it.
    wire [3:0] star_x = faint ? hash[3:0] : 4'd4 + {1'b0, hash[2:0]};
    wire [3:0] star_y = faint ? hash[7:4] : 4'd4 + {1'b0, hash[5:3]};
    wire signed [31:0] dx = s32({28'd0, world_x[3:0]}) - s32({28'd0, star_x});       // signed values are 32 bits wide
    wire signed [31:0] dy = s32({28'd0, world_y[3:0]}) - s32({28'd0, star_y});
    wire signed [31:0] ax_wide = dx[31] ? -dx : dx;
    wire signed [31:0] ay_wide = dy[31] ? -dy : dy;
    wire [4:0] ax = ax_wide[4:0];
    wire [4:0] ay = ay_wide[4:0];

    wire [7:0] twinkle_phase = frame[10:3] + {2'b0, hash[5:0]};
    wire [1:0] twinkle       = twinkle_phase[5:4];
    wire [4:0] arm           = {2'b0, star_arm(twinkle)};

    wire center = ax == 5'd0 && ay == 5'd0;
    wire on_arms  = (ay == 5'd0 && ax <= arm) || (ax == 5'd0 && ay <= arm + 5'd1);
    wire [3:0] level = (faint && center)    ? star_dim(twinkle) :
                       (haloed && center)   ? star_bright(twinkle) :
                       (glinting && on_arms)  ? 4'd0 : OFF;
    wire halo = (haloed && ax + ay == 5'd1) || (glinting && !on_arms && ax + ay <= 5'd4);

    // A star's own pixels and its halo never coincide.
    assign light = halo ? STAR_HALO : at_level(star_tint(hash[7:6]), level);

endmodule

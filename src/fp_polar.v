/*
 * Rectangular to polar: an 11-step CORDIC in vectoring mode, in two pipeline stages.
 *
 *   (dx, dy)  ->  radius in pixels, angle in 4096ths of a turn (clockwise on screen, 0 = +x),
 *                 two clocks later.
 *
 * dx and dy are 11 bits of two's complement: the pixel's offset from the struck prism.
 *
 * How a CORDIC finds a length and an angle with no multiplier:
 *
 *   Turn the vector (x, y) toward the x axis in ever smaller steps.  Step i turns it by the
 *   angle whose tangent is 1 / 2^i, which takes only shifts and adds:
 *
 *       y positive:   x = x + (y >> i),   y = y - (x >> i)
 *       otherwise:    x = x - (y >> i),   y = y + (x >> i)       (both from the values before the step)
 *
 *   After the last step y is almost 0, so x is the length of the vector (times a constant
 *   gain, 1.6468, which the steps add and which is divided out at the end), and the angles
 *   of the steps, each added or subtracted as its step turned, sum to the vector's angle.
 *
 * Trimmed to what the picture needs:
 *   - the length stops changing visibly after six steps, so x is frozen from there and the
 *     last five steps only refine the angle;
 *   - y shrinks by about half per step, so each later step keeps one bit fewer (the widths
 *     below hold the largest value any screen position produces, with a bit to spare);
 *   - the angle is one sum of constants selected by the steps' directions, not a chain;
 *   - the gain is undone with two shifted adds and one shifted subtract (x * 0.152).
 *
 * The first stage is the six steps that move x; the second is the five that only refine the
 * angle, and the two sums.  Signed values are 32 bits wide (see fp_signed.vh); synthesis keeps
 * only the bits each step needs, because each step's y is cut to its width and widened again.
 *
 * Matches cordic() in model/prismania.py bit for bit.
 */
`default_nettype none

module fp_polar (
    input  wire        clk,
    input  wire [10:0] dx,                  // two's complement
    input  wire [10:0] dy,
    output reg  [9:0]  radius,              // two clocks after dx, dy
    output reg  [11:0] theta
);
`include "fp_signed.vh"
`include "fp_polar_tables.vh"

    localparam STEPS   = 11;                // CORDIC steps in all
    localparam X_STEPS = 6;                 // the steps that still move x; also where the pipeline is cut

    // ==============================================================================================
    // The starting vector
    // ==============================================================================================
    //
    // The steps can only turn a vector that points into the right half plane (they cover a bit
    // more than a quarter turn each way).  A vector pointing left is first turned half a turn,
    // which is negating both of its parts; the half turn is added back to the angle at the end.
    //
    // Both parts are then shifted left by two: two guard bits below the pixel, so the bits each
    // step's right shift drops do not add up to a visible error in the length.

    wire               flip    = dx[10];                                // the vector points left
    wire signed [31:0] dx_wide = sx11(dx);
    wire signed [31:0] dy_wide = sx11(dy);
    wire signed [31:0] x_start = (flip ? -dx_wide : dx_wide) <<< 2;     // never negative
    wire signed [31:0] y_start = (flip ? -dy_wide : dy_wide) <<< 2;

    // ==============================================================================================
    // The registers between the two stages
    // ==============================================================================================
    //
    // After step 5 (the sixth) the first stage hands over: the length, which is final from here
    // on; y, for the remaining steps to work on; the directions the first six steps turned; and
    // whether the vector was flipped.

    localparam MID_WIDTH = 16 - X_STEPS;    // bits of y the step after the cut needs, sign included

    reg  [13:0]          x_held;            // the length, still with the gain and the guard bits
    reg  [MID_WIDTH-1:0] y_held;            // two's complement
    reg  [X_STEPS-1:0]   up_held;
    reg                  flip_held;

    // ==============================================================================================
    // The eleven steps
    // ==============================================================================================
    //
    // Each step has its own wires (x_out, y_out) and takes the step before's.  Step 0 takes the
    // starting vector, and the first step of the second stage takes the registers.
    //
    // 'up' collects the direction of every step: 1 where y was positive, so that the step turned
    // the vector one way, and 0 where it turned it the other way.

    wire [STEPS-1:0] up;

    genvar i;
    generate
        for (i = 0; i < STEPS; i = i + 1) begin : step
            // Bits this step's y needs, sign included (measured over every screen position).
            localparam WIDTH = (i < 4) ? 14 : 16 - i;

            wire signed [31:0] x_in;
            wire signed [31:0] y_in;
            if (i == 0) begin : first
                assign x_in = x_start;
                assign y_in = y_start;
            end else if (i == X_STEPS) begin : after_cut
                assign x_in = s32({18'd0, x_held});
                assign y_in = $signed({{(32-MID_WIDTH){y_held[MID_WIDTH-1]}}, y_held});
            end else begin : later
                assign x_in = step[i-1].x_out;
                assign y_in = step[i-1].y_out;
            end

            // What this step adds to each part: the other part, shifted right by the step number.
            wire signed [31:0] x_shift  = x_in >>> i;
            wire signed [31:0] y_shift  = y_in >>> i;

            // y and the piece of x it meets, cut to this step's width and widened again.  The
            // values fit, so nothing is lost; the cut only tells synthesis how few bits matter.
            wire signed [31:0] y_now    = $signed({{(32-WIDTH){y_in[WIDTH-1]}},    y_in[WIDTH-1:0]});
            wire signed [31:0] x_step   = $signed({{(32-WIDTH){x_shift[WIDTH-1]}}, x_shift[WIDTH-1:0]});

            // Which way to turn: toward the axis.
            wire               going_up = y_now > 32'sd0;

            wire signed [31:0] x_out;
            wire signed [31:0] y_out;
            if (i < X_STEPS) begin : grow
                assign x_out = going_up ? x_in + y_shift : x_in - y_shift;
            end else begin : frozen
                assign x_out = x_in;        // the length no longer changes visibly: leave it
            end
            assign y_out = going_up ? y_now - x_step : y_now + x_step;
            assign up[i] = going_up;
        end
    endgenerate

    // The directions as the second stage sees them: the first six from the registers, so that
    // they belong to the same pixel as the last five.
    wire [STEPS-1:0] up_all = {up[STEPS-1:X_STEPS], up_held};

    // ==============================================================================================
    // The angle
    // ==============================================================================================
    //
    // Step n adds its angle, cordic_atan(n), to the total when its y was positive and subtracts it
    // otherwise.  Written as a chain that is eleven adders one after another.  It is
    // the same number to start from minus all eleven angles (one constant, CORDIC_ATAN_SUM) and
    // add twice the angle of each step that went up, which is a sum of selected constants that
    // synthesis can arrange as a tree.
    //
    // The unit here is 1/16384 of a turn, so the 14-bit sum wraps exactly at a full turn, and a
    // flipped vector's half turn is 8192.  The result keeps the top 12 bits: 4096 per turn.

    reg [13:0] z;
    integer    n;
    always @* begin
        z = (flip_held ? 14'd8192 : 14'd0) - CORDIC_ATAN_SUM;
        for (n = 0; n < STEPS; n = n + 1)
            if (up_all[n])
                z = z + {1'b0, cordic_atan(n[3:0]), 1'b0};
    end

    // ==============================================================================================
    // The length
    // ==============================================================================================
    //
    // x_held is the length times the CORDIC's gain (1.6468) and times 4 (the two guard bits).
    // Dividing by 6.587 is multiplying by 0.1518, and
    //
    //     x / 8 + x / 32 - x / 256  =  x * 0.1523
    //
    // is close enough: three shifts, no divider.  The longest length on screen is 800 pixels
    // (corner to corner), which is 5270 here, so 14 bits hold x_held and 10 hold the radius.

    wire [13:0] scaled = {3'b0, x_held[13:3]} + {5'b0, x_held[13:5]} - {8'b0, x_held[13:8]};

    // ==============================================================================================
    // The two pipeline stages
    // ==============================================================================================

    always @(posedge clk) begin
        // End of the first stage: what the six steps that move x produced.
        x_held    <= step[X_STEPS-1].x_out[13:0];
        y_held    <= step[X_STEPS-1].y_out[MID_WIDTH-1:0];
        up_held   <= up[X_STEPS-1:0];
        flip_held <= flip;

        // End of the second stage: the results.
        radius    <= scaled[9:0];
        theta     <= z[13:2];
    end

endmodule

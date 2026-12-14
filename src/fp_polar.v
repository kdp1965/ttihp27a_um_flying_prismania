/*
 * Rectangular to polar: an 11-step CORDIC in vectoring mode, in two pipeline stages.
 *
 *   (dx, dy)  ->  radius in pixels, angle in 4096ths of a turn (clockwise on screen, 0 = +x),
 *                 two clocks later.
 *
 * dx and dy are 11 bits of two's complement.
 *
 * Trimmed to what the picture needs:
 *   - the length stops changing visibly after six steps, so x is frozen from there and the
 *     last five steps only refine the angle;
 *   - y shrinks by about half per step, so each later step keeps one bit fewer (the widths
 *     below hold the largest value any screen position produces, with a bit to spare);
 *   - the angle is one sum of constants selected by the steps' directions, not a chain;
 *   - the gain is undone with two shifted adds (x * 0.152).
 *
 * The first stage is the six steps that move x; the second is the five that only refine the
 * angle, and the two sums.  Signed values are 32 bits wide (see fp_signed.vh); synthesis keeps
 * only the bits each step needs, because each step's y is cut to its width and widened again.
 *
 * Matches cordic() in model/fancy.py bit for bit.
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

    localparam STEPS   = 11;
    localparam X_STEPS = 6;                  // also where the pipeline is cut

    // Fold the left half plane onto the right one; that is half a turn.
    wire               flip    = dx[10];
    wire signed [31:0] dx_wide = sx11(dx);
    wire signed [31:0] dy_wide = sx11(dy);
    wire signed [31:0] x_start = (flip ? -dx_wide : dx_wide) <<< 2;     // two guard bits below the pixel
    wire signed [31:0] y_start = (flip ? -dy_wide : dy_wide) <<< 2;

    // Between the stages: the length (final from here on), y, the directions so far, the fold.
    localparam MID_WIDTH = 16 - X_STEPS;     // bits of y the step after the cut needs
    reg [13:0]          x_held;
    reg [MID_WIDTH-1:0] y_held;
    reg [X_STEPS-1:0]   up_held;
    reg                 flip_held;

    wire [STEPS-1:0]   up;                   // each step's direction

    // Each step has its own wires (x_out, y_out) and takes the step before's.
    genvar i;
    generate
        for (i = 0; i < STEPS; i = i + 1) begin : step
            // Bits this step's y needs, sign included (measured over every screen position).
            localparam WIDTH = (i < 4) ? 14 : 16 - i;
            wire signed [31:0] x_in, y_in;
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
            wire signed [31:0] x_shift  = x_in >>> i;
            wire signed [31:0] y_shift  = y_in >>> i;
            // y and the piece of x it meets, cut to this step's width and widened again.
            wire signed [31:0] y_now    = $signed({{(32-WIDTH){y_in[WIDTH-1]}},    y_in[WIDTH-1:0]});
            wire signed [31:0] x_step   = $signed({{(32-WIDTH){x_shift[WIDTH-1]}}, x_shift[WIDTH-1:0]});
            wire               going_up = y_now > 32'sd0;
            wire signed [31:0] x_out, y_out;
            if (i < X_STEPS) begin : grow
                assign x_out = going_up ? x_in + y_shift : x_in - y_shift;
            end else begin : frozen
                assign x_out = x_in;
            end
            assign y_out = going_up ? y_now - x_step : y_now + x_step;
            assign up[i] = going_up;
        end
    endgenerate

    // The directions as the second stage sees them: the first six from the registers.
    wire [STEPS-1:0] up_all = {up[STEPS-1:X_STEPS], up_held};

    // Angle: every step adds or subtracts its constant, so start from minus all of them and
    // add twice the constant of each step that went up.  16384 per turn, wraps.
    reg [13:0] z;
    integer    n;
    always @* begin
        z = (flip_held ? 14'd8192 : 14'd0) - CORDIC_ATAN_SUM;
        for (n = 0; n < STEPS; n = n + 1)
            if (up_all[n])
                z = z + {1'b0, cordic_atan(n[3:0]), 1'b0};
    end

    // Undo the CORDIC gain (1.6468) and the two guard bits: x / 8 + x / 32 - x / 256.
    wire [13:0] scaled = {3'b0, x_held[13:3]} + {5'b0, x_held[13:5]} - {8'b0, x_held[13:8]};

    always @(posedge clk) begin
        x_held    <= step[X_STEPS-1].x_out[13:0];
        y_held    <= step[X_STEPS-1].y_out[MID_WIDTH-1:0];
        up_held   <= up[X_STEPS-1:0];
        flip_held <= flip;
        radius    <= scaled[9:0];
        theta     <= z[13:2];
    end

endmodule

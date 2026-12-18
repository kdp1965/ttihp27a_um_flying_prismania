/*
 * Flying Prismania, with the player, on a Digilent Arty A7-35T.  The chip is the Verilog in
 * src/, unchanged, in its fast-clock mode: 50.35 MHz, ui_in[7] high.
 *
 *   JB            uo_out: a Tiny VGA Pmod here shows the picture
 *   JC            uio: the Tiny Tapeout QSPI Pmod, whose flash holds the player's programs
 *   SW0, BTN0     freeze     (ui_in[0]): hold the animation still
 *   BTN1          starburst  (ui_in[1]): make the next hit a flash toward the viewer
 *   SW1, SW3, SW2 the program (ui_in[4:2]).  SW3 and SW2 count 0..3: 0 the chip's own show, 1 a
 *                 picture, 2 fireworks, 3 the tunnel.  SW1 adds four: 4 the tunnel with the finer
 *                 wall, 5 and 6 the two flocks with bodies, 7 the galaxy.  Moving
 *                 any of the three resets the chip, which starts the new program, and takes the
 *                 choice back from the host.
 *   BTN2          cycle (ui_in[5]): each press turns cycling through the programs on or off and
 *                 resets the chip, which starts on the program the switches name.  Off at power-up.
 *   BTN3          the galaxy ({ui_in[6], ui_in[1]} at reset): each press goes to the next of
 *                 program 7's four galaxies and resets the chip.  Galaxy 0 at power-up.  While the
 *                 galaxy's number is odd its low bit holds ui_in[1] high, as a switch on the demo
 *                 board would, and the chip does not take BTN1 for the starburst button.
 *   RESET button  reset, held 65536 clocks after its release and after the clock locks
 *   USB serial    115200 baud.
 *                 Out: one line per frame from the frame checker (frame_uart.v).
 *                 In:  a byte A0h..A7h chooses program 0..7 in place of the switches and resets
 *                      the chip (until a program switch moves, or the RESET button, which the
 *                      port's DTR line also works).
 *                      A byte B0h or B1h turns cycling off or on, and resets the chip.
 *                      A byte C0h..C3h chooses galaxy 0..3, and resets the chip.
 *                      While the line is held low (a serial "break") freeze and starburst are
 *                      held at 0: check_board.py does both, to compare a known run.
 *   LD4           the clock is locked
 *   LD5           the chip is in reset
 *   LD6           freeze
 *   LD7           toggles every 32 frames: about once a second while the video runs
 */
`default_nettype none

module prismania_arty #(
    parameter [23:0] FLASH_BASE = 24'h000000        // where in the Pmod's flash the player's image begins
) (
    input  wire       CLK100MHZ,
    input  wire       ck_rst,               // RESET button, active low
    input  wire [3:0] btn,
    input  wire [3:0] sw,
    output wire [7:0] jb,                   // uo_out
    inout  wire [7:0] jc,                   // uio: the QSPI Pmod
    input  wire       uart_txd_in,          // from the USB serial port
    output wire       uart_rxd_out,         // to the USB serial port
    output wire [3:0] led
);
    wire clk, locked;
    prismania_arty_clk clock (.clk_100mhz(CLK100MHZ), .clk_fast(clk), .locked(locked));

    // ==============================================================================================
    // The host's line
    // ==============================================================================================
    //
    // It idles high.  Low for 32,768 clocks on end (650 microseconds; a character of all zeros is
    // low for 78) is a break: hands off the buttons.  A byte A0h..A7h chooses a program.

    reg  [1:0]  host_line_sync  = 2'b11;
    reg  [15:0] host_low_clocks = 16'd0;
    wire        hands_off       = host_low_clocks[15];
    wire        byte_received;
    wire [7:0]  byte_value;
    wire        program_chosen  = byte_received && byte_value[7:3] == 5'b10100;
    wire        cycle_chosen    = byte_received && byte_value[7:1] == 7'b1011000;
    wire        galaxy_chosen   = byte_received && byte_value[7:2] == 6'b110000;

    always @(posedge clk) begin
        host_line_sync <= {host_line_sync[0], uart_txd_in};
        if (host_line_sync[1])
            host_low_clocks <= 16'd0;
        else if (!hands_off)
            host_low_clocks <= host_low_clocks + 16'd1;
    end

    // ==============================================================================================
    // Reset
    // ==============================================================================================
    //
    // The button and the lock through three flops, then held for 65536 clocks.  A program
    // chosen by the host, or by moving a program switch, starts the count again, so the chip takes
    // the new choice from reset.  (A switch that bounces only starts the count a few more times.)

    reg  [2:0]  switches_first = 3'b000;                 // SW1, SW3, SW2 through two flops ...
    reg  [2:0]  switches_now   = 3'b000;
    reg  [2:0]  switches_were  = 3'b000;                 // ... and as they were a clock ago
    wire        switches_moved = switches_now != switches_were;

    always @(posedge clk) begin
        switches_first <= {sw[1], sw[3:2]};
        switches_now   <= switches_first;
        switches_were  <= switches_now;
    end

    // Cycling: BTN2 turns it on and off.  A button bounces for a few milliseconds, so it is
    // looked at only every 2 ** 18 clocks (5 ms), and a press is a look that finds it down after
    // one that found it up.
    reg  [17:0] look_count   = 18'd0;
    reg  [1:0]  cycle_button = 2'b00;                   // BTN2 at the last two looks
    reg         cycle        = 1'b0;
    reg         cycle_moved  = 1'b0;                    // it changed on this clock: the chip is reset
    // The galaxy: BTN3 steps through program 7's four, looked at the same way.
    reg  [1:0]  galaxy_button = 2'b00;                  // BTN3 at the last two looks
    reg  [1:0]  galaxy        = 2'd0;
    reg         galaxy_moved  = 1'b0;                   // it changed on this clock: the chip is reset

    always @(posedge clk) begin
        look_count   <= look_count + 18'd1;
        cycle_moved  <= 1'b0;
        galaxy_moved <= 1'b0;
        if (look_count == 18'd0) begin
            cycle_button  <= {cycle_button[0], btn[2]};
            galaxy_button <= {galaxy_button[0], btn[3]};
            if (cycle_button == 2'b01) begin
                cycle       <= !cycle;
                cycle_moved <= 1'b1;
            end
            if (galaxy_button == 2'b01) begin
                galaxy       <= galaxy + 2'd1;
                galaxy_moved <= 1'b1;
            end
        end
        if (cycle_chosen) begin
            cycle       <= byte_value[0];
            cycle_moved <= 1'b1;
        end
        if (galaxy_chosen) begin
            galaxy       <= byte_value[1:0];
            galaxy_moved <= 1'b1;
        end
    end

    reg  [2:0]  reset_sync  = 3'b000;
    reg  [16:0] reset_count = 17'd0;
    wire        board_up    = reset_sync[2];            // the RESET button is up and the clock locked
    wire        rst_n       = reset_count[16];

    always @(posedge clk) begin
        reset_sync <= {reset_sync[1:0], ck_rst & locked};
        if (!board_up || program_chosen || switches_moved || cycle_moved || galaxy_moved)
            reset_count <= 17'd0;
        else if (!reset_count[16])
            reset_count <= reset_count + 17'd1;
    end

    host_byte receiver (
        .clk      (clk),
        .rst_n    (board_up),
        .line     (host_line_sync[1]),
        .received (byte_received),
        .value    (byte_value)
    );

    // The host's choice of program, which stands until a program switch moves or the RESET button.
    reg        host_chose   = 1'b0;
    reg  [2:0] host_program = 3'd0;

    always @(posedge clk) begin
        if (!board_up || switches_moved)
            host_chose <= 1'b0;
        else if (program_chosen) begin
            host_chose   <= 1'b1;
            host_program <= byte_value[2:0];
        end
    end

    // ==============================================================================================
    // The chip
    // ==============================================================================================

    wire        freeze         = (sw[0] | btn[0]) & !hands_off;
    wire        starburst      = (btn[1] & !hands_off) | galaxy[0];      // the galaxy's low bit is on the button's pin
    wire [2:0]  program_select = host_chose ? host_program : switches_now;
    wire [7:0]  ui_in          = {1'b1, galaxy[1], cycle, program_select, starburst, freeze}; // bit 7: the fast clock

    wire [7:0]  uo_out;
    wire [7:0]  uio_out;
    wire [7:0]  uio_oe;
    wire        frame_done;
    wire [15:0] frame_number, signature;
    wire [11:0] lines, shortest_line, longest_line;

    prismania_board #(.FLASH_BASE(FLASH_BASE)) board (
        .clk           (clk),
        .rst_n         (rst_n),
        .ui_in         (ui_in),
        .uo_out        (uo_out),
        .uio_in        (jc),
        .uio_out       (uio_out),
        .uio_oe        (uio_oe),
        .frame_done    (frame_done),
        .frame_number  (frame_number),
        .signature     (signature),
        .lines         (lines),
        .shortest_line (shortest_line),
        .longest_line  (longest_line)
    );

    // The QSPI Pmod's eight pins: each driven when the chip says so, otherwise an input.
    genvar i;
    generate
        for (i = 0; i < 8; i = i + 1) begin : pmod
            assign jc[i] = uio_oe[i] ? uio_out[i] : 1'bz;
        end
    endgenerate

    // The eight video pins through one more flop each, in the pads' own cells (build.tcl), so
    // they leave the FPGA together whatever the routing inside it.
    reg [7:0] video_pins = 8'h88;           // both syncs idle, black
    always @(posedge clk)
        video_pins <= uo_out;
    assign jb = video_pins;

    // The inputs for the report, through two flops:
    //   [7:5] the program   [4] chosen by the host   [3:2] the galaxy   [1] ui_in[1], [0] freeze as the chip gets them
    reg [7:0] inputs_first, inputs_seen;
    always @(posedge clk) begin
        inputs_first <= {program_select, host_chose, galaxy, starburst, freeze};
        inputs_seen  <= inputs_first;
    end

    frame_uart report (
        .clk           (clk),
        .rst_n         (rst_n),
        .frame_done    (frame_done),
        .frame_number  (frame_number),
        .signature     (signature),
        .lines         (lines),
        .shortest_line (shortest_line),
        .longest_line  (longest_line),
        .inputs        (inputs_seen),
        .serial        (uart_rxd_out)
    );

    assign led = {frame_number[5], inputs_seen[0], !rst_n, locked};

endmodule

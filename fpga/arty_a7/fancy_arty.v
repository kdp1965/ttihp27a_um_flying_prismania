/*
 * Flying Prisms (fancy) on a Digilent Arty A7-35T.  The chip is the Verilog in src/, unchanged.
 *
 *   JB            uo_out: a Tiny VGA Pmod here shows the picture
 *   SW0, BTN0     freeze     (ui_in[0]): hold the animation still
 *   BTN1, SW1     starburst  (ui_in[1]): make the next hit a flash toward the viewer
 *   JA            ui_in, as on the Tiny Tapeout demo board (pulled down; pins 0 and 1 are
 *                 ORed with the switches and buttons above)
 *   RESET button  reset, held 65536 clocks after its release and after the clock locks
 *   USB serial    one line per frame from the frame checker, 115200 baud (frame_uart.v).
 *                 While the host holds its transmit line low (a serial "break") the chip's
 *                 inputs are held at 0, whatever the switches and JA say: check_board.py
 *                 does that so the animation it compares is the simulation's.
 *   LD4           the pixel clock is locked
 *   LD5           the chip is in reset
 *   LD6           freeze
 *   LD7           toggles every 32 frames: about once a second while the video runs
 *
 * JC is not used; its pins are inputs with pull-ups, so a Tiny Tapeout QSPI Pmod left there
 * stays deselected.
 */
`default_nettype none

module fancy_arty (
    input  wire       CLK100MHZ,
    input  wire       ck_rst,               // RESET button, active low
    input  wire [3:0] btn,
    input  wire [3:0] sw,
    input  wire [7:0] ja,                   // ui_in
    output wire [7:0] jb,                   // uo_out
    input  wire [7:0] jc,                   // not used
    input  wire       uart_txd_in,          // from the USB serial port: held low = hands off the inputs
    output wire       uart_rxd_out,         // to the USB serial port
    output wire [3:0] led
);
    wire clk, locked;
    fancy_arty_clk clock (.clk_100mhz(CLK100MHZ), .clk_pixel(clk), .locked(locked));

    // Reset: the button and the lock through three flops, then held for 65536 clocks.
    reg  [2:0]  reset_sync  = 3'b000;
    reg  [16:0] reset_count = 17'd0;
    wire        rst_n       = reset_count[16];

    always @(posedge clk) begin
        reset_sync <= {reset_sync[1:0], ck_rst & locked};
        if (!reset_sync[2])
            reset_count <= 17'd0;
        else if (!reset_count[16])
            reset_count <= reset_count + 17'd1;
    end

    // The host's transmit line idles high.  Low for 4096 clocks on end (160 microseconds, twice
    // the longest run of zeros in a character at 115200 baud) is a break: the host wants the
    // chip's inputs left alone.
    reg  [1:0]  host_line_sync = 2'b11;
    reg  [12:0] host_low_clocks = 13'd0;
    wire        hands_off      = host_low_clocks[12];

    always @(posedge clk) begin
        host_line_sync <= {host_line_sync[0], uart_txd_in};
        if (host_line_sync[1])
            host_low_clocks <= 13'd0;
        else if (!hands_off)
            host_low_clocks <= host_low_clocks + 13'd1;
    end

    // The chip's inputs.  (The chip synchronizes the two it uses itself.)
    wire        freeze    = (ja[0] | sw[0] | btn[0]) & !hands_off;
    wire        starburst = (ja[1] | sw[1] | btn[1]) & !hands_off;
    wire [7:0]  ui_in     = hands_off ? 8'd0 : {ja[7:2], starburst, freeze};

    wire [7:0]  uo_out;
    wire        frame_done;
    wire [15:0] frame_number, signature;
    wire [11:0] lines, shortest_line, longest_line;

    fancy_board board (
        .clk           (clk),
        .rst_n         (rst_n),
        .ui_in         (ui_in),
        .uo_out        (uo_out),
        .frame_done    (frame_done),
        .frame_number  (frame_number),
        .signature     (signature),
        .lines         (lines),
        .shortest_line (shortest_line),
        .longest_line  (longest_line)
    );

    // The eight video pins through one more flop each, in the pads' own cells (build.tcl), so
    // they leave the FPGA together whatever the routing inside it.
    reg [7:0] video_pins = 8'h88;           // both syncs idle, black
    always @(posedge clk)
        video_pins <= uo_out;
    assign jb = video_pins;

    // The inputs for the report, through two flops like the chip's own:
    //   [7:6] ja[1:0]   [5:4] sw[1:0]   [3:2] btn[1:0]   [1] starburst, [0] freeze as the chip gets them
    reg [7:0] inputs_first, inputs_seen;
    always @(posedge clk) begin
        inputs_first <= {ja[1:0], sw[1:0], btn[1:0], starburst, freeze};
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

    wire _unused = &{jc, btn[3:2], sw[3:2], 1'b0};

endmodule

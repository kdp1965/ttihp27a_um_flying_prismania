/*
 * The flash reader: a stream of nibbles from the QSPI flash of the Tiny Tapeout QSPI Pmod.
 *
 * The picture asks for a place in the flash ('start' with an 'address'), and some two dozen
 * pixels later the nibbles from there on are to be had, one for every pixel clock on which it
 * says 'take'.  High nibble of each byte first.
 *
 * Two clocks.  This module runs on the chip's fast clock, 50.35 MHz; the picture runs on a gated
 * copy of it that has every other pulse (see project.v).  'phase' is 1 when the next fast clock
 * edge is one the picture also gets.  Call those edges "pixel edges" and the ones in between
 * "half edges".
 *
 *   - The SPI clock is a flop that toggles, as in TinyQV's controller: it rises on a pixel edge
 *     and falls on a half edge, so it runs at the pixel rate, 25.175 MHz, and the flash gives
 *     one nibble per pixel.
 *   - Everything that goes to the picture changes on a half edge, and everything that comes
 *     from the picture is looked at on a half edge.  A signal crossing between the two clock
 *     trees therefore always has half a pixel to settle, whichever tree is the later one.
 *
 * The flash protocol (Winbond W25Q128JV and its like):
 *
 *   after reset   FFh FFh         leave continuous-read mode, in case the flash was left in it
 *                 50h, 31h 02h    set the quad-enable bit in the volatile status register
 *   every read    EBh             fast read, quad I/O: the command on one line,
 *                 6 nibbles       the address on four,
 *                 2 nibbles       mode bits FFh (so the next read needs its command again),
 *                 4 clocks        of nothing,
 *                 nibbles ...     the data, for as long as the clock runs
 *
 * Read latency.  The flash changes its outputs after the SPI clock falls, and that takes a
 * while to come back: through the Tiny Tapeout mux the round trip is a little over 20 ns,
 * about one fast clock.  So the data is sampled 1, 2 or 3 fast clocks after the fall.  The
 * right number depends on the board, and the chip finds it by itself: after reset it reads
 * the first 16 nibbles of the flash with each setting in turn until they are the 16 it expects
 * (MAGIC below, which a flash image for this chip begins with).  If none works there is no
 * flash, or not one of ours: 'present' stays low and the picture falls back on what it can draw
 * without.
 *
 * A small queue (four nibbles) sits between the flash and the picture.  The reader runs the
 * SPI clock only while there is room in it, which is how the stream waits for the picture
 * without losing anything, whatever the latency.
 */
`default_nettype none

module fp_flash #(
    parameter [15:0] POWERUP_CYCLES = 16'd65535,    // SPI clocks to wait after reset (2.6 ms)
    parameter [23:0] FLASH_BASE     = 24'h000000    // where the image begins: MAGIC is looked for here
) (
    input  wire        clk,                 // the fast clock
    input  wire        reset_n,
    input  wire        phase,               // 1: the next edge is a pixel edge

    // ---- from the picture (changes just after pixel edges)
    input  wire        start,               // begin reading at 'address'; ends any read in progress
    input  wire [23:0] address,             // in bytes
    input  wire        take,                // the nibble now showing is used: show the next one

    // ---- to the picture (changes just after half edges)
    output reg         present,             // a flash that starts with MAGIC answers
    output reg         valid,               // 'nibble' is the stream's next nibble
    output reg  [3:0]  nibble,

    // ---- the pins
    output reg         cs_n,                // the flash's chip select, low while a command runs
    output reg         sck,                 // the SPI clock
    output reg  [3:0]  sd_out,              // SD3..SD0, driven where sd_oe is 1
    output reg  [3:0]  sd_oe,
    input  wire [3:0]  sd_in
);
    // ==============================================================================================
    // The sequence
    // ==============================================================================================
    //
    // One step per SPI clock, taken on the half edge where that clock falls.  A step puts the
    // next bit or nibble on the pins and says whether the SPI clock is to pulse for it.

    localparam [2:0] POWERUP = 3'd0;        // waiting for the flash to be ready after reset
    localparam [2:0] GAP     = 3'd1;        // chip select high between two commands
    localparam [2:0] BITS    = 3'd2;        // a command (and its data) on one line, a bit per clock
    localparam [2:0] QUAD    = 3'd3;        // address and mode on four lines, a nibble per clock
    localparam [2:0] DUMMY   = 3'd4;        // the clocks of nothing before the data
    localparam [2:0] DATA    = 3'd5;        // the stream
    localparam [2:0] IDLE    = 3'd6;        // nothing asked for
    localparam [2:0] ABSENT  = 3'd7;        // no flash of ours: nothing more is tried

    // What the next command is.
    localparam [1:0] DO_LEAVE  = 2'd0;      // FFh FFh
    localparam [1:0] DO_ENABLE = 2'd1;      // 50h
    localparam [1:0] DO_QUAD   = 2'd2;      // 31h 02h
    localparam [1:0] DO_READ   = 2'd3;      // EBh and what follows it

    reg  [2:0]  state;
    reg  [1:0]  doing;
    reg  [31:0] shifter;                    // what is being sent, most significant end first
    reg  [15:0] left;                       // steps of this state still to start (or of the power-up wait)
    reg         pulse;                      // the SPI clock pulses during this step
    reg  [23:0] read_address;               // where the read in hand began

    reg         calibrating;                // the read in hand is the one that looks for MAGIC
    reg  [1:0]  latency;                    // fast clocks from the SPI clock's fall to the sample: 1..3
    reg  [4:0]  matched;                    // nibbles of MAGIC seen so far

    wire        half_edge = !phase;

    // ==============================================================================================
    // The queue
    // ==============================================================================================
    //
    // 'issued' counts the nibbles asked of the flash and not yet taken by the picture, in the
    // queue or still on their way: the SPI clock pulses for another only while that is under
    // four, so the queue cannot overflow.

    reg  [3:0]  queue_0, queue_1, queue_2, queue_3;
    reg  [1:0]  write_at;
    reg  [1:0]  read_at;
    reg  [2:0]  stored;                     // nibbles in the queue
    reg  [2:0]  issued;
    reg  [2:0]  sample_in;                  // a nibble is due in 1, 2, 3 fast clocks: one bit each

    // The flash puts out a nibble each time the SPI clock falls once the dummy clocks are over:
    // the first after the last dummy clock, another after every clock of the stream.
    wire        launched   = half_edge && pulse && (state == DATA || (state == DUMMY && left == 16'd0));

    // The sample: 'latency' fast clocks after such a fall.
    wire        sample_now = (latency == 2'd1 && sample_in[0])
                          || (latency == 2'd2 && sample_in[1])
                          || (latency == 2'd3 && sample_in[2]);

    // Who takes the nibbles: the picture, or the search for MAGIC.
    wire        taken      = half_edge && valid && (calibrating ? state == DATA : take);
    wire [1:0]  read_next  = read_at + {1'b0, taken};
    wire [2:0]  stored_now = stored - {2'b0, taken};        // without the one being sampled this clock
    wire [2:0]  issued_now = issued - {2'b0, taken};

    reg  [3:0]  queue_head;
    always @* begin
        case (read_next)
            2'd0:    queue_head = queue_0;
            2'd1:    queue_head = queue_1;
            2'd2:    queue_head = queue_2;
            default: queue_head = queue_3;
        endcase
    end

    // What a flash image for this chip begins with, as nibbles: 5A A5 3C C3 0F F0 69 96.  Every
    // data line both rises and falls in it, so a latency that is nearly but not quite right
    // does not pass.  'magic_nibble' is the one the search expects next.
    //
    // This is a case statement and not a function on purpose.  Yosys makes a small memory of the
    // table, reads it with the registers of 'matched' as its address, and puts four registers
    // of its own on what it reads; their nets take the name of what the table drives.  A
    // function's result is named after the source file's whole path, so with a function the
    // published netlist and layout carried the path of the directory the chip was built in.
    reg  [3:0]  magic_nibble;
    always @* begin
        case (matched[3:0])
            4'd0:    magic_nibble = 4'h5;
            4'd1:    magic_nibble = 4'hA;
            4'd2:    magic_nibble = 4'hA;
            4'd3:    magic_nibble = 4'h5;
            4'd4:    magic_nibble = 4'h3;
            4'd5:    magic_nibble = 4'hC;
            4'd6:    magic_nibble = 4'hC;
            4'd7:    magic_nibble = 4'h3;
            4'd8:    magic_nibble = 4'h0;
            4'd9:    magic_nibble = 4'hF;
            4'd10:   magic_nibble = 4'hF;
            4'd11:   magic_nibble = 4'h0;
            4'd12:   magic_nibble = 4'h6;
            4'd13:   magic_nibble = 4'h9;
            4'd14:   magic_nibble = 4'h9;
            default: magic_nibble = 4'h6;
        endcase
    end

    // The search for MAGIC, a nibble at a time as they are taken.
    wire        magic_wrong = calibrating && taken && nibble != magic_nibble;
    wire        magic_done  = calibrating && taken && !magic_wrong && matched == 5'd15;

    // A request from the picture, seen on a half edge.  It is ignored until a flash is there.
    wire        begin_read  = half_edge && start && present;

    always @(posedge clk) begin
        if (!reset_n) begin
            state        <= POWERUP;
            doing        <= DO_LEAVE;
            shifter      <= 32'd0;
            left         <= POWERUP_CYCLES;
            pulse        <= 1'b0;
            read_address <= FLASH_BASE;
            calibrating  <= 1'b0;
            latency      <= 2'd1;
            matched      <= 5'd0;
            queue_0      <= 4'd0;
            queue_1      <= 4'd0;
            queue_2      <= 4'd0;
            queue_3      <= 4'd0;
            write_at     <= 2'd0;
            read_at      <= 2'd0;
            stored       <= 3'd0;
            issued       <= 3'd0;
            sample_in    <= 3'd0;
            present      <= 1'b0;
            valid        <= 1'b0;
            nibble       <= 4'd0;
            cs_n         <= 1'b1;
            sck          <= 1'b0;
            sd_out       <= 4'b1111;
            sd_oe        <= 4'b0000;
        end else begin
            // ---- the SPI clock: up on a pixel edge if this step has a pulse, down on the half edge
            sck <= phase && pulse;

            // ---- nibbles arriving
            sample_in <= {sample_in[1:0], launched};
            if (sample_now) begin
                case (write_at)
                    2'd0:    queue_0 <= sd_in;
                    2'd1:    queue_1 <= sd_in;
                    2'd2:    queue_2 <= sd_in;
                    default: queue_3 <= sd_in;
                endcase
                write_at <= write_at + 2'd1;
            end
            stored <= stored_now + {2'b0, sample_now};

            // ---- nibbles leaving, and what the picture is shown
            if (half_edge) begin
                read_at <= read_next;
                issued  <= issued_now;
                valid   <= stored_now != 3'd0;
                nibble  <= queue_head;
                if (taken && calibrating)
                    matched <= matched + 5'd1;
            end

            // ---- the sequence
            if (half_edge) begin
                case (state)
                    // Wait, then begin the first command.
                    POWERUP: begin
                        if (left == 16'd0) begin
                            state <= GAP;
                            left  <= 16'd1;
                        end else
                            left <= left - 16'd1;
                    end

                    // Chip select high for two steps, then the command in 'doing'.
                    GAP: begin
                        cs_n  <= 1'b1;
                        pulse <= 1'b0;
                        sd_oe <= 4'b0000;
                        if (left == 16'd0) begin
                            state  <= BITS;
                            cs_n   <= 1'b0;
                            pulse  <= 1'b1;
                            sd_oe  <= 4'b1101;                  // SD0 out; SD2 and SD3 held high; SD1 is the flash's
                            case (doing)
                                DO_LEAVE:  begin shifter <= 32'hFFFF0000; left <= 16'd15; sd_out <= 4'b1101; end
                                DO_ENABLE: begin shifter <= 32'h50000000; left <= 16'd7;  sd_out <= 4'b1100; end
                                DO_QUAD:   begin shifter <= 32'h31020000; left <= 16'd15; sd_out <= 4'b1100; end
                                default:   begin shifter <= 32'hEB000000; left <= 16'd7;  sd_out <= 4'b1101; end
                            endcase
                        end else
                            left <= left - 16'd1;
                    end

                    // One bit per step on SD0, the first of them put out when the state was entered.
                    BITS: begin
                        if (left != 16'd0) begin
                            shifter <= {shifter[30:0], 1'b0};
                            sd_out  <= {2'b11, 1'b0, shifter[30]};
                            left    <= left - 16'd1;
                        end else if (doing == DO_READ) begin
                            // The command is in: the address and the mode bits follow on four lines.
                            state   <= QUAD;
                            shifter <= {read_address, 8'hFF};
                            sd_oe   <= 4'b1111;
                            sd_out  <= read_address[23:20];
                            left    <= 16'd7;
                        end else begin
                            // A setting-up command is done: on to the next, and after the last of
                            // them to the first search for MAGIC.
                            state <= GAP;
                            cs_n  <= 1'b1;
                            pulse <= 1'b0;
                            sd_oe <= 4'b0000;
                            left  <= 16'd1;
                            doing <= doing + 2'd1;
                            if (doing == DO_QUAD)
                                calibrating <= 1'b1;
                        end
                    end

                    // One nibble per step: six of address, two of mode.
                    QUAD: begin
                        if (left != 16'd0) begin
                            shifter <= {shifter[27:0], 4'd0};
                            sd_out  <= shifter[27:24];
                            left    <= left - 16'd1;
                        end else begin
                            state <= DUMMY;
                            sd_oe <= 4'b0000;
                            left  <= 16'd3;
                        end
                    end

                    // Four clocks during which the flash gets ready to drive the lines.
                    DUMMY: begin
                        if (left != 16'd0)
                            left <= left - 16'd1;
                        else begin
                            // The last dummy clock has just fallen, so the first nibble is on its
                            // way: that is one issued, and the first clock of the stream asks for
                            // a second.
                            state  <= DATA;
                            pulse  <= 1'b1;
                            issued <= 3'd2;
                        end
                    end

                    // The stream: a pulse for every nibble there is room for.
                    DATA: begin
                        pulse  <= issued_now < 3'd4;
                        issued <= issued_now + {2'b0, issued_now < 3'd4};
                    end

                    // IDLE and ABSENT: chip select high, nothing moves.
                    default: begin
                        cs_n  <= 1'b1;
                        pulse <= 1'b0;
                        sd_oe <= 4'b0000;
                    end
                endcase

                // ---- the search for MAGIC ends: found, or try the next latency, or give up
                if (magic_done) begin
                    state       <= IDLE;
                    cs_n        <= 1'b1;
                    pulse       <= 1'b0;
                    calibrating <= 1'b0;
                    present     <= 1'b1;
                end else if (magic_wrong) begin
                    cs_n    <= 1'b1;
                    pulse   <= 1'b0;
                    matched <= 5'd0;
                    if (latency == 2'd3) begin
                        state       <= ABSENT;
                        calibrating <= 1'b0;
                    end else begin
                        state   <= GAP;
                        left    <= 16'd1;
                        latency <= latency + 2'd1;
                    end
                end

                // ---- a new read, asked for by the picture or begun by the search: empty the queue
                if (begin_read || magic_wrong || magic_done) begin
                    write_at  <= 2'd0;
                    read_at   <= 2'd0;
                    stored    <= 3'd0;
                    issued    <= 3'd0;
                    sample_in <= 3'd0;
                    valid     <= 1'b0;
                end
                if (begin_read) begin
                    state        <= GAP;
                    cs_n         <= 1'b1;
                    pulse        <= 1'b0;
                    sd_oe        <= 4'b0000;
                    left         <= 16'd1;
                    doing        <= DO_READ;
                    read_address <= address;
                end
            end
        end
    end

endmodule

/*
 * A model of the QSPI flash for the benches: as much of a Winbond W25Q128JV as the reader uses.
 *
 *   FFh        nothing (it only ends continuous-read mode, which this model never enters)
 *   50h        allow the next write to the volatile status register
 *   31h xx     write status register 2; bit 1 is quad enable
 *   EBh        fast read, quad I/O: 6 nibbles of address, 2 of mode, 4 dummy clocks, then data
 *              nibbles, high nibble of each byte first.  Ignored unless quad enable is set.
 *
 * It samples its inputs when the SPI clock rises and changes its outputs when it falls.  The
 * four data lines are modeled without tri-state wires: the host says which it drives, the
 * model says which it drives, and 'sd_seen' is what a receiver on the board would see (lines
 * nobody drives are pulled high).
 *
 * The contents come from a hex file of bytes (+flash=FILE, or the IMAGE parameter); 'blank'
 * makes it an erased flash, all FFh, which never starts with the magic number.
 */
`default_nettype none

module flash_model #(
    parameter SIZE_BITS = 16                // 64 KB
) (
    input  wire       cs_n,
    input  wire       sck,
    input  wire [3:0] sd_host,              // what the host puts on the lines ...
    input  wire [3:0] sd_host_oe,           // ... where it drives them
    input  wire       blank,                // 1: behave as an erased flash
    output wire [3:0] sd_seen               // the lines as a receiver sees them
);
    reg [7:0] bytes [0:(1 << SIZE_BITS) - 1];

    reg [1023:0] file;
    initial begin
        if ($value$plusargs("flash=%s", file))
            $readmemh(file, bytes);
    end

    wire [3:0] lines_in = (sd_host & sd_host_oe) | ~sd_host_oe;        // undriven lines read 1

    reg  [7:0]  command;
    reg  [5:0]  clocks;                     // SPI clocks since chip select fell
    reg  [23:0] address;
    reg         quad_enable = 1'b0;
    reg         write_allowed = 1'b0;
    reg         reading;                    // an EBh read is in its data phase
    reg  [24:0] nibbles_out;                // data nibbles put out so far in this read
    reg  [3:0]  drive;
    reg         driving;

    // The byte the next nibble comes from, and which half of it.
    wire [23:0] byte_address = address + nibbles_out[24:1];
    wire [7:0]  current      = blank ? 8'hFF : bytes[byte_address[SIZE_BITS-1:0]];

    always @(posedge sck or posedge cs_n) begin
        if (cs_n) begin
            clocks  <= 6'd0;
            reading <= 1'b0;
        end else begin
            if (clocks != 6'd63)
                clocks <= clocks + 6'd1;
            // The command: eight bits on SD0.
            if (clocks < 6'd8)
                command <= {command[6:0], lines_in[0]};
            // 50h: the next 31h may write.
            if (clocks == 6'd7 && {command[6:0], lines_in[0]} == 8'h50)
                write_allowed <= 1'b1;
            // 31h: its data byte's bit 1, the seventh bit after the command, is quad enable.
            if (command == 8'h31 && clocks == 6'd14 && write_allowed) begin
                quad_enable   <= lines_in[0];
                write_allowed <= 1'b0;
            end
            // EBh: six nibbles of address after the command, then two of mode and four dummy clocks.
            if (command == 8'hEB && quad_enable) begin
                if (clocks >= 6'd8 && clocks < 6'd14)
                    address <= {address[19:0], lines_in};
                if (clocks == 6'd19)
                    reading <= 1'b1;
            end
        end
    end

    // Outputs change when the clock falls: from the last dummy clock on, a nibble each time.
    always @(negedge sck or posedge cs_n) begin
        if (cs_n) begin
            driving     <= 1'b0;
            nibbles_out <= 25'd0;
        end else if (reading) begin
            driving     <= 1'b1;
            drive       <= nibbles_out[0] ? current[3:0] : current[7:4];
            nibbles_out <= nibbles_out + 25'd1;
        end
    end

    assign sd_seen = driving ? drive : lines_in;

endmodule

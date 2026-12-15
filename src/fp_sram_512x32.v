/*
 * The IHP 512 x 32 single-port SRAM macro (RM_IHPSG13_1P_512x32_c2_bm_bist), 16 kbit.
 *
 * For the chip this file only declares the macro's pins: the layout comes from the PDK, and the
 * flow places it (MACROS in src/config.json).  With FP_SRAM_MODEL defined it is a plain model of
 * the macro for the benches and the FPGA instead: a write and a registered read on the clock,
 * read data one clock after the address.  The design writes whole words and leaves the
 * built-in self-test port off, so the model ignores the bit mask and the test pins.
 */
`default_nettype none

`ifdef FP_SRAM_MODEL

module RM_IHPSG13_1P_512x32_c2_bm_bist (
    input  wire        A_CLK,
    input  wire        A_MEN,               // memory enable
    input  wire        A_WEN,               // write this clock
    input  wire        A_REN,               // read this clock: the data comes out after it
    input  wire [8:0]  A_ADDR,
    input  wire [31:0] A_DIN,
    input  wire        A_DLY,               // tied high (the macro's timing setting)
    output reg  [31:0] A_DOUT,
    input  wire [31:0] A_BM,                // bit mask: 1 = write this bit
    input  wire        A_BIST_CLK,
    input  wire        A_BIST_EN,
    input  wire        A_BIST_MEN,
    input  wire        A_BIST_WEN,
    input  wire        A_BIST_REN,
    input  wire [8:0]  A_BIST_ADDR,
    input  wire [31:0] A_BIST_DIN,
    input  wire [31:0] A_BIST_BM
);
    (* ram_style = "block" *)
    reg [31:0] words [0:511];

    always @(posedge A_CLK) begin
        if (A_MEN && A_WEN)
            words[A_ADDR] <= A_DIN;
        if (A_MEN && A_REN)
            A_DOUT <= words[A_ADDR];
    end

    wire _unused = &{A_DLY, A_BM, A_BIST_CLK, A_BIST_EN, A_BIST_MEN, A_BIST_WEN, A_BIST_REN,
                     A_BIST_ADDR, A_BIST_DIN, A_BIST_BM, 1'b0};

endmodule

`else

(* blackbox *)
module RM_IHPSG13_1P_512x32_c2_bm_bist (
    input  wire        A_CLK,
    input  wire        A_MEN,
    input  wire        A_WEN,
    input  wire        A_REN,
    input  wire [8:0]  A_ADDR,
    input  wire [31:0] A_DIN,
    input  wire        A_DLY,
    output wire [31:0] A_DOUT,
    input  wire [31:0] A_BM,
    input  wire        A_BIST_CLK,
    input  wire        A_BIST_EN,
    input  wire        A_BIST_MEN,
    input  wire        A_BIST_WEN,
    input  wire        A_BIST_REN,
    input  wire [8:0]  A_BIST_ADDR,
    input  wire [31:0] A_BIST_DIN,
    input  wire [31:0] A_BIST_BM
);
endmodule

`endif

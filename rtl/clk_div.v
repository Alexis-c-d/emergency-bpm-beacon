`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// clk_div.v - Genera pulsos (clock enables) de 1 ms y 1 s. Un solo reloj en todo
// el diseno. MS_CYCLES/SEC_MS son parametros para poder ESCALAR el tiempo en simulacion.
//   Real (50 MHz): MS_CYCLES = 50_000, SEC_MS = 1000
// -----------------------------------------------------------------------------
module clk_div #(
    parameter MS_CYCLES = 50_000,
    parameter SEC_MS    = 1000
)(
    input      clk,
    input      rst_n,
    output reg tick_ms,
    output reg tick_1s
);
    reg [15:0] c_ms, c_s;
    always @(posedge clk) begin
        tick_ms <= 1'b0;
        tick_1s <= 1'b0;
        if (!rst_n) begin
            c_ms <= 0; c_s <= 0;
        end else if (c_ms == MS_CYCLES-1) begin
            c_ms <= 0; tick_ms <= 1'b1;
            if (c_s == SEC_MS-1) begin c_s <= 0; tick_1s <= 1'b1; end
            else c_s <= c_s + 1'b1;
        end else c_ms <= c_ms + 1'b1;
    end
endmodule

`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// uart_tx.v - Transmisor UART 8N1. 'start' = pulso de 1 ciclo con 'data' valido.
// busy = 1 mientras se envia (incluye el bit de stop).
// -----------------------------------------------------------------------------
module uart_tx #(
    parameter CLK_HZ = 50_000_000,
    parameter BAUD   = 115_200
)(
    input            clk,
    input            rst_n,
    input            start,
    input      [7:0] data,
    output reg       busy,
    output reg       tx
);
    localparam CPB = CLK_HZ / BAUD;
    reg [15:0] cnt;
    reg [3:0]  idx;
    reg [9:0]  fr;

    always @(posedge clk) begin
        if (!rst_n) begin
            busy <= 1'b0; tx <= 1'b1; cnt <= 0; idx <= 0; fr <= 10'h3FF;
        end else if (!busy) begin
            if (start) begin
                fr <= {1'b1, data, 1'b0}; tx <= 1'b0; busy <= 1'b1; cnt <= 0; idx <= 0;
            end
        end else begin
            if (cnt == CPB-1) begin
                cnt <= 0;
                if (idx == 4'd9) begin busy <= 1'b0; tx <= 1'b1; end
                else begin
                    idx <= idx + 1'b1;
                    fr  <= {1'b1, fr[9:1]};
                    tx  <= fr[1];
                end
            end else cnt <= cnt + 1'b1;
        end
    end
endmodule

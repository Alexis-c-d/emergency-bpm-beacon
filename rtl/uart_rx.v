`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// uart_rx.v - Receptor UART 8N1 (muestreo a mitad de bit, sincronizador de 2 FF)
// valid = pulso de 1 ciclo cuando llega un byte correcto; frame_err = pulso si el
// bit de stop fue 0.
// -----------------------------------------------------------------------------
module uart_rx #(
    parameter CLK_HZ = 50_000_000,
    parameter BAUD   = 115_200
)(
    input            clk,
    input            rst_n,
    input            rx,
    output reg       valid,
    output reg [7:0] data,
    output reg       frame_err
);
    localparam CPB  = CLK_HZ / BAUD;
    localparam HALF = CPB / 2;
    localparam [1:0] IDLE=2'd0, START=2'd1, DATA=2'd2, STOP=2'd3;

    reg [1:0]  s;
    reg [1:0]  st;
    reg [15:0] cnt;
    reg [2:0]  bitn;
    reg [7:0]  sh;
    wire rx_s = s[1];

    always @(posedge clk) begin
        valid <= 1'b0; frame_err <= 1'b0;
        s <= {s[0], rx};
        if (!rst_n) begin
            s <= 2'b11; st <= IDLE; cnt <= 0; bitn <= 0; sh <= 0; data <= 0;
        end else case (st)
            IDLE:  if (!rx_s) begin cnt <= 0; st <= START; end
            START: if (cnt == HALF-1) begin
                       if (!rx_s) begin cnt <= 0; bitn <= 0; st <= DATA; end
                       else st <= IDLE;                       // falso arranque (ruido)
                   end else cnt <= cnt + 1'b1;
            DATA:  if (cnt == CPB-1) begin
                       cnt <= 0; sh <= {rx_s, sh[7:1]};
                       if (bitn == 3'd7) st <= STOP; else bitn <= bitn + 1'b1;
                   end else cnt <= cnt + 1'b1;
            STOP:  if (cnt == CPB-1) begin
                       cnt <= 0; st <= IDLE;
                       if (rx_s) begin valid <= 1'b1; data <= sh; end
                       else frame_err <= 1'b1;
                   end else cnt <= cnt + 1'b1;
        endcase
    end
endmodule

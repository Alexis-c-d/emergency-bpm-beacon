`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// seg7_bpm.v - Displays de 7 segmentos activos en BAJO (DE10-Lite)
//   HEX2:HEX0 = BPM en decimal (sin ceros a la izquierda)
//   HEX3      = nivel de alerta (0 normal / 1 alerta / 2 emergencia)
//   HEX5      = causa (0 ninguna, 1 sin pulso, 2 arritmia, 3 boton)
//   bit 7 de cada HEX = punto decimal (apagado = 1)
// -----------------------------------------------------------------------------
module seg7_bpm (
    input  [7:0] value,
    input  [3:0] level_digit,
    input  [3:0] cause_digit,
    output [7:0] hex0, hex1, hex2, hex3, hex4, hex5
);
    function [11:0] bin2bcd;           // double-dabble de 8 bits
        input [7:0] b;
        integer i;
        reg [19:0] s;
        begin
            s = 20'd0; s[7:0] = b;
            for (i = 0; i < 8; i = i + 1) begin
                if (s[11:8]  >= 5) s[11:8]  = s[11:8]  + 4'd3;
                if (s[15:12] >= 5) s[15:12] = s[15:12] + 4'd3;
                if (s[19:16] >= 5) s[19:16] = s[19:16] + 4'd3;
                s = s << 1;
            end
            bin2bcd = s[19:8];
        end
    endfunction

    function [6:0] dec7;               // {g,f,e,d,c,b,a}, 0 = encendido
        input [3:0] d;
        case (d)
            4'd0: dec7 = 7'b1000000;
            4'd1: dec7 = 7'b1111001;
            4'd2: dec7 = 7'b0100100;
            4'd3: dec7 = 7'b0110000;
            4'd4: dec7 = 7'b0011001;
            4'd5: dec7 = 7'b0010010;
            4'd6: dec7 = 7'b0000010;
            4'd7: dec7 = 7'b1111000;
            4'd8: dec7 = 7'b0000000;
            4'd9: dec7 = 7'b0010000;
            default: dec7 = 7'b1111111;
        endcase
    endfunction

    wire [11:0] bcd = bin2bcd(value);
    assign hex0 = {1'b1, dec7(bcd[3:0])};
    assign hex1 = {1'b1, (value >= 8'd10)  ? dec7(bcd[7:4])  : 7'b1111111};
    assign hex2 = {1'b1, (value >= 8'd100) ? dec7(bcd[11:8]) : 7'b1111111};
    assign hex3 = {1'b1, dec7(level_digit)};
    assign hex4 = 8'hFF;
    assign hex5 = {1'b1, dec7(cause_digit)};
endmodule

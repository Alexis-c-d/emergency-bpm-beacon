`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// button_gesture.v - Detector de gestos de un solo boton (entrada ya antirrebote)
//   click1 : UNA pulsacion corta (se confirma si no llega otra en DOUBLE_MS)
//   click2 : DOBLE pulsacion (2 pulsaciones cortas con menos de DOUBLE_MS entre ellas)
//   hold   : pulsacion LARGA (mantener HOLD_MS)  -> se emite al cumplirse el tiempo
// Todas son pulsos de 1 ciclo de reloj.
// -----------------------------------------------------------------------------
module button_gesture #(
    parameter DOUBLE_MS = 500,
    parameter HOLD_MS   = 2000
)(
    input      clk,
    input      rst_n,
    input      tick_ms,
    input      btn,          // nivel antirrebote, 1 = presionado
    output reg click1,
    output reg click2,
    output reg hold
);
    localparam [1:0] S_IDLE=2'd0, S_DOWN=2'd1, S_WAIT2=2'd2, S_REL=2'd3;
    reg [1:0]  st;
    reg [15:0] cnt;

    always @(posedge clk) begin
        click1 <= 1'b0; click2 <= 1'b0; hold <= 1'b0;
        if (!rst_n) begin
            st <= S_IDLE; cnt <= 0;
        end else case (st)
            S_IDLE:  if (btn) begin cnt <= 0; st <= S_DOWN; end
            S_DOWN:  begin
                if (!btn) begin cnt <= 0; st <= S_WAIT2; end            // solto: pulsacion corta
                else if (tick_ms) begin
                    if (cnt == HOLD_MS-1) begin hold <= 1'b1; st <= S_REL; end
                    else cnt <= cnt + 1'b1;
                end
            end
            S_WAIT2: begin
                if (btn) begin click2 <= 1'b1; st <= S_REL; end         // segunda pulsacion
                else if (tick_ms) begin
                    if (cnt == DOUBLE_MS-1) begin click1 <= 1'b1; st <= S_IDLE; end
                    else cnt <= cnt + 1'b1;
                end
            end
            S_REL:   if (!btn) st <= S_IDLE;                            // espera a soltar
            default: st <= S_IDLE;
        endcase
    end
endmodule

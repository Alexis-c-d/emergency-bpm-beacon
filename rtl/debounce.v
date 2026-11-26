`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// debounce.v - Sincronizador de 2 FF + antirrebote por contador (en ms)
// btn_in: boton crudo, activo en ALTO (1 = presionado). btn_clean: nivel filtrado.
// -----------------------------------------------------------------------------
module debounce #(
    parameter STABLE_MS = 20
)(
    input      clk,
    input      rst_n,
    input      tick_ms,
    input      btn_in,
    output reg btn_clean
);
    reg [1:0] s;
    reg [7:0] cnt;
    always @(posedge clk) begin
        if (!rst_n) begin
            s <= 2'b00; cnt <= 0; btn_clean <= 1'b0;
        end else begin
            s <= {s[0], btn_in};
            if (s[1] == btn_clean) cnt <= 0;
            else if (tick_ms) begin
                if (cnt == STABLE_MS-1) begin btn_clean <= s[1]; cnt <= 0; end
                else cnt <= cnt + 1'b1;
            end
        end
    end
endmodule

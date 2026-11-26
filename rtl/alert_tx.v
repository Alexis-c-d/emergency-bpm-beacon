`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// alert_tx.v - Frame builder + transmisor serie de alertas hacia el ESP32 (UART)
//   Trama (6 bytes): [0x7E][NIVEL][CAUSA][BPM][CONTADOR][CHK]
//   CHK = 0x7E ^ NIVEL ^ CAUSA ^ BPM ^ CONTADOR
// La trama se arma en UN ciclo de reloj. Si llega una peticion mientras se esta
// enviando otra, se guarda UNA pendiente (la mas reciente) y se envia despues.
// -----------------------------------------------------------------------------
module alert_tx #(
    parameter CLK_HZ = 50_000_000,
    parameter BAUD   = 115_200
)(
    input            clk,
    input            rst_n,
    input            req,
    input      [1:0] level,
    input      [7:0] cause,
    input      [7:0] bpm,
    output           tx,
    output reg       sent,        // pulso: termino de enviarse una trama
    output           busy
);
    localparam [2:0] S_IDLE=3'd0, S_LOAD=3'd1, S_GAP=3'd2, S_BUSY=3'd3;
    reg [2:0]  st;
    reg [47:0] fr;
    reg [2:0]  i;
    reg [7:0]  cnt;
    reg        pend;
    reg [1:0]  p_level;
    reg [7:0]  p_cause, p_bpm;
    reg        tx_start;
    reg [7:0]  tx_data;
    wire       tx_busy;

    uart_tx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) u_tx (
        .clk(clk), .rst_n(rst_n), .start(tx_start), .data(tx_data), .busy(tx_busy), .tx(tx));

    assign busy = (st != S_IDLE);

    function [47:0] build;
        input [1:0] lv; input [7:0] ca; input [7:0] bp; input [7:0] n;
        reg [7:0] chk;
        begin
            chk   = 8'h7E ^ {6'b0, lv} ^ ca ^ bp ^ n;
            build = {8'h7E, 6'b0, lv, ca, bp, n, chk};
        end
    endfunction

    always @(posedge clk) begin
        tx_start <= 1'b0; sent <= 1'b0;
        if (!rst_n) begin
            st <= S_IDLE; fr <= 0; i <= 0; cnt <= 0; pend <= 0;
            p_level <= 0; p_cause <= 0; p_bpm <= 0; tx_data <= 0;
        end else begin
            if (req) begin
                if (st == S_IDLE) begin
                    fr <= build(level, cause, bpm, cnt); cnt <= cnt + 1'b1; i <= 0; st <= S_LOAD;
                end else begin
                    pend <= 1'b1; p_level <= level; p_cause <= cause; p_bpm <= bpm;
                end
            end
            case (st)
            S_LOAD: if (!tx_busy) begin
                        tx_data <= fr[(47 - 8*i) -: 8]; tx_start <= 1'b1; st <= S_GAP;
                    end
            S_GAP:  st <= S_BUSY;                              // deja que uart_tx levante busy
            S_BUSY: if (!tx_busy) begin
                        if (i == 3'd5) begin
                            sent <= 1'b1;
                            if (pend) begin
                                pend <= 1'b0; fr <= build(p_level, p_cause, p_bpm, cnt);
                                cnt <= cnt + 1'b1; i <= 0; st <= S_LOAD;
                            end else st <= S_IDLE;
                        end else begin i <= i + 1'b1; st <= S_LOAD; end
                    end
            default: ;
            endcase
        end
    end
endmodule

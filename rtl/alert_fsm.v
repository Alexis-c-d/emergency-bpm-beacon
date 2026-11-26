`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// alert_fsm.v - FSM de alertas del usuario 1
//
//   IDLE  --(BPM anormal sostenido)--------------> ALERT      (causa 1 o 2)
//   IDLE  --(1 pulsacion)------------------------> ALERT      (causa 3 = manual)
//   IDLE  --(doble pulsacion)--------------------> EMERGENCY  (causa 3)
//   ALERT --(doble pulsacion)--------------------> EMERGENCY
//   ALERT --(ESCALATE_S sin cancelar)------------> EMERGENCY  (por si el usuario no puede)
//   ALERT --(pulsacion larga)--------------------> IDLE  + envia CLEAR
//   ALERT --(BPM se normaliza, causa 1/2)--------> IDLE  + envia CLEAR
//   EMERGENCY --(pulsacion larga)----------------> IDLE  + envia CLEAR
//   Tras cancelar hay REARM_S segundos en que el BPM anormal no vuelve a alertar
//   (los gestos del boton siempre funcionan).
//
// Niveles que se envian:  0 = CLEAR (todo bien)  1 = ALERT  2 = EMERGENCY
// Causas: 1 = sin pulso, 2 = arritmia, 3 = boton (manual)
// Mientras dura ALERT/EMERGENCY se reenvia cada REPEAT_S segundos.
// send_req es un pulso de 1 ciclo; send_level/send_cause son validos en ese ciclo.
// -----------------------------------------------------------------------------
module alert_fsm #(
    parameter ESCALATE_S = 30,
    parameter REPEAT_S   = 5,
    parameter REARM_S    = 20
)(
    input            clk,
    input            rst_n,
    input            tick_1s,
    input            anomaly_trig,
    input      [7:0] anomaly_type,
    input            click1,
    input            click2,
    input            hold,
    output reg       send_req,
    output reg [1:0] send_level,
    output reg [7:0] send_cause,
    output     [1:0] level_o,
    output     [7:0] cause_o
);
    localparam [1:0] IDLE=2'd0, ALERT=2'd1, EMERG=2'd2;
    reg [1:0] st;
    reg [7:0] cause;
    reg [7:0] esc_cnt, rep_cnt, cool_cnt;
    assign level_o = st;
    assign cause_o = (st == IDLE) ? 8'd0 : cause;

    always @(posedge clk) begin
        send_req <= 1'b0;
        if (!rst_n) begin
            st <= IDLE; cause <= 0; esc_cnt <= 0; rep_cnt <= 0; cool_cnt <= 0;
            send_level <= 0; send_cause <= 0;
        end else begin
            if (st == IDLE && tick_1s && cool_cnt != 0) cool_cnt <= cool_cnt - 1'b1;
            case (st)
            IDLE: begin
                if (click2) begin
                    st <= EMERG; cause <= 8'd3; rep_cnt <= 0;
                    send_req <= 1'b1; send_level <= 2'd2; send_cause <= 8'd3;
                end else if (click1) begin
                    st <= ALERT; cause <= 8'd3; esc_cnt <= 0; rep_cnt <= 0;
                    send_req <= 1'b1; send_level <= 2'd1; send_cause <= 8'd3;
                end else if (anomaly_trig && cool_cnt == 0) begin
                    st <= ALERT; cause <= anomaly_type; esc_cnt <= 0; rep_cnt <= 0;
                    send_req <= 1'b1; send_level <= 2'd1; send_cause <= anomaly_type;
                end
            end
            ALERT: begin
                if (click2) begin
                    st <= EMERG; rep_cnt <= 0;
                    send_req <= 1'b1; send_level <= 2'd2; send_cause <= cause;
                end else if (hold) begin
                    st <= IDLE; cool_cnt <= REARM_S;
                    send_req <= 1'b1; send_level <= 2'd0; send_cause <= cause;
                end else if (cause != 8'd3 && !anomaly_trig) begin     // se recupero solo
                    st <= IDLE; cool_cnt <= 0;
                    send_req <= 1'b1; send_level <= 2'd0; send_cause <= cause;
                end else if (tick_1s) begin
                    if (esc_cnt == ESCALATE_S-1) begin
                        st <= EMERG; rep_cnt <= 0;
                        send_req <= 1'b1; send_level <= 2'd2; send_cause <= cause;
                    end else begin
                        esc_cnt <= esc_cnt + 1'b1;
                        if (rep_cnt == REPEAT_S-1) begin
                            rep_cnt <= 0;
                            send_req <= 1'b1; send_level <= 2'd1; send_cause <= cause;
                        end else rep_cnt <= rep_cnt + 1'b1;
                    end
                end
            end
            EMERG: begin
                if (hold) begin
                    st <= IDLE; cool_cnt <= REARM_S;
                    send_req <= 1'b1; send_level <= 2'd0; send_cause <= cause;
                end else if (tick_1s) begin
                    if (rep_cnt == REPEAT_S-1) begin
                        rep_cnt <= 0;
                        send_req <= 1'b1; send_level <= 2'd2; send_cause <= cause;
                    end else rep_cnt <= rep_cnt + 1'b1;
                end
            end
            default: st <= IDLE;
            endcase
        end
    end
endmodule

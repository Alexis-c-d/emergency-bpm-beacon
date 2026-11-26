`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// heart_watchdog.v - Comparador de umbrales con persistencia (determinista)
// Se evalua cada muestra valida (1 por segundo):
//   no_pulse : bpm == 0  o  sensor_flag == 0
//   arritmia : bpm < BPM_LOW  o  bpm > BPM_HIGH (con pulso presente)
// anomaly_trig = 1 cuando la condicion se sostiene N muestras consecutivas.
// Una muestra normal reinicia el contador (evita falsas alarmas por ruido).
// Causa: 1 = sin pulso / paro, 2 = arritmia critica
// -----------------------------------------------------------------------------
module heart_watchdog #(
    parameter BPM_LOW  = 35,
    parameter BPM_HIGH = 180,
    parameter N_ASYS   = 5,
    parameter N_ARR    = 5
)(
    input            clk,
    input            rst_n,
    input            new_sample,
    input      [7:0] bpm,
    input            sensor_flag,
    output           anomaly_trig,
    output     [7:0] anomaly_type,
    output reg [7:0] last_bpm
);
    reg [7:0] c_asys, c_arr;
    wire asys = (bpm == 8'd0) || !sensor_flag;
    wire arr  = !asys && ((bpm < BPM_LOW) || (bpm > BPM_HIGH));

    always @(posedge clk) begin
        if (!rst_n) begin
            c_asys <= 0; c_arr <= 0; last_bpm <= 0;
        end else if (new_sample) begin
            last_bpm <= bpm;
            if (asys) begin if (c_asys != 8'hFF) c_asys <= c_asys + 1'b1; end else c_asys <= 0;
            if (arr)  begin if (c_arr  != 8'hFF) c_arr  <= c_arr  + 1'b1; end else c_arr  <= 0;
        end
    end

    wire asys_hit = (c_asys >= N_ASYS);
    wire arr_hit  = (c_arr  >= N_ARR);
    assign anomaly_trig = asys_hit | arr_hit;
    assign anomaly_type = asys_hit ? 8'd1 : 8'd2;
endmodule

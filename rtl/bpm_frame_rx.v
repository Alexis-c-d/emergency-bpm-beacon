`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// bpm_frame_rx.v - Decodifica las tramas de BPM que manda el ESP32 por UART
//   Trama (4 bytes):  [0x7E][BPM][STATUS][CHK]    CHK = 0x7E ^ BPM ^ STATUS
//   STATUS[0] = 1 -> lectura valida (dedo/contacto presente)
// - Trama correcta  -> new_sample (pulso), bpm, sensor_flag
// - Checksum malo   -> bad_frame (pulso) y se descarta
// - Si pasan >50 ms entre bytes de una trama a medias se re-sincroniza
// - link_lost = 1 si no llega ninguna trama valida en LINK_TIMEOUT_S segundos
// -----------------------------------------------------------------------------
module bpm_frame_rx #(
    parameter [7:0] SOF = 8'h7E,
    parameter LINK_TIMEOUT_S = 5
)(
    input            clk,
    input            rst_n,
    input            tick_ms,
    input            tick_1s,
    input            rx_valid,
    input      [7:0] rx_data,
    output reg       new_sample,
    output reg [7:0] bpm,
    output reg       sensor_flag,
    output reg       bad_frame,
    output reg       link_lost
);
    localparam [1:0] S_SOF=2'd0, S_BPM=2'd1, S_STAT=2'd2, S_CHK=2'd3;
    reg [1:0] st;
    reg [7:0] bpm_t, stat_t;
    reg [7:0] gap;
    reg [7:0] link_cnt;

    always @(posedge clk) begin
        new_sample <= 1'b0; bad_frame <= 1'b0;
        if (!rst_n) begin
            st <= S_SOF; bpm_t <= 0; stat_t <= 0; gap <= 0; link_cnt <= 0;
            bpm <= 0; sensor_flag <= 0; link_lost <= 1'b0;
        end else begin
            // timeout entre bytes
            if (rx_valid) gap <= 0;
            else if (tick_ms && st != S_SOF) begin
                if (gap == 8'd50) begin st <= S_SOF; gap <= 0; end
                else gap <= gap + 1'b1;
            end
            // timeout de enlace
            if (tick_1s) begin
                if (link_cnt >= LINK_TIMEOUT_S) link_lost <= 1'b1;
                else link_cnt <= link_cnt + 1'b1;
            end
            // maquina de recepcion
            if (rx_valid) case (st)
                S_SOF:  if (rx_data == SOF) st <= S_BPM;
                S_BPM:  begin bpm_t  <= rx_data; st <= S_STAT; end
                S_STAT: begin stat_t <= rx_data; st <= S_CHK;  end
                S_CHK:  begin
                    st <= S_SOF;
                    if (rx_data == (SOF ^ bpm_t ^ stat_t)) begin
                        bpm <= bpm_t; sensor_flag <= stat_t[0];
                        new_sample <= 1'b1; link_cnt <= 0; link_lost <= 1'b0;
                    end else bad_frame <= 1'b1;
                end
            endcase
        end
    end
endmodule

`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// alarm_core.v - Nucleo digital del usuario 1 (sin pines especificos de placa)
//
//  ESP32 --UART--> uart_rx -> bpm_frame_rx -> (mux SW) -> heart_watchdog --\
//                                                                           alert_fsm -> alert_tx -> uart_tx --UART--> ESP32
//  boton -> debounce -> button_gesture (click1 / click2 / hold) ------------/
// -----------------------------------------------------------------------------
module alarm_core #(
    parameter CLK_HZ      = 50_000_000,
    parameter BAUD        = 115_200,
    parameter MS_CYCLES   = 50_000,
    parameter SEC_MS      = 1000,
    parameter DEBOUNCE_MS = 20,
    parameter DOUBLE_MS   = 500,
    parameter HOLD_MS     = 2000,
    parameter BPM_LOW     = 35,
    parameter BPM_HIGH    = 180,
    parameter N_ASYS      = 5,
    parameter N_ARR       = 5,
    parameter ESCALATE_S  = 30,
    parameter REPEAT_S    = 5,
    parameter REARM_S     = 20,
    parameter LINK_TIMEOUT_S = 5
)(
    input         clk,
    input         rst_n_in,       // reset asincrono, activo en bajo
    input         btn_raw,        // boton del usuario, activo en ALTO (1 = presionado)
    input         uart_rx_pin,    // desde ESP32 TX
    output        uart_tx_pin,    // hacia ESP32 RX
    input         sw_override,    // 1 = ignora la UART y usa sw_bpm / sw_valid (depuracion)
    input         sw_valid,
    input  [7:0]  sw_bpm,
    // estado / depuracion
    output [1:0]  level,
    output [7:0]  cause,
    output [7:0]  bpm,
    output        sensor_flag,
    output        anomaly_trig,
    output        link_lost,
    output        bad_frame,
    output        new_sample,
    output        tx_sent,
    output        click1,
    output        click2,
    output        hold,
    output        btn_clean
);
    // reset sincronizado
    reg [1:0] rs;
    always @(posedge clk or negedge rst_n_in)
        if (!rst_n_in) rs <= 2'b00; else rs <= {rs[0], 1'b1};
    wire rst_n = rs[1];

    wire tick_ms, tick_1s;
    clk_div #(.MS_CYCLES(MS_CYCLES), .SEC_MS(SEC_MS)) u_div (
        .clk(clk), .rst_n(rst_n), .tick_ms(tick_ms), .tick_1s(tick_1s));

    // ---------------- entrada de BPM por UART
    wire       rx_valid, rx_ferr;
    wire [7:0] rx_data;
    uart_rx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) u_rx (
        .clk(clk), .rst_n(rst_n), .rx(uart_rx_pin),
        .valid(rx_valid), .data(rx_data), .frame_err(rx_ferr));

    wire       u_new;
    wire [7:0] u_bpm;
    wire       u_flag;
    bpm_frame_rx #(.LINK_TIMEOUT_S(LINK_TIMEOUT_S)) u_frame (
        .clk(clk), .rst_n(rst_n), .tick_ms(tick_ms), .tick_1s(tick_1s),
        .rx_valid(rx_valid), .rx_data(rx_data),
        .new_sample(u_new), .bpm(u_bpm), .sensor_flag(u_flag),
        .bad_frame(bad_frame), .link_lost(link_lost));

    // mux: UART o switches (modo depuracion)
    assign new_sample  = sw_override ? tick_1s : u_new;
    assign bpm         = sw_override ? sw_bpm  : u_bpm;
    assign sensor_flag = sw_override ? sw_valid : u_flag;

    // ---------------- watchdog
    wire [7:0] anomaly_type, last_bpm;
    heart_watchdog #(.BPM_LOW(BPM_LOW), .BPM_HIGH(BPM_HIGH), .N_ASYS(N_ASYS), .N_ARR(N_ARR)) u_wd (
        .clk(clk), .rst_n(rst_n), .new_sample(new_sample), .bpm(bpm), .sensor_flag(sensor_flag),
        .anomaly_trig(anomaly_trig), .anomaly_type(anomaly_type), .last_bpm(last_bpm));

    // ---------------- boton: antirrebote + gestos
    debounce #(.STABLE_MS(DEBOUNCE_MS)) u_deb (
        .clk(clk), .rst_n(rst_n), .tick_ms(tick_ms), .btn_in(btn_raw), .btn_clean(btn_clean));
    button_gesture #(.DOUBLE_MS(DOUBLE_MS), .HOLD_MS(HOLD_MS)) u_gest (
        .clk(clk), .rst_n(rst_n), .tick_ms(tick_ms), .btn(btn_clean),
        .click1(click1), .click2(click2), .hold(hold));

    // ---------------- FSM de alertas
    wire       send_req;
    wire [1:0] send_level;
    wire [7:0] send_cause;
    alert_fsm #(.ESCALATE_S(ESCALATE_S), .REPEAT_S(REPEAT_S), .REARM_S(REARM_S)) u_fsm (
        .clk(clk), .rst_n(rst_n), .tick_1s(tick_1s),
        .anomaly_trig(anomaly_trig), .anomaly_type(anomaly_type),
        .click1(click1), .click2(click2), .hold(hold),
        .send_req(send_req), .send_level(send_level), .send_cause(send_cause),
        .level_o(level), .cause_o(cause));

    // ---------------- trama de alerta hacia el ESP32
    alert_tx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) u_atx (
        .clk(clk), .rst_n(rst_n), .req(send_req), .level(send_level), .cause(send_cause),
        .bpm(last_bpm), .tx(uart_tx_pin), .sent(tx_sent), .busy());
endmodule

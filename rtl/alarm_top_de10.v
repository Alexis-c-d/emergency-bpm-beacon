`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// alarm_top_de10.v - Top-level para la tarjeta Terasic DE10-Lite (MAX 10)
//
// Los nombres de los puertos coinciden con los del archivo oficial de Terasic
// (DE10_Lite_Default.qsf), asi puedes importar ese QSF y los pines se asignan solos.
//
//  KEY[0]  : RESET (activo en bajo)
//  KEY[1]  : BOTON DEL USUARIO 1  (1 click = alerta manual, 2 clicks = EMERGENCIA,
//                                   mantener 2 s = CANCELAR)
//  SW[9]   : 1 = modo depuracion (ignora el ESP32 y usa SW[8:0] como BPM/valid)
//  SW[8]   : (modo depuracion) lectura valida
//  SW[7:0] : (modo depuracion) BPM en binario
//  ARDUINO_IO[0] = RX de la FPGA  <- TX2 (GPIO17) del ESP32 transmisor
//  ARDUINO_IO[1] = TX de la FPGA  -> RX2 (GPIO16) del ESP32 transmisor
//  HEX2:HEX0 = BPM    HEX3 = nivel (0/1/2)    HEX5 = causa (1 sin pulso, 2 arritmia, 3 boton)
//  LEDR0 alerta (nivel>=1)   LEDR1 emergencia (nivel 2)   LEDR2 enlace UART perdido
//  LEDR3 llego trama BPM     LEDR4 trama enviada al ESP32 LEDR5 BPM anormal sostenido
//  LEDR6 click1  LEDR7 click2  LEDR8 hold   LEDR9 boton (nivel filtrado)
// -----------------------------------------------------------------------------
module alarm_top_de10 (
    input         MAX10_CLK1_50,
    input  [1:0]  KEY,
    input  [9:0]  SW,
    output [9:0]  LEDR,
    output [7:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5,
    inout  [15:0] ARDUINO_IO
);
    wire uart_tx_pin;
    assign ARDUINO_IO[0]    = 1'bz;            // RX: entrada
    assign ARDUINO_IO[1]    = uart_tx_pin;     // TX: salida
    assign ARDUINO_IO[15:2] = {14{1'bz}};
    wire uart_rx_pin = ARDUINO_IO[0];

    wire [1:0] level;
    wire [7:0] cause, bpm;
    wire sensor_flag, anomaly_trig, link_lost, bad_frame, new_sample, tx_sent;
    wire click1, click2, hold, btn_clean;

    alarm_core #(
        .CLK_HZ(50_000_000), .BAUD(115_200),
        .MS_CYCLES(50_000), .SEC_MS(1000),
        .DEBOUNCE_MS(20), .DOUBLE_MS(500), .HOLD_MS(2000),
        .BPM_LOW(35), .BPM_HIGH(180), .N_ASYS(5), .N_ARR(5),
        .ESCALATE_S(30), .REPEAT_S(5), .REARM_S(20), .LINK_TIMEOUT_S(5)
    ) core (
        .clk(MAX10_CLK1_50), .rst_n_in(KEY[0]), .btn_raw(~KEY[1]),
        .uart_rx_pin(uart_rx_pin), .uart_tx_pin(uart_tx_pin),
        .sw_override(SW[9]), .sw_valid(SW[8]), .sw_bpm(SW[7:0]),
        .level(level), .cause(cause), .bpm(bpm), .sensor_flag(sensor_flag),
        .anomaly_trig(anomaly_trig), .link_lost(link_lost), .bad_frame(bad_frame),
        .new_sample(new_sample), .tx_sent(tx_sent),
        .click1(click1), .click2(click2), .hold(hold), .btn_clean(btn_clean));

    // estiramiento de pulsos para poder verlos en los LEDs (~0.17 s)
    reg [23:0] st_rx, st_tx, st_c1, st_c2, st_h;
    always @(posedge MAX10_CLK1_50) begin
        if (new_sample) st_rx <= 24'h7FFFFF; else if (st_rx != 0) st_rx <= st_rx - 1'b1;
        if (tx_sent)    st_tx <= 24'h7FFFFF; else if (st_tx != 0) st_tx <= st_tx - 1'b1;
        if (click1)     st_c1 <= 24'hFFFFFF; else if (st_c1 != 0) st_c1 <= st_c1 - 1'b1;
        if (click2)     st_c2 <= 24'hFFFFFF; else if (st_c2 != 0) st_c2 <= st_c2 - 1'b1;
        if (hold)       st_h  <= 24'hFFFFFF; else if (st_h  != 0) st_h  <= st_h  - 1'b1;
    end

    assign LEDR[0] = (level != 2'd0);
    assign LEDR[1] = (level == 2'd2);
    assign LEDR[2] = link_lost;
    assign LEDR[3] = (st_rx != 0);
    assign LEDR[4] = (st_tx != 0);
    assign LEDR[5] = anomaly_trig;
    assign LEDR[6] = (st_c1 != 0);
    assign LEDR[7] = (st_c2 != 0);
    assign LEDR[8] = (st_h  != 0);
    assign LEDR[9] = btn_clean;

    seg7_bpm u_seg (
        .value(bpm), .level_digit({2'b00, level}), .cause_digit(cause[3:0]),
        .hex0(HEX0), .hex1(HEX1), .hex2(HEX2), .hex3(HEX3), .hex4(HEX4), .hex5(HEX5));
endmodule

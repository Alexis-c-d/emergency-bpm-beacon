`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// Prueba de SISTEMA: modelo del ESP32 transmisor (UART) + nucleo FPGA completo.
// Tiempo ESCALADO:  1 "ms" = 1 us de simulacion,  1 "segundo" = 1 ms de simulacion,
//                   UART a 1 Mbaud (en la placa real es 115200).
// El "ESP32" manda una trama de BPM cada "segundo" y decodifica las tramas de alerta
// que le manda la FPGA (las mismas que reenviaria por ESP-NOW).
// -----------------------------------------------------------------------------
module tb_system;
    localparam BIT_NS = 1000;                       // 1 Mbaud

    reg clk = 0; always #10 clk = ~clk;             // 50 MHz
    reg rst_n = 0, btn = 0;

    // ---------------- "ESP32" -> FPGA
    reg  esp_tx_line = 1;                           // lo que ve la FPGA en su RX
    reg  [7:0] bpm_val  = 8'd75;
    reg        flag_val = 1'b1;
    reg        esp_run  = 1'b1;                     // 0 = el ESP32 deja de mandar tramas
    reg        sw_override = 0, sw_valid = 0; reg [7:0] sw_bpm = 0;

    task uart_byte(input [7:0] b);
        integer k;
        begin
            esp_tx_line = 0; #(BIT_NS);
            for (k = 0; k < 8; k = k + 1) begin esp_tx_line = b[k]; #(BIT_NS); end
            esp_tx_line = 1; #(BIT_NS);
        end
    endtask
    task send_frame(input [7:0] bpm, input [7:0] stat, input [7:0] chk);
        begin uart_byte(8'h7E); uart_byte(bpm); uart_byte(stat); uart_byte(chk); end
    endtask
    // un BPM cada "segundo" (1 ms) mientras esp_run=1
    always begin
        #1_000_000;
        if (esp_run) send_frame(bpm_val, {7'b0, flag_val}, 8'h7E ^ bpm_val ^ {7'b0, flag_val});
    end

    // ---------------- FPGA
    wire fpga_tx;
    wire [1:0] level; wire [7:0] cause, bpm;
    wire sensor_flag, anomaly_trig, link_lost, bad_frame, new_sample, tx_sent;
    wire click1, click2, hold, btn_clean;

    alarm_core #(
        .CLK_HZ(50_000_000), .BAUD(1_000_000), .MS_CYCLES(50), .SEC_MS(1000),
        .DEBOUNCE_MS(20), .DOUBLE_MS(500), .HOLD_MS(2000),
        .BPM_LOW(35), .BPM_HIGH(180), .N_ASYS(3), .N_ARR(3),
        .ESCALATE_S(8), .REPEAT_S(3), .REARM_S(6), .LINK_TIMEOUT_S(3)
    ) dut (
        .clk(clk), .rst_n_in(rst_n), .btn_raw(btn),
        .uart_rx_pin(esp_tx_line), .uart_tx_pin(fpga_tx),
        .sw_override(sw_override), .sw_valid(sw_valid), .sw_bpm(sw_bpm),
        .level(level), .cause(cause), .bpm(bpm), .sensor_flag(sensor_flag),
        .anomaly_trig(anomaly_trig), .link_lost(link_lost), .bad_frame(bad_frame),
        .new_sample(new_sample), .tx_sent(tx_sent),
        .click1(click1), .click2(click2), .hold(hold), .btn_clean(btn_clean));

    // ---------------- "ESP32" <- FPGA : decodificador de tramas de alerta
    wire       m_valid; wire [7:0] m_data;
    uart_rx #(.CLK_HZ(50_000_000), .BAUD(1_000_000)) mon (
        .clk(clk), .rst_n(rst_n), .rx(fpga_tx), .valid(m_valid), .data(m_data), .frame_err());
    reg [7:0] fb [0:5]; integer fi = 0, nfr = 0, nbad = 0;
    reg [1:0] fl_lv  [0:127];
    reg [7:0] fl_ca  [0:127];
    reg [7:0] fl_bpm [0:127];
    reg [7:0] fl_cnt [0:127];
    always @(posedge clk) if (m_valid) begin
        if (fi == 0 && m_data != 8'h7E) begin end                 // espera SOF
        else begin
            fb[fi] = m_data; fi = fi + 1;
            if (fi == 6) begin
                fi = 0;
                if ((8'h7E ^ fb[1] ^ fb[2] ^ fb[3] ^ fb[4]) == fb[5]) begin
                    fl_lv[nfr] = fb[1][1:0]; fl_ca[nfr] = fb[2]; fl_bpm[nfr] = fb[3]; fl_cnt[nfr] = fb[4];
                    nfr = nfr + 1;
                end else nbad = nbad + 1;
            end
        end
    end

    // ---------------- utilidades
    integer errors = 0;
    reg seen_bad;
    always @(posedge clk) if (bad_frame) seen_bad <= 1;

    task sec(input integer n); begin #(n * 1_000_000); end endtask
    task press(input integer us); begin btn = 1; #(us * 1000); btn = 0; end endtask
    task gap(input integer us);   begin #(us * 1000); end endtask
    task do_click1; begin press(100); gap(700); end endtask             // 1 click + ventana de doble click
    task do_click2; begin press(100); gap(150); press(100); gap(100); end endtask
    task do_hold;   begin press(2600); gap(100); end endtask
    task check(input cond, input [1023:0] msg);
        begin
            if (cond) $display("  PASS: %0s", msg);
            else begin errors = errors + 1; $display("  FAIL: %0s", msg); end
        end
    endtask
    task expect_frame(input integer idx, input [1:0] lv, input [7:0] ca, input [1023:0] msg);
        begin
            if (nfr > idx && fl_lv[idx] === lv && fl_ca[idx] === ca)
                $display("  PASS: %0s  -> trama #%0d recibida: nivel=%0d causa=%0d BPM=%0d cont=%0d", msg, idx, fl_lv[idx], fl_ca[idx], fl_bpm[idx], fl_cnt[idx]);
            else begin errors = errors + 1;
                $display("  FAIL: %0s  (nfr=%0d idx=%0d lv=%0d ca=%0d, esperado lv=%0d ca=%0d)", msg, nfr, idx, fl_lv[idx], fl_ca[idx], lv, ca); end
        end
    endtask

    integer base;
    initial begin
`ifdef DUMP
        $dumpfile("tb_system.vcd"); $dumpvars(0, tb_system);
`endif
        seen_bad = 0;
        #200; rst_n = 1;

        $display("\n[T0] Pulso normal 75 BPM durante 6 s");
        sec(6);
        check(nfr == 0 && level == 0, "sin alertas y nivel 0");
        check(bpm == 75 && sensor_flag, "la FPGA recibio BPM=75 por UART");
        check(!link_lost, "enlace UART activo");

        $display("\n[T1] Trama con checksum incorrecto (BPM=0 falso) se descarta");
        esp_run = 0; #200_000;
        send_frame(8'd0, 8'd0, 8'h00);
        #200_000;
        check(seen_bad, "bad_frame detectado");
        check(bpm == 75, "el BPM NO cambio (se ignoro la trama mala)");
        esp_run = 1; sec(2);

        $display("\n[T2] Glitch: 2 s sin pulso (N_ASYS=3) -> NO hay falsa alarma");
        bpm_val = 0; flag_val = 0; sec(2); bpm_val = 72; flag_val = 1; sec(5);
        check(nfr == 0 && level == 0, "ninguna alerta enviada");

        $display("\n[T3] Sin pulso sostenido: ALERT -> reenvio -> escalamiento -> hold (cancelar) -> rearme");
        base = nfr; bpm_val = 0; flag_val = 0;
        wait (nfr > base); sec(1);
        expect_frame(base, 2'd1, 8'd1, "ALERT por falta de pulso");
        check(fl_bpm[base] == 8'd0, "la trama lleva el BPM actual (0)");
        wait (level == 2); sec(1);
        expect_frame(nfr-1, 2'd2, 8'd1, "escalamiento automatico a EMERGENCY (el usuario no respondio)");
        do_hold; sec(2);
        expect_frame(nfr-1, 2'd0, 8'd1, "pulsacion larga -> CLEAR");
        check(level == 0, "FSM en IDLE");
        base = nfr; sec(2);
        check(nfr == base, "durante el rearme (6 s) NO alerta aunque siga sin pulso");
        sec(5);
        check(nfr > base, "pasado el rearme vuelve a alertar");
        bpm_val = 75; flag_val = 1; sec(2);
        check(level == 0, "al normalizarse el pulso, la alerta se cancela sola");
        check(fl_lv[nfr-1] == 0, "...y se envio CLEAR");

        $display("\n[T4] Taquicardia (200 BPM) -> ALERT causa 2; doble click -> EMERGENCY; hold -> CLEAR");
        sec(7); base = nfr; bpm_val = 200; flag_val = 1;
        wait (nfr > base); sec(1);
        expect_frame(base, 2'd1, 8'd2, "ALERT por arritmia");
        check(fl_bpm[base] == 8'd200, "la trama lleva BPM=200");
        do_click2; sec(1);
        expect_frame(nfr-1, 2'd2, 8'd2, "doble click -> EMERGENCY");
        do_hold; sec(1);
        expect_frame(nfr-1, 2'd0, 8'd2, "hold -> CLEAR");
        bpm_val = 75; sec(8);

        $display("\n[T5] Boton manual: 1 click = ALERT, doble click = EMERGENCY, hold = CLEAR");
        check(level == 0, "arranca en IDLE");
        base = nfr; do_click1; sec(1);
        expect_frame(base, 2'd1, 8'd3, "1 click -> ALERT manual (causa 3)");
        do_click2; sec(1);
        expect_frame(nfr-1, 2'd2, 8'd3, "doble click -> EMERGENCY (causa 3)");
        do_hold; sec(1);
        expect_frame(nfr-1, 2'd0, 8'd3, "hold -> CLEAR");

        $display("\n[T6] Doble click directo desde IDLE -> EMERGENCY");
        base = nfr; do_click2; sec(1);
        expect_frame(base, 2'd2, 8'd3, "doble click desde reposo");
        do_hold; sec(1);

        $display("\n[T7] Rebotes mecanicos del boton (antirrebote)");
        base = nfr;
        btn = 1; #2000; btn = 0; #3000; btn = 1; #1500; btn = 0; #2500; btn = 1; #1000; btn = 0; #2000;   // rebotes < 20 us
        btn = 1; #100_000; btn = 0; #1000;                                                                  // pulsacion real
        gap(800); sec(1);
        expect_frame(base, 2'd1, 8'd3, "los rebotes cuentan como UNA sola pulsacion (click simple)");
        check(nfr == base + 1, "y no se generaron tramas extra");
        do_hold; sec(1);

        $display("\n[T8] Enlace UART perdido -> LED/flag, sin falsa emergencia");
        sec(3); base = nfr; esp_run = 0; sec(6);
        check(link_lost, "link_lost = 1");
        check(nfr == base && level == 0, "perdida de enlace NO dispara alertas");
        esp_run = 1; sec(2);
        check(!link_lost, "link_lost se limpia al volver las tramas");

        $display("\n[T9] Modo depuracion con switches (sin ESP32): SW9=1, BPM=0 -> ALERT");
        sec(2); esp_run = 0; base = nfr;
        sw_override = 1; sw_valid = 0; sw_bpm = 8'd0;
        wait (nfr > base); sec(1);
        expect_frame(base, 2'd1, 8'd1, "alerta generada solo con switches");
        sw_override = 1; sw_valid = 1; sw_bpm = 8'd70; sec(2);
        check(level == 0, "BPM=70 por switches -> se cancela");
        sw_override = 0;

        $display("\n[T10] Contador de tramas incrementa y checksum correcto");
        check(nbad == 0, "ninguna trama FPGA->ESP32 llego con checksum malo");
        check(fl_cnt[1] == fl_cnt[0] + 1, "contador de paquetes consecutivo");

        $display("\n=========================================================");
        if (errors == 0) $display(" TB SISTEMA: TODAS LAS PRUEBAS PASARON  (%0d tramas de alerta decodificadas)", nfr);
        else             $display(" TB SISTEMA: %0d ERRORES", errors);
        $display("=========================================================");
        $finish;
    end
    initial begin #600_000_000; $display("TIMEOUT GLOBAL"); $finish; end
endmodule

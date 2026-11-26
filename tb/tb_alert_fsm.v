`timescale 1ns/1ps
// Prueba unitaria de la FSM de alertas. 1 "segundo" = 20 us de simulacion (1000 ciclos).
module tb_alert_fsm;
    reg clk = 0, rst_n = 0;
    always #10 clk = ~clk;

    reg [9:0] c = 0; reg tick_1s = 0;
    always @(posedge clk) begin tick_1s <= 0; if (c == 999) begin c <= 0; tick_1s <= 1; end else c <= c + 1; end

    reg anomaly = 0; reg [7:0] atype = 8'd1;
    reg click1 = 0, click2 = 0, hold = 0;
    wire send_req; wire [1:0] send_level; wire [7:0] send_cause; wire [1:0] level; wire [7:0] cause_o;

    alert_fsm #(.ESCALATE_S(6), .REPEAT_S(2), .REARM_S(4)) dut (
        .clk(clk), .rst_n(rst_n), .tick_1s(tick_1s),
        .anomaly_trig(anomaly), .anomaly_type(atype),
        .click1(click1), .click2(click2), .hold(hold),
        .send_req(send_req), .send_level(send_level), .send_cause(send_cause),
        .level_o(level), .cause_o(cause_o));

    // registro de lo enviado
    integer n = 0, errors = 0;
    reg [1:0] log_lv [0:63];
    reg [7:0] log_ca [0:63];
    always @(posedge clk) if (send_req) begin log_lv[n] = send_level; log_ca[n] = send_cause; n = n + 1; end

    task sec(input integer k); begin #(k * 20_000); end endtask
    task pulse_click1; begin @(posedge clk); click1 <= 1; @(posedge clk); click1 <= 0; end endtask
    task pulse_click2; begin @(posedge clk); click2 <= 1; @(posedge clk); click2 <= 0; end endtask
    task pulse_hold;   begin @(posedge clk); hold   <= 1; @(posedge clk); hold   <= 0; end endtask
    task expect_last(input integer idx, input [1:0] lv, input [7:0] ca, input [1023:0] name);
        begin
            if (n > idx && log_lv[idx] === lv && log_ca[idx] === ca) $display("  PASS: %0s  (envio #%0d: nivel=%0d causa=%0d)", name, idx, lv, ca);
            else begin errors = errors + 1; $display("  FAIL: %0s  (envio #%0d: n=%0d lv=%0d ca=%0d, esperado lv=%0d ca=%0d)", name, idx, n, log_lv[idx], log_ca[idx], lv, ca); end
        end
    endtask
    task expect_level(input [1:0] lv, input [1023:0] name);
        begin
            if (level === lv) $display("  PASS: %0s  (nivel=%0d)", name, level);
            else begin errors = errors + 1; $display("  FAIL: %0s  nivel=%0d esperado=%0d", name, level, lv); end
        end
    endtask

    integer base;
    initial begin
        #200; rst_n = 1; sec(2);

        $display("\n[FSM-1] BPM anormal (sin pulso) -> ALERT, reenvio, cancelacion con hold, rearme");
        base = n; anomaly = 1; atype = 8'd1; sec(1);
        expect_last(base, 2'd1, 8'd1, "alerta por falta de pulso"); expect_level(2'd1, "estado ALERT");
        sec(3);
        if (n >= base + 2 && log_lv[base+1] == 2'd1) $display("  PASS: reenvio periodico de ALERT"); else begin errors = errors + 1; $display("  FAIL: sin reenvio (n=%0d)", n); end
        pulse_hold; sec(1);
        expect_last(n-1, 2'd0, 8'd1, "hold envia CLEAR"); expect_level(2'd0, "vuelve a IDLE");
        base = n; sec(2);
        if (n == base) $display("  PASS: dentro de REARM_S NO vuelve a alertar aunque el BPM siga anormal"); else begin errors = errors + 1; $display("  FAIL: alerto durante el rearme"); end
        sec(4);
        expect_last(base, 2'd1, 8'd1, "pasado el rearme vuelve a alertar");

        $display("\n[FSM-2] Escalamiento automatico a EMERGENCY (usuario no responde)");
        base = n; sec(7);
        if (n > base && log_lv[n-1] == 2'd2 || level == 2'd2) $display("  PASS: llego a nivel 2 (nivel=%0d)", level); else begin errors = errors + 1; $display("  FAIL: no escalo"); end
        expect_level(2'd2, "estado EMERGENCY");
        base = n; sec(5);
        if (n >= base + 2 && log_lv[n-1] == 2'd2) $display("  PASS: reenvia EMERGENCY periodicamente"); else begin errors = errors + 1; $display("  FAIL: no reenvia EMERGENCY (n=%0d base=%0d)", n, base); end
        pulse_hold; sec(1);
        expect_last(n-1, 2'd0, 8'd1, "hold en EMERGENCY envia CLEAR"); expect_level(2'd0, "IDLE");

        $display("\n[FSM-3] Recuperacion automatica cuando el BPM se normaliza");
        anomaly = 0; sec(6);                          // vence el rearme
        base = n; anomaly = 1; atype = 8'd2; sec(1);
        expect_last(base, 2'd1, 8'd2, "alerta por arritmia (causa 2)");
        anomaly = 0; sec(1);
        expect_last(n-1, 2'd0, 8'd2, "BPM normal -> CLEAR automatico"); expect_level(2'd0, "IDLE");

        $display("\n[FSM-4] Doble click en ALERT -> EMERGENCY inmediata");
        sec(1); base = n; anomaly = 1; atype = 8'd1; sec(1);
        pulse_click2; sec(1);
        expect_last(n-1, 2'd2, 8'd1, "click2 escala a nivel 2"); expect_level(2'd2, "EMERGENCY");
        pulse_hold; sec(1); anomaly = 0; sec(6);

        $display("\n[FSM-5] Alerta manual (1 click) y emergencia manual (doble click)");
        base = n; pulse_click1; sec(1);
        expect_last(base, 2'd1, 8'd3, "click1 en IDLE -> ALERT manual (causa 3)");
        sec(3);
        if (level == 2'd1) $display("  PASS: la alerta manual NO se auto-cancela por BPM normal"); else begin errors = errors + 1; $display("  FAIL: se cancelo sola"); end
        pulse_click2; sec(1);
        expect_last(n-1, 2'd2, 8'd3, "click2 -> EMERGENCY (causa 3)");
        pulse_hold; sec(1); expect_level(2'd0, "hold -> IDLE");
        base = n; pulse_click2; sec(1);
        expect_last(base, 2'd2, 8'd3, "click2 directo desde IDLE -> EMERGENCY");
        pulse_hold; sec(1);

        $display("\n[FSM-6] Un click NO cancela una alerta (solo hold cancela)");
        anomaly = 0; sec(6); base = n; anomaly = 1; atype = 8'd1; sec(1);
        pulse_click1; sec(1);
        expect_level(2'd1, "click1 durante ALERT no la cancela");
        pulse_hold; sec(1); anomaly = 0;

        $display("\n=========================================================");
        if (errors == 0) $display(" TB FSM: TODAS LAS PRUEBAS PASARON");
        else             $display(" TB FSM: %0d ERRORES", errors);
        $display("=========================================================");
        $finish;
    end
    initial begin #50_000_000; $display("TIMEOUT"); $finish; end
endmodule

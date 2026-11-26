`timescale 1ns/1ps
// Prueba unitaria del detector de gestos (click / doble click / pulsacion larga).
// Tiempo escalado: 1 "ms" = 1 us de simulacion (tick_ms cada 50 ciclos de 20 ns).
module tb_button_gesture;
    reg clk = 0, rst_n = 0;
    always #10 clk = ~clk;

    reg [5:0] c = 0; reg tick_ms = 0;
    always @(posedge clk) begin tick_ms <= 0; if (c == 49) begin c <= 0; tick_ms <= 1; end else c <= c + 1; end

    reg btn = 0;
    wire click1, click2, hold;
    button_gesture #(.DOUBLE_MS(500), .HOLD_MS(2000)) dut (
        .clk(clk), .rst_n(rst_n), .tick_ms(tick_ms), .btn(btn), .click1(click1), .click2(click2), .hold(hold));

    integer n1 = 0, n2 = 0, nh = 0, errors = 0;
    always @(posedge clk) begin
        if (click1) n1 = n1 + 1;
        if (click2) n2 = n2 + 1;
        if (hold)   nh = nh + 1;
    end

    task press(input integer us); begin btn = 1; #(us * 1000); btn = 0; end endtask
    task gap(input integer us);   begin #(us * 1000); end endtask
    task expect_counts(input integer e1, input integer e2, input integer eh, input [1023:0] name);
        begin
            if (n1 == e1 && n2 == e2 && nh == eh) $display("  PASS: %0s  (click1=%0d click2=%0d hold=%0d)", name, n1, n2, nh);
            else begin errors = errors + 1; $display("  FAIL: %0s  click1=%0d click2=%0d hold=%0d  (esperado %0d %0d %0d)", name, n1, n2, nh, e1, e2, eh); end
            n1 = 0; n2 = 0; nh = 0;
        end
    endtask

    initial begin
        #200; rst_n = 1; #1000;
        $display("\n[GESTOS] Una pulsacion corta");
        press(100); gap(800);               expect_counts(1, 0, 0, "click simple -> click1 tras la ventana");
        $display("\n[GESTOS] Doble pulsacion");
        press(100); gap(150); press(100); gap(800);   expect_counts(0, 1, 0, "doble click -> click2 (y NO click1)");
        $display("\n[GESTOS] Doble pulsacion lenta (gap > ventana) = dos clicks simples");
        press(100); gap(700); press(100); gap(800);   expect_counts(2, 0, 0, "gap 700 > 500 -> 2 x click1");
        $display("\n[GESTOS] Pulsacion larga");
        press(2600); gap(800);              expect_counts(0, 0, 1, "mantener 2.6 > 2.0 -> una sola hold, sin click");
        $display("\n[GESTOS] Pulsacion de 1.5 (menor que hold) = click simple");
        press(1500); gap(800);              expect_counts(1, 0, 0, "1.5 < 2.0 -> click1");
        $display("\n[GESTOS] Triple click: doble + ignorar el tercero hasta soltar");
        press(100); gap(100); press(100); gap(100); press(100); gap(800);
        // 1er+2do = click2; el 3ro empieza un nuevo click simple
        expect_counts(1, 1, 0, "triple -> click2 + click1");

        $display("\n=========================================================");
        if (errors == 0) $display(" TB GESTOS: TODAS LAS PRUEBAS PASARON");
        else             $display(" TB GESTOS: %0d ERRORES", errors);
        $display("=========================================================");
        $finish;
    end
    initial begin #50_000_000; $display("TIMEOUT"); $finish; end
endmodule

`timescale 1ns/1ps
// Prueba unitaria UART: lazo uart_tx -> uart_rx a 115200 baud (reloj de 50 MHz)
// + prueba de error de framing y de arranque falso (ruido).
module tb_uart;
    reg clk = 0, rst_n = 0;
    always #10 clk = ~clk;                      // 50 MHz

    reg        tx_start = 0;
    reg  [7:0] tx_data  = 0;
    wire       tx_busy, line;
    reg        force_en = 0, force_val = 1;
    wire       rx_line = force_en ? force_val : line;

    wire       rx_valid, rx_ferr;
    wire [7:0] rx_data;

    uart_tx #(.CLK_HZ(50_000_000), .BAUD(115200)) utx (
        .clk(clk), .rst_n(rst_n), .start(tx_start), .data(tx_data), .busy(tx_busy), .tx(line));
    uart_rx #(.CLK_HZ(50_000_000), .BAUD(115200)) urx (
        .clk(clk), .rst_n(rst_n), .rx(rx_line), .valid(rx_valid), .data(rx_data), .frame_err(rx_ferr));

    integer errors = 0, n_valid = 0, n_ferr = 0;
    reg [7:0] last_rx;
    always @(posedge clk) begin
        if (rx_valid) begin n_valid = n_valid + 1; last_rx = rx_data; end
        if (rx_ferr)  n_ferr  = n_ferr + 1;
    end

    task send_check(input [7:0] b);
        integer before;
        begin
            before = n_valid;
            @(posedge clk); tx_data <= b; tx_start <= 1; @(posedge clk); tx_start <= 0;
            @(posedge clk); wait (!tx_busy); #20_000;
            if (n_valid == before + 1 && last_rx === b) $display("  PASS: byte %02h enviado y recibido", b);
            else begin errors = errors + 1; $display("  FAIL: enviado %02h, recibido %02h (n_valid %0d->%0d)", b, last_rx, before, n_valid); end
        end
    endtask

    task send_raw(input [7:0] b, input stop_bit);        // genera la trama bit a bit (115200)
        integer k;
        begin
            force_val = 0; #8680;                                // start
            for (k = 0; k < 8; k = k + 1) begin force_val = b[k]; #8680; end
            force_val = stop_bit; #8680;                         // stop
        end
    endtask

    initial begin
        $display("\n[UART] Lazo tx -> rx a 115200 baud");
        #200; rst_n = 1; #1000;
        send_check(8'h00); send_check(8'hFF); send_check(8'hA5); send_check(8'h7E); send_check(8'h55); send_check(8'h01);

        $display("\n[UART] Error de framing (stop bit = 0)");
        n_valid = 0;
        force_en = 1; force_val = 1; #20_000;
        send_raw(8'hA5, 1'b0);                                   // stop bit en 0 -> error de framing
        force_val = 1; #30_000;
        if (n_ferr == 1 && n_valid == 0) $display("  PASS: frame_err=1 y NO se entrego el byte");
        else begin errors = errors + 1; $display("  FAIL: n_ferr=%0d n_valid=%0d", n_ferr, n_valid); end

        $display("\n[UART] Glitch corto (ruido) no debe generar byte");
        force_val = 0; #1000; force_val = 1; #50_000;
        if (n_valid == 0) $display("  PASS: el glitch se ignora");
        else begin errors = errors + 1; $display("  FAIL: glitch genero un byte"); end

        $display("\n=========================================================");
        if (errors == 0) $display(" TB UART: TODAS LAS PRUEBAS PASARON");
        else             $display(" TB UART: %0d ERRORES", errors);
        $display("=========================================================");
        $finish;
    end
    initial begin #20_000_000; $display("TIMEOUT"); $finish; end
endmodule

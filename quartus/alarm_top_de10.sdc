# Restricciones de tiempo para alarm_top_de10 (DE10-Lite, reloj de 50 MHz)
create_clock -name clk50 -period 20.000 [get_ports MAX10_CLK1_50]
derive_clock_uncertainty
# Entradas lentas/asincronas (botones, switches, UART) y salidas a LEDs/displays/UART: no se analizan
set_false_path -from [get_ports {KEY[*] SW[*] ARDUINO_IO[*]}]
set_false_path -to   [get_ports {LEDR[*] HEX0[*] HEX1[*] HEX2[*] HEX3[*] HEX4[*] HEX5[*] ARDUINO_IO[*]}]

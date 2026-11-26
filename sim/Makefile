# Simulacion con Icarus Verilog (opcional, para quien no use Active-HDL):  make all | uart | gestos | fsm | system
RTL = ../rtl/clk_div.v ../rtl/uart_tx.v ../rtl/uart_rx.v ../rtl/debounce.v ../rtl/button_gesture.v \
      ../rtl/bpm_frame_rx.v ../rtl/heart_watchdog.v ../rtl/alert_fsm.v ../rtl/alert_tx.v \
      ../rtl/seg7.v ../rtl/alarm_core.v

all: uart gestos fsm system

uart:
	iverilog -g2005 -o uart.vvp ../rtl/uart_tx.v ../rtl/uart_rx.v ../tb/tb_uart.v && vvp uart.vvp
gestos:
	iverilog -g2005 -o gestos.vvp ../rtl/button_gesture.v ../tb/tb_button_gesture.v && vvp gestos.vvp
fsm:
	iverilog -g2005 -o fsm.vvp ../rtl/alert_fsm.v ../tb/tb_alert_fsm.v && vvp fsm.vvp
system:
	iverilog -g2005 -DDUMP -o sys.vvp $(RTL) ../tb/tb_system.v && vvp sys.vvp
wave:
	gtkwave tb_system.vcd &
clean:
	rm -f *.vvp *.vcd

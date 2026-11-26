# =============================================================================
# run_activehdl.do  -  Compila y simula los testbenches en Aldec Active-HDL
# Uso (en la consola de Active-HDL, con el workspace abierto):
#     cd <carpeta_del_proyecto>/sim
#     do run_activehdl.do                (corre los 4 testbenches seguidos)
# Para ver ondas de uno solo, cambia TOP abajo o usa los pasos de la GUI del README.
# Si algun comando da error en tu version, usa el procedimiento por GUI (README, seccion 5).
# =============================================================================
alib work
alog -work work ../rtl/clk_div.v ../rtl/uart_tx.v ../rtl/uart_rx.v ../rtl/debounce.v \
     ../rtl/button_gesture.v ../rtl/bpm_frame_rx.v ../rtl/heart_watchdog.v ../rtl/alert_fsm.v \
     ../rtl/alert_tx.v ../rtl/seg7.v ../rtl/alarm_core.v ../rtl/alarm_top_de10.v
alog -work work ../tb/tb_uart.v ../tb/tb_button_gesture.v ../tb/tb_alert_fsm.v ../tb/tb_system.v

foreach TOP {tb_uart tb_button_gesture tb_alert_fsm tb_system} {
    puts "=================== $TOP ==================="
    asim +access +r -lib work $TOP
    run -all
    endsim
}
# Para ver formas de onda del sistema completo, ejecuta manualmente:
#   asim +access +r tb_system
#   wave -rec /tb_system/*     (o agrega señales desde Structure -> clic derecho -> Add to Waveform)
#   run -all

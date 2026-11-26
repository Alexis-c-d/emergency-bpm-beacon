# Emergency BPM Beacon

A hardware proof of concept for a silent emergency-beacon system that monitors heart rate, detects abnormal or missing pulse conditions, and alerts a separate guardian user. The system combines a DE10-Lite FPGA, two ESP32 devices, UART, and ESP-NOW.

This repository contains the current proof of concept: **ESP-NOW provides the short-range wireless guardian link**. The implementation is designed to grow into a scalable emergency platform, with **LoRa/SX1262 and other equipment planned for longer-range deployments**. The transport layer can evolve without changing the FPGA-based sensing and alert core.

> **Safety notice:** This project is a prototype and is **not a medical device**. It must not be used for diagnosis, emergency response, or as a substitute for professional medical monitoring or communications equipment.

## How It Works

```text
Pulse sensor or simulation
          |
          v
 ESP32 beacon  --UART 115200-->  FPGA  --UART 115200-->  ESP32 beacon
          |                         |
          |                         +-- BPM watchdog
          |                         +-- button gesture decoder
          |                         +-- alert state machine
          |
          +------------- ESP-NOW 2.4 GHz -------------+
                                                        |
                                                        v
                                              ESP32 guardian
                                       display / vibration / ACK
```

1. The beacon ESP32 reads an analog pulse sensor, a MAX30102, or a simulated BPM source.
2. It sends a validated BPM frame to the FPGA once per second.
3. The FPGA performs deterministic watchdog and alert processing:
   - Missing or invalid pulse sustained for five samples
   - BPM below 35 or above 180 sustained for five samples
   - One click for a manual alert
   - Two clicks for emergency confirmation
   - A two-second hold to cancel
4. The FPGA sends a checksum-protected alert frame back to the beacon ESP32.
5. The beacon ESP32 forwards the alert through ESP-NOW to a guardian ESP32.
6. The guardian acknowledges the message and activates a vibration pattern or optional OLED display.

## What We Accomplished

- Built a working multi-device FPGA/ESP32 proof of concept.
- Implemented heartbeat and sensor-validity monitoring in hardware.
- Added debounce and gesture recognition for single-click, double-click, and hold input.
- Designed a three-state alert system: clear, alert, and emergency.
- Added automatic escalation after 30 seconds without cancellation.
- Added repeated alerts while an event remains active.
- Added automatic clear when a BPM anomaly returns to normal.
- Added a 20-second rearm cooldown after hold cancellation.
- Implemented UART framing and XOR checksums in both directions.
- Implemented ESP-NOW delivery with acknowledgments and repeated retries.
- Added a guardian-side vibration pattern and acknowledged silence button.
- Added analog and MAX30102 sensor modes plus a simulation mode.
- Added switch-based debugging so the FPGA behavior can be exercised without the ESP32 sensor link.
- Synthesized the FPGA design successfully with **776 logic elements**, 434 registers, and no embedded memory or multipliers required.
- Created four Verilog testbenches covering UART, gestures, alert FSM behavior, and complete-system scenarios.

## Key Benefits

- **Silent by default:** the wearer can trigger or confirm an alert without speaking or drawing attention.
- **Separation of responsibilities:** the FPGA handles time-critical local detection; ESP32 devices handle sensing and wireless communication.
- **Deterministic local logic:** the FPGA watchdog requires sustained anomalies, reducing transient false alerts.
- **Fallback and observability:** LEDs and seven-segment displays expose BPM, alert level, cause, and UART-link status.
- **Rapid testing:** software simulation, manual switches, and ESP32 serial commands allow the system to be exercised without a live medical sensor.
- **Low-cost POC:** the design uses a DE10-Lite, ESP32 DevKits, common hobby sensors, and a small vibration actuator.
- **Modular design:** sensing, UART, gesture detection, watchdog, FSM, and wireless forwarding are separated into Verifiable RTL and firmware modules.

## Repository Layout

| Path | Purpose |
|---|---|
| `rtl/` | Verilog RTL for the FPGA core, UART, watchdog, gestures, alert FSM, and DE10-Lite top level |
| `tb/` | Verilog testbenches for UART, gestures, FSM, and system integration |
| `sim/` | Icarus Verilog and Active-HDL simulation scripts |
| `quartus/` | Quartus project, pin/timing configuration, compiled output, and FPGA database files |
| `esp32/beacon_tx_esp32/` | Pulse acquisition, UART bridge, and ESP-NOW transmitter |
| `esp32/guardian_rx_esp32/` | ESP-NOW receiver, acknowledgment, OLED, and vibration controller |
| `esp32/mac_finder/` | Utility for obtaining an ESP32 MAC address |

## Hardware

- Terasic DE10-Lite with 10M50 FPGA
- 2 ESP32 DevKit boards
- Optional Pulse Sensor analog module or MAX30102/MAX30105
- Guardian-side vibration motor
- NPN transistor, 1 kOhm base resistor, and flyback diode
- Optional SSD1306 I2C OLED
- Push button for guardian acknowledgement

## FPGA Button Behavior

| Gesture | Result |
|---|---|
| One click | Alert, level 1 |
| Two clicks within 500 ms | Emergency, level 2 |
| Hold for 2 seconds | Clear/cancel |

Automatic watchdog thresholds:

| Condition | Persistence | Alert level |
|---|---|---|
| BPM is 0 or sensor validity is false | 5 samples | Alert: no-pulse condition |
| BPM is below 35 or above 180 | 5 samples | Alert: arrhythmia condition |
| Alert remains unanswered | 30 seconds | Emergency |

After a hold cancellation, BPM anomalies are prevented from re-alerting for 20 seconds. Manual gestures remain active during that cooldown.

## Communication Protocol

### ESP32 to FPGA

Four-byte UART frame transmitted once per second:

```text
[0x7E][BPM][STATUS][XOR_CHECKSUM]
```

The checksum is `0x7E XOR BPM XOR STATUS`. `STATUS` is `1` for a valid reading and `0` otherwise.

### FPGA to ESP32

Six-byte UART frame sent on an event or every five seconds while an alert remains active:

```text
[0x7E][LEVEL][CAUSE][BPM][COUNTER][XOR_CHECKSUM]
```

- Level: `0` clear, `1` alert, `2` emergency
- Cause: `1` no pulse, `2` arrhythmia, `3` button
- Counter: incrementing frame sequence

### ESP-NOW

The beacon sends a packed seven-byte alert message to the guardian. The guardian returns an acknowledged copy with magic byte `0xA6`. The beacon retries up to six times every 250 ms if an ACK is not received.

Both ESP32s must use the same Wi-Fi channel and the beacon firmware must contain the guardian MAC address.

## Wiring

> All logic connections use 3.3 V. Never connect an ESP32 or FPGA GPIO directly to 5 V. Tie grounds together.

### Beacon ESP32 to FPGA

| Beacon ESP32 | DE10-Lite header |
|---|---|
| GPIO17 TX2 | ARDUINO_IO[0] RX |
| GPIO16 RX2 | ARDUINO_IO[1] TX |
| GND | GND |

Use crossed TX/RX wiring. The GPIO assignments can be changed in `beacon_tx_esp32.ino`.

### Pulse Sensor

| Sensor | ESP32 connection |
|---|---|
| Analog Pulse Sensor | Signal to GPIO34, VCC to 3.3 V, GND to GND |
| MAX30102 | VIN to 3.3 V, GND to GND, SDA to GPIO21, SCL to GPIO22 |

Set `SENSOR_MODE` in the beacon sketch to `SENSOR_SIM`, `SENSOR_ANALOG`, or `SENSOR_MAX30102`.

### Guardian

| Component | ESP32 connection |
|---|---|
| Vibration motor | GPIO26 through a 1 kOhm resistor and NPN base |
| ACK button | GPIO27 to GND |
| Blue LED | GPIO2 |
| SSD1306 OLED | SDA GPIO21, SCL GPIO22 |

The motor must use a transistor driver and flyback diode; it must not be powered directly from an ESP32 GPIO.

## Firmware Setup

1. Flash `esp32/mac_finder/mac_finder.ino` to the guardian ESP32.
2. Copy the printed guardian MAC address into `RECEIVER_MAC` in the beacon firmware.
3. Set the same `WIFI_CHANNEL` in both ESP32 sketches.
4. Connect the beacon ESP32 UART pins to the FPGA.
5. Flash the beacon firmware to ESP32 #1 and the guardian firmware to ESP32 #2.
6. Open both serial monitors at 115200 baud.

The beacon supports serial commands including `normal`, `asystole`, `tachy`, `brady`, `glitch`, `status`, `test1`, and `test2`.

## FPGA Setup

1. Open `quartus/alarm_top_de10.qpf` in Quartus Prime Lite.
2. Compile for the DE10-Lite MAX 10 device `10M50DAF484C7G`.
3. Verify the DE10-Lite pin assignments before programming.
4. Program `quartus/output_files/alarm_top_de10.sof`.
5. Use `SW9` as the FPGA debug override and `SW7:0` to supply a debug BPM.

The repository includes compiled Quartus reports and output files as a POC artifact. Generated database folders should be cleaned from future clean builds.

## Simulation

Icarus Verilog testbenches are available for:

- UART transmit/receive and framing
- Button debounce and gesture recognition
- Alert FSM behavior
- Complete FPGA/system scenarios

See `sim/Makefile` for the Icarus Verilog commands. Active-HDL users can compile `rtl/` and `tb/` and run `tb_system`, `tb_alert_fsm`, `tb_button_gesture`, or `tb_uart`.

The FPGA project was successfully fitted in Quartus:

- 776 logic elements
- 434 registers
- 87 I/O pins
- 0 embedded memories
- 0 embedded multipliers

## Future Steps

### Reliable sensing
- Validate sensor placement and filtering with real users.
- Calibrate beat detection and add motion and poor-contact rejection.
- Compare the analog and MAX30102 implementations against a reference monitor.

### Communications
- Transition the guardian link from ESP-NOW to LoRa/SX1262 for longer-range communication.
- Add LoRaWAN gateways and cellular fallback for outdoor or out-of-range operation.
- Support multiple wearers, guardians, devices, and alert zones.
- Adapt the transport abstraction so ESP-NOW, LoRa, LoRaWAN, cellular, Wi-Fi, and future radios can share the same alert format.
- Use authenticated, encrypted, and replay-resistant message framing.
- Add confirmed delivery, unique device IDs, and guardian pairing.
- Replace fixed MAC addresses with device provisioning.

### Product and safety
- Develop a compact wearable enclosure.
- Add battery, battery monitoring, charging protection, and low-power states.
- Complete clinical-style usability and false-alarm testing.
- Add geolocation, GPS, or emergency-service integration only with explicit user consent.
- Add audit logs and tamper detection.
- Obtain appropriate medical-device or emergency-product compliance for a commercial deployment.

### Software and FPGA
- Parameterize thresholds and timeouts for configuration.
- Add a secure configuration interface.
- Improve test coverage for UART noise and message loss.
- Add hardware-in-the-loop testing and CI for RTL and ESP32 builds.
- Optimize power consumption for continuous wearable operation.

## Current Challenges

- BPM accuracy and false positives depend heavily on sensor quality and mechanical motion.
- ESP-NOW provides a short-range 2.4 GHz link and is not suitable for every environment or distance requirement.
- Bluetooth/Wi-Fi coexistence, walls, interference, congestion, and guardian distance can affect delivery.
- The prototype does not authenticate or encrypt ESP-NOW payloads.
- UART and ESP-NOW checksums detect corruption but do not provide cryptographic integrity.
- Fixed peer MAC addresses make pairing and replacement inconvenient.
- The motor, OLED, battery, and enclosure are not yet designed as a production wearable.
- The FPGA currently demonstrates deterministic local logic, but the sensor and guardian hardware still require field validation.
- The system has no independent location, cellular, or satellite fallback.
- Emergency and medical-risk claims require appropriate validation and regulatory review.

## Repository Status

The repository is an engineering proof of concept using ESP-NOW for a short-range local guardian link. It establishes the FPGA sensing and alert core, heartbeat input, local gesture handling, guardian output, and reliable message-confirmation behavior needed before scaling.

LoRa, LoRaWAN, cellular connectivity, additional sensor and guardian equipment, secure device pairing, and multi-user support are planned evolution stages rather than claims of completed functionality. The RTL and testbench sources are organized for extension, and the project includes compiled Quartus artifacts to document the successful FPGA build. Hardware behavior should be validated on the actual DE10-Lite and ESP32 boards before relying on the system.

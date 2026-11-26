/*
 * beacon_tx_esp32.ino  -  ESP32 #1 "BALIZA" (transmisor) del proyecto Alarma Silenciosa
 *
 *   [Sensor de pulso real o SIMULADO] --> este ESP32 --UART2--> FPGA DE10-Lite
 *   FPGA (detecta BPM anormal / gestos del boton) --UART2--> este ESP32 --ESP-NOW--> ESP32 #2 (guardian)
 *
 * UART con la FPGA (115200 8N1, 3.3 V):
 *   ESP32 -> FPGA  trama BPM   : [0x7E][BPM][STATUS][CHK]               CHK = 0x7E ^ BPM ^ STATUS
 *   FPGA -> ESP32  trama alerta: [0x7E][NIVEL][CAUSA][BPM][CONT][CHK]   CHK = XOR de los 5 anteriores
 *        NIVEL: 0 = CLEAR (todo bien)  1 = ALERTA  2 = EMERGENCIA
 *        CAUSA: 1 = sin pulso  2 = arritmia  3 = boton (manual)
 *
 * Cableado:   ESP32 GPIO17 (TX2) -> FPGA ARDUINO_IO[0] (RX de la FPGA)
 *             ESP32 GPIO16 (RX2) <- FPGA ARDUINO_IO[1] (TX de la FPGA)
 *             ESP32 GND <-> FPGA GND  (obligatorio).  Alimenta el ESP32 por USB.
 *   (si tu placa es ESP32-WROVER, GPIO16/17 estan ocupados: cambia FPGA_RX_PIN/FPGA_TX_PIN)
 *
 * Sensor (elige SENSOR_MODE):
 *   SENSOR_SIM      : sin hardware; lo controlas por el Monitor Serie (comandos abajo)
 *   SENSOR_ANALOG   : "Pulse Sensor" analogico (SEN-11574) en GPIO34
 *   SENSOR_MAX30102 : MAX30102/MAX30105 por I2C (SDA=21, SCL=22). Requiere la libreria
 *                     "SparkFun MAX3010x Pulse and Proximity Sensor Library".
 *
 * Comandos por USB (Monitor Serie 115200, "Nueva linea"):
 *   normal | asystole | tachy | brady | glitch   escenarios del sensor SIMULADO
 *   b <n>      fija el BPM simulado (0-255)      v <0|1>   fija el bit valid simulado
 *   test0 | test1 | test2   envia por ESP-NOW un CLEAR / ALERTA / EMERGENCIA SIN usar la FPGA
 *   status     muestra el estado          quiet / verbose   apaga / enciende el log por segundo
 *
 * Probado conceptualmente con Arduino-ESP32 core 2.x y 3.x (el callback de ESP-NOW cambia de
 * firma entre ambos; el codigo lo maneja con #if).
 */
#include <WiFi.h>
#include <esp_now.h>
#include <esp_wifi.h>

// ============================ CONFIGURACION ============================
// >>> PEGA AQUI LA MAC DEL ESP32 RECEPTOR (usa mac_finder.ino) <<<
uint8_t RECEIVER_MAC[6] = {0x24, 0xD7, 0xEB, 0x15, 0x9F, 0x24};

#define WIFI_CHANNEL   1        // DEBE ser el mismo en los dos ESP32
#define DEVICE_ID      0x01     // identificador de este dispositivo
#define FPGA_RX_PIN    16       // RX2 (recibe de la FPGA)
#define FPGA_TX_PIN    17       // TX2 (manda a la FPGA)
#define FPGA_BAUD      115200

#define SENSOR_SIM       0
#define SENSOR_ANALOG    1
#define SENSOR_MAX30102  2
#define SENSOR_MODE      SENSOR_SIM

#define PULSE_PIN        34     // solo SENSOR_ANALOG
#define ACK_RETRY_MS     250    // reintento de ESP-NOW si no llega el ACK del receptor
#define ACK_MAX_TRIES    6
// ======================================================================

#if SENSOR_MODE == SENSOR_MAX30102
  #include <Wire.h>
  #include "MAX30105.h"
  #include "heartRate.h"
  MAX30105 particleSensor;
#endif

typedef struct __attribute__((packed)) {
  uint8_t magic;     // 0xA5 = alerta, 0xA6 = ACK
  uint8_t id;
  uint8_t level;     // 0 clear, 1 alerta, 2 emergencia
  uint8_t cause;     // 1 sin pulso, 2 arritmia, 3 boton
  uint8_t bpm;
  uint8_t counter;
  uint8_t chk;       // XOR de los 6 bytes anteriores
} AlertMsg;

// ------------------------------ estado ------------------------------
AlertMsg pendingMsg;
bool     havePending = false;
uint8_t  tries = 0;
unsigned long lastTry = 0, lastBpmSend = 0;
uint8_t  testCounter = 0;
bool     verbose = true;
unsigned long framesFromFpga = 0, framesToFpga = 0, acksOk = 0;

// sensor simulado
enum Scenario { MANUAL, NORMAL, ASYSTOLE, TACHY, BRADY, GLITCH };
Scenario scenario = NORMAL;
unsigned long tScenario = 0, tSim = 0;
uint8_t simBpm = 75;
bool    simValid = true;

// sensor real
uint8_t realBpm = 0;
bool    realValid = false;

// ------------------------------ utilidades ------------------------------
uint8_t xorChk(const uint8_t *p, size_t n) {
  uint8_t c = 0;
  for (size_t i = 0; i < n; i++) c ^= p[i];
  return c;
}

const char *levelName(uint8_t l) { return l == 0 ? "CLEAR" : (l == 1 ? "ALERTA" : "EMERGENCIA"); }
const char *causeName(uint8_t c) { return c == 1 ? "SIN PULSO" : (c == 2 ? "ARRITMIA" : (c == 3 ? "BOTON" : "?")); }

// ------------------------------ ESP-NOW ------------------------------
void trySend() {
  esp_err_t r = esp_now_send(RECEIVER_MAC, (uint8_t *)&pendingMsg, sizeof(pendingMsg));
  tries++;
  lastTry = millis();
  Serial.printf("[ESP-NOW] envio #%u (nivel=%s causa=%s bpm=%u cont=%u) -> %s\n",
                tries, levelName(pendingMsg.level), causeName(pendingMsg.cause), pendingMsg.bpm,
                pendingMsg.counter, r == ESP_OK ? "ok (esperando ACK)" : "ERROR al enviar");
}

void sendAlert(uint8_t level, uint8_t cause, uint8_t bpm, uint8_t counter) {
  pendingMsg.magic = 0xA5;
  pendingMsg.id = DEVICE_ID;
  pendingMsg.level = level;
  pendingMsg.cause = cause;
  pendingMsg.bpm = bpm;
  pendingMsg.counter = counter;
  pendingMsg.chk = xorChk((uint8_t *)&pendingMsg, sizeof(AlertMsg) - 1);
  havePending = true;
  tries = 0;
  trySend();
}

void handleEspNowRx(const uint8_t *data, int len) {
  if (len != (int)sizeof(AlertMsg)) return;
  AlertMsg m;
  memcpy(&m, data, sizeof(m));
  if (m.magic == 0xA6 && m.chk == xorChk((uint8_t *)&m, sizeof(m) - 1)) {
    if (havePending && m.counter == pendingMsg.counter) {
      havePending = false;
      acksOk++;
      Serial.printf("[ESP-NOW] ACK recibido del guardian (cont=%u) - entrega confirmada\n", m.counter);
    }
  }
}

#if defined(ESP_ARDUINO_VERSION_MAJOR) && ESP_ARDUINO_VERSION_MAJOR >= 3
void onDataRecv(const esp_now_recv_info_t *info, const uint8_t *data, int len) { handleEspNowRx(data, len); }
#else
void onDataRecv(const uint8_t *mac, const uint8_t *data, int len) { handleEspNowRx(data, len); }
#endif

void setupEspNow() {
  WiFi.mode(WIFI_STA);
  WiFi.disconnect();
  esp_wifi_set_channel(WIFI_CHANNEL, WIFI_SECOND_CHAN_NONE);
  if (esp_now_init() != ESP_OK) {
    Serial.println("ERROR: esp_now_init fallo");
    return;
  }
  esp_now_register_recv_cb(onDataRecv);
  esp_now_peer_info_t peer;
  memset(&peer, 0, sizeof(peer));
  memcpy(peer.peer_addr, RECEIVER_MAC, 6);
  peer.channel = WIFI_CHANNEL;
  peer.encrypt = false;
  if (esp_now_add_peer(&peer) != ESP_OK) Serial.println("ERROR: no se pudo agregar el peer (revisa la MAC)");
  Serial.print("Mi MAC (baliza): "); Serial.println(WiFi.macAddress());
}

// ------------------------------ sensor ------------------------------
void updateSim() {
  if (millis() - tSim < 1000) return;
  tSim = millis();
  switch (scenario) {
    case NORMAL:   simBpm = 70 + random(0, 11); simValid = true; break;
    case ASYSTOLE: simBpm = 0;   simValid = false; break;
    case TACHY:    simBpm = 190; simValid = true; break;
    case BRADY:    simBpm = 25;  simValid = true; break;
    case GLITCH:
      if (millis() - tScenario < 2000) { simBpm = 0; simValid = false; }
      else { simBpm = 75; simValid = true; scenario = NORMAL; }
      break;
    default: break;
  }
}

#if SENSOR_MODE == SENSOR_ANALOG
int sigMin = 4095, sigMax = 0;
unsigned long lastSample = 0, lastBeat = 0;
bool above = false;
uint8_t rates[4] = {0, 0, 0, 0};
uint8_t rateSpot = 0;
void readAnalog() {
  if (millis() - lastSample < 4) return;
  lastSample = millis();
  int v = analogRead(PULSE_PIN);
  if (v > sigMax) sigMax = v; else if (sigMax > 0) sigMax -= 1;
  if (v < sigMin) sigMin = v; else if (sigMin < 4095) sigMin += 1;
  int amp = sigMax - sigMin;
  int thr = sigMin + (amp * 6) / 10;
  unsigned long now = millis();
  if (amp > 300) {
    if (!above && v > thr && (now - lastBeat) > 300) {
      unsigned long ibi = now - lastBeat;
      lastBeat = now;
      above = true;
      if (ibi < 2000) {
        rates[rateSpot++ % 4] = (uint8_t)constrain(60000UL / ibi, 0, 255);
        unsigned int s = 0;
        for (int i = 0; i < 4; i++) s += rates[i];
        realBpm = s / 4;
      }
    }
    if (v < thr - 50) above = false;
  }
  realValid = (amp > 300) && ((now - lastBeat) < 3000);
  if (!realValid) realBpm = 0;
}
#endif

#if SENSOR_MODE == SENSOR_MAX30102
long lastBeatMs = 0;
uint8_t rates[4] = {0, 0, 0, 0};
uint8_t rateSpot = 0;
void readMax() {
  long ir = particleSensor.getIR();
  if (ir < 50000) { realBpm = 0; realValid = false; return; }            // sin dedo
  if (checkForBeat(ir)) {
    long delta = millis() - lastBeatMs;
    lastBeatMs = millis();
    float b = 60.0 / (delta / 1000.0);
    if (b > 20 && b < 255) {
      rates[rateSpot++ % 4] = (uint8_t)b;
      unsigned int s = 0;
      for (int i = 0; i < 4; i++) s += rates[i];
      realBpm = s / 4;
    }
  }
  realValid = (millis() - lastBeatMs) < 5000 && realBpm > 0;
  if (!realValid) realBpm = 0;
}
#endif

uint8_t curBpm()   { return SENSOR_MODE == SENSOR_SIM ? simBpm : realBpm; }
bool    curValid() { return SENSOR_MODE == SENSOR_SIM ? simValid : realValid; }

void sendBpmToFpga() {
  uint8_t b = curBpm();
  uint8_t s = curValid() ? 1 : 0;
  uint8_t f[4] = {0x7E, b, s, (uint8_t)(0x7E ^ b ^ s)};
  Serial2.write(f, 4);
  framesToFpga++;
  if (verbose) Serial.printf("[ESP->FPGA] BPM=%u valid=%u\n", b, s);
}

// ------------------------------ tramas desde la FPGA ------------------------------
uint8_t fbuf[6];
uint8_t fidx = 0;
unsigned long lastByteMs = 0;

void handleFpgaFrame() {
  uint8_t level = fbuf[1], cause = fbuf[2], bpm = fbuf[3], cnt = fbuf[4];
  framesFromFpga++;
  Serial.printf("[FPGA->ESP] nivel=%u (%s) causa=%u (%s) BPM=%u cont=%u\n",
                level, levelName(level), cause, causeName(cause), bpm, cnt);
  sendAlert(level, cause, bpm, cnt);                // reenvia al guardian por ESP-NOW
}

void pollFpga() {
  while (Serial2.available()) {
    uint8_t b = Serial2.read();
    if (millis() - lastByteMs > 100) fidx = 0;      // resincroniza si hubo pausa
    lastByteMs = millis();
    if (fidx == 0 && b != 0x7E) continue;
    fbuf[fidx++] = b;
    if (fidx == 6) {
      fidx = 0;
      if ((uint8_t)(0x7E ^ fbuf[1] ^ fbuf[2] ^ fbuf[3] ^ fbuf[4]) == fbuf[5]) handleFpgaFrame();
      else Serial.println("[FPGA->ESP] trama con checksum incorrecto (descartada)");
    }
  }
}

// ------------------------------ comandos USB ------------------------------
void setScenario(Scenario s) { scenario = s; tScenario = millis(); }

void printStatus() {
  Serial.printf("sensor=%s  BPM=%u valid=%u | tramas->FPGA=%lu  tramas<-FPGA=%lu  ACKs=%lu  pendiente=%d\n",
                SENSOR_MODE == SENSOR_SIM ? "SIM" : (SENSOR_MODE == SENSOR_ANALOG ? "ANALOG" : "MAX30102"),
                curBpm(), curValid() ? 1 : 0, framesToFpga, framesFromFpga, acksOk, havePending ? 1 : 0);
}

void handleCommand(String cmd) {
  cmd.trim();
  if      (cmd.startsWith("b "))  { simBpm = constrain(cmd.substring(2).toInt(), 0, 255); scenario = MANUAL; }
  else if (cmd.startsWith("v "))  { simValid = cmd.substring(2).toInt() ? true : false; scenario = MANUAL; }
  else if (cmd == "normal")       setScenario(NORMAL);
  else if (cmd == "asystole")     setScenario(ASYSTOLE);
  else if (cmd == "tachy")        setScenario(TACHY);
  else if (cmd == "brady")        setScenario(BRADY);
  else if (cmd == "glitch")       setScenario(GLITCH);
  else if (cmd == "test0")        sendAlert(0, 3, curBpm(), ++testCounter);
  else if (cmd == "test1")        sendAlert(1, 3, curBpm(), ++testCounter);
  else if (cmd == "test2")        sendAlert(2, 3, curBpm(), ++testCounter);
  else if (cmd == "quiet")        verbose = false;
  else if (cmd == "verbose")      verbose = true;
  else if (cmd == "status")       { printStatus(); return; }
  else { Serial.println("cmds: normal | asystole | tachy | brady | glitch | b <n> | v <0/1> | test0 | test1 | test2 | status | quiet | verbose"); return; }
  printStatus();
}

// ------------------------------ setup / loop ------------------------------
void setup() {
  Serial.begin(115200);
  delay(500);
  Serial2.begin(FPGA_BAUD, SERIAL_8N1, FPGA_RX_PIN, FPGA_TX_PIN);
  setupEspNow();
#if SENSOR_MODE == SENSOR_MAX30102
  Wire.begin(21, 22);
  if (!particleSensor.begin(Wire, I2C_SPEED_FAST)) Serial.println("ERROR: no se encontro el MAX30102");
  particleSensor.setup();
  particleSensor.setPulseAmplitudeRed(0x0A);
  particleSensor.setPulseAmplitudeGreen(0);
#endif
  Serial.println("Baliza lista. Escribe 'status' o 'test1' (prueba ESP-NOW sin FPGA).");
}

void loop() {
  if (Serial.available()) handleCommand(Serial.readStringUntil('\n'));

#if SENSOR_MODE == SENSOR_SIM
  updateSim();
#elif SENSOR_MODE == SENSOR_ANALOG
  readAnalog();
#elif SENSOR_MODE == SENSOR_MAX30102
  readMax();
#endif

  if (millis() - lastBpmSend >= 1000) { lastBpmSend = millis(); sendBpmToFpga(); }

  pollFpga();

  if (havePending && millis() - lastTry > ACK_RETRY_MS) {
    if (tries >= ACK_MAX_TRIES) { Serial.println("[ESP-NOW] SIN ACK tras varios intentos (guardian fuera de alcance?)"); havePending = false; }
    else trySend();
  }
}

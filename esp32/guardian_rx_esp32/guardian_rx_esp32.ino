/*
 * guardian_rx_esp32.ino - ESP32 #2 "GUARDIAN" (receptor) del proyecto Alarma Silenciosa
 *   Recibe por ESP-NOW las alertas de la baliza (ESP32 #1), MUESTRA UN MENSAJE (Monitor Serie y,
 *   opcionalmente, pantalla OLED SSD1306) y ACTIVA EL VIBRADOR para alertar al usuario 2.
 *
 * Cableado (3.3 V):
 *   Vibrador: GPIO26 --[1k]--> base de un NPN (2N2222 / BC337); emisor a GND;
 *             colector al terminal (-) del motor; terminal (+) del motor a 3.3 V (o 5 V/VIN);
 *             diodo 1N4001 en paralelo con el motor (catodo hacia el +).  NO conectes el motor directo al GPIO.
 *   Boton "enterado" (silenciar): GPIO27 --- boton --- GND   (usa pull-up interno)
 *   LED: el LED azul integrado (GPIO2) refleja el estado.
 *   OLED opcional SSD1306 I2C 0x3C: SDA=GPIO21, SCL=GPIO22, VCC=3.3V, GND (pon USE_OLED 1 y
 *   instala las librerias "Adafruit SSD1306" y "Adafruit GFX").
 *
 * Patrones de vibracion:   ALERTA (nivel 1): 300 ms ON / 700 ms OFF
 *                          EMERGENCIA (nivel 2): 600 ms ON / 150 ms OFF (insistente)
 *                          CLEAR (nivel 0): se detiene.  Boton GPIO27 = silenciar hasta que cambie el nivel.
 *
 * Comandos por USB (115200): status | ack | test0 | test1 | test2  (simulan mensajes localmente)
 */
#include <WiFi.h>
#include <esp_now.h>
#include <esp_wifi.h>

// ============================ CONFIGURACION ============================
#define WIFI_CHANNEL   1       // DEBE ser igual al de la baliza
#define VIB_PIN        26
#define ACK_BTN_PIN    27
#define LED_PIN        2
#define USE_OLED       0       // 1 = usar pantalla OLED SSD1306
// ======================================================================

#if USE_OLED
  #include <Wire.h>
  #include <Adafruit_GFX.h>
  #include <Adafruit_SSD1306.h>
  Adafruit_SSD1306 display(128, 64, &Wire, -1);
#endif

typedef struct __attribute__((packed)) {
  uint8_t magic;     // 0xA5 = alerta, 0xA6 = ACK
  uint8_t id;
  uint8_t level;
  uint8_t cause;
  uint8_t bpm;
  uint8_t counter;
  uint8_t chk;
} AlertMsg;

volatile bool rxFlag = false;
AlertMsg rxMsg;
uint8_t  rxMac[6];

uint8_t  curLevel = 0, curCause = 0, curBpm = 0, curId = 0;
bool     silenced = false;
unsigned long lastRxMs = 0;
unsigned long msgCount = 0;

uint8_t xorChk(const uint8_t *p, size_t n) { uint8_t c = 0; for (size_t i = 0; i < n; i++) c ^= p[i]; return c; }
const char *causeName(uint8_t c) { return c == 1 ? "SIN PULSO" : (c == 2 ? "ARRITMIA" : (c == 3 ? "BOTON DE PANICO" : "?")); }

// ------------------------------ pantalla / mensaje ------------------------------
void showMessage() {
  const char *title = curLevel == 0 ? "TODO BIEN" : (curLevel == 1 ? "ALERTA" : "EMERGENCIA");
  Serial.println();
  Serial.println("==============================================");
  Serial.printf(" %s\n", title);
  if (curLevel > 0) {
    Serial.printf(" Causa: %s\n", causeName(curCause));
    Serial.printf(" BPM del usuario 1: %u\n", curBpm);
    Serial.printf(" Dispositivo: 0x%02X\n", curId);
  } else {
    Serial.println(" El usuario 1 cancelo la alerta / se normalizo.");
  }
  if (silenced) Serial.println(" (vibracion silenciada)");
  Serial.println("==============================================");
#if USE_OLED
  display.clearDisplay();
  display.setTextColor(SSD1306_WHITE);
  display.setTextSize(2);
  display.setCursor(0, 0);
  display.println(title);
  display.setTextSize(1);
  if (curLevel > 0) {
    display.print("Causa: "); display.println(causeName(curCause));
    display.print("BPM: ");   display.println(curBpm);
    if (silenced) display.println("(silenciado)");
  } else {
    display.println("Sin alertas");
  }
  display.display();
#endif
}

// ------------------------------ ESP-NOW ------------------------------
void handleEspNowRx(const uint8_t *src, const uint8_t *data, int len) {
  if (len != (int)sizeof(AlertMsg)) return;
  memcpy(&rxMsg, data, sizeof(rxMsg));
  memcpy(rxMac, src, 6);
  rxFlag = true;
}

#if defined(ESP_ARDUINO_VERSION_MAJOR) && ESP_ARDUINO_VERSION_MAJOR >= 3
void onDataRecv(const esp_now_recv_info_t *info, const uint8_t *data, int len) { handleEspNowRx(info->src_addr, data, len); }
#else
void onDataRecv(const uint8_t *mac, const uint8_t *data, int len) { handleEspNowRx(mac, data, len); }
#endif

void sendAck(const uint8_t *dest, const AlertMsg &m) {
  if (!esp_now_is_peer_exist(dest)) {
    esp_now_peer_info_t peer;
    memset(&peer, 0, sizeof(peer));
    memcpy(peer.peer_addr, dest, 6);
    peer.channel = WIFI_CHANNEL;
    peer.encrypt = false;
    esp_now_add_peer(&peer);
  }
  AlertMsg ack = m;
  ack.magic = 0xA6;
  ack.chk = xorChk((uint8_t *)&ack, sizeof(ack) - 1);
  esp_now_send(dest, (uint8_t *)&ack, sizeof(ack));
}

void processMessage(const AlertMsg &m, const uint8_t *src) {
  if (m.magic != 0xA5 || m.chk != xorChk((uint8_t *)&m, sizeof(m) - 1)) {
    Serial.println("[ESP-NOW] mensaje invalido (magic/checksum), descartado");
    return;
  }
  sendAck(src, m);                                  // confirma entrega a la baliza
  lastRxMs = millis();
  msgCount++;
  Serial.printf("[ESP-NOW] msg #%lu: nivel=%u causa=%u bpm=%u cont=%u\n", msgCount, m.level, m.cause, m.bpm, m.counter);
  bool levelChanged = (m.level != curLevel);
  curCause = m.cause; curBpm = m.bpm; curId = m.id;
  if (levelChanged) {
    curLevel = m.level;
    silenced = false;                               // un cambio de nivel vuelve a avisar
    showMessage();
  }
}

// ------------------------------ vibracion ------------------------------
void updateOutputs() {
  bool on = false;
  if (curLevel > 0 && !silenced) {
    unsigned long period = (curLevel == 1) ? 1000 : 750;
    unsigned long onTime = (curLevel == 1) ? 300  : 600;
    on = (millis() % period) < onTime;
  }
  digitalWrite(VIB_PIN, on ? HIGH : LOW);
  digitalWrite(LED_PIN, (curLevel > 0 && !silenced) ? HIGH : LOW);
}

void silence() {
  if (curLevel > 0 && !silenced) { silenced = true; Serial.println("[BOTON] enterado: vibracion silenciada"); showMessage(); }
}

void localTest(uint8_t level) {                     // prueba local sin ESP-NOW
  AlertMsg m;
  m.magic = 0xA5; m.id = 0xEE; m.level = level; m.cause = 3; m.bpm = 0; m.counter = 0;
  m.chk = xorChk((uint8_t *)&m, sizeof(m) - 1);
  uint8_t fake[6] = {0, 0, 0, 0, 0, 0};
  processMessage(m, fake);
}

void handleCommand(String cmd) {
  cmd.trim();
  if      (cmd == "ack")    silence();
  else if (cmd == "test0")  localTest(0);
  else if (cmd == "test1")  localTest(1);
  else if (cmd == "test2")  localTest(2);
  else if (cmd == "status") Serial.printf("nivel=%u causa=%u bpm=%u silenciado=%d msgs=%lu ultimo hace %lu s\n",
                              curLevel, curCause, curBpm, silenced ? 1 : 0, msgCount, (millis() - lastRxMs) / 1000);
  else Serial.println("cmds: status | ack | test0 | test1 | test2");
}

// ------------------------------ setup / loop ------------------------------
void setup() {
  Serial.begin(115200);
  pinMode(VIB_PIN, OUTPUT);
  pinMode(LED_PIN, OUTPUT);
  pinMode(ACK_BTN_PIN, INPUT_PULLUP);
  digitalWrite(VIB_PIN, LOW);
#if USE_OLED
  Wire.begin(21, 22);
  if (!display.begin(SSD1306_SWITCHCAPVCC, 0x3C)) Serial.println("OLED no encontrada (0x3C)");
#endif
  delay(500);

  WiFi.mode(WIFI_STA);
  WiFi.disconnect();
  esp_wifi_set_channel(WIFI_CHANNEL, WIFI_SECOND_CHAN_NONE);
  if (esp_now_init() != ESP_OK) { Serial.println("ERROR: esp_now_init fallo"); }
  esp_now_register_recv_cb(onDataRecv);

  Serial.println();
  Serial.print("MAC del GUARDIAN (copiala en beacon_tx_esp32.ino): ");
  Serial.println(WiFi.macAddress());
  Serial.println("Guardian listo. Esperando alertas por ESP-NOW (canal 1)...");

  digitalWrite(VIB_PIN, HIGH); delay(200); digitalWrite(VIB_PIN, LOW);   // prueba de vibrador al arrancar
  showMessage();
}

void loop() {
  if (Serial.available()) handleCommand(Serial.readStringUntil('\n'));

  if (rxFlag) {
    AlertMsg m; uint8_t src[6];
    noInterrupts(); memcpy(&m, &rxMsg, sizeof(m)); memcpy(src, rxMac, 6); rxFlag = false; interrupts();
    processMessage(m, src);
  }

  static unsigned long btnT = 0;
  if (digitalRead(ACK_BTN_PIN) == LOW && millis() - btnT > 300) { btnT = millis(); silence(); }

  updateOutputs();
}

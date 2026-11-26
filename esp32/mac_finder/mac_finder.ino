/*
 * mac_finder.ino - Imprime la direccion MAC (modo Wi-Fi STA) del ESP32.
 * Subelo al ESP32 RECEPTOR (el del vibrador), abre el Monitor Serie a 115200 y copia
 * la MAC que aparece en el formato {0x.., 0x.., ...} dentro de beacon_tx_esp32.ino.
 * (Tambien guardian_rx_esp32.ino imprime la MAC al arrancar.)
 */
#include <WiFi.h>

void setup() {
  Serial.begin(115200);
  delay(1000);
  WiFi.mode(WIFI_STA);
  delay(200);
  String mac = WiFi.macAddress();           // ej. "24:6F:28:AB:CD:EF"
  Serial.println();
  Serial.print("MAC del ESP32: ");
  Serial.println(mac);
  Serial.print("Para copiar en el codigo:  uint8_t RECEIVER_MAC[6] = {");
  for (int i = 0; i < 6; i++) {
    Serial.print("0x");
    Serial.print(mac.substring(i * 3, i * 3 + 2));
    if (i < 5) Serial.print(", ");
  }
  Serial.println("};");
}

void loop() { delay(1000); }
